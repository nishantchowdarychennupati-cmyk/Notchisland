import AppKit
import SwiftUI

/// A line of lyrics that fills with light as it's sung. The fill is a Core Animation that the window server
/// runs on its own, so it costs the app nothing while the song plays.
struct SweepLine: NSViewRepresentable {
    let text: String
    let size: CGFloat
    var weight: NSFont.Weight = .bold
    /// When the line starts in the song, and how long it takes to sing.
    let start: Double
    let duration: Double
    let media: MediaController
    /// Changes when the player reports something new (a pause, a seek), which restarts the fill from the right place.
    let stamp: Date
    let playing: Bool

    func makeNSView(context: Context) -> SweepView { SweepView() }

    func updateNSView(_ view: SweepView, context: Context) {
        view.show(text: text, font: .systemFont(ofSize: size, weight: weight))
        view.sweep(from: (media.position(at: Date()) + LyricsPanel.lead - start) / max(duration, 0.3), over: duration, playing: playing, key: "\(start)|\(stamp.timeIntervalSince1970)|\(playing)")
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SweepView, context: Context) -> CGSize? {
        let full = nsView.textSize(text, font: .systemFont(ofSize: size, weight: weight))
        return CGSize(width: min(full.width, proposal.width ?? full.width), height: full.height)
    }

    /// Singers rarely stretch a line until the next one starts, so long gaps don't slow the fill to a crawl.
    static func length(of line: LyricLine, until next: LyricLine?) -> Double {
        let gap = max((next?.time ?? line.time + 5) - line.time, 0.4)
        return min(gap * 0.94, max(1.1, Double(line.text.count) * 0.105))
    }

    final class SweepView: NSView {
        private let base = CATextLayer(), lit = CATextLayer(), fill = CAGradientLayer()
        private var shown = "", key = "", font = NSFont.systemFont(ofSize: 14)
        private var pending: (progress: Double, duration: Double, playing: Bool)?
        private static let edge: CGFloat = 26

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let still: [String: CAAction] = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "string": NSNull(), "frame": NSNull()]
            for (layer, alpha) in [(base, 0.42), (lit, 1.0)] {
                layer.foregroundColor = NSColor.white.withAlphaComponent(alpha).cgColor
                layer.truncationMode = .end
                layer.actions = still
                self.layer?.addSublayer(layer)
            }
            fill.colors = [NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
            fill.startPoint = CGPoint(x: 0, y: 0.5)
            fill.endPoint = CGPoint(x: 1, y: 0.5)
            fill.anchorPoint = .zero
            fill.actions = still
            lit.mask = fill
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Measured once per line: SwiftUI asks again on every frame of an animation.
        func textSize(_ text: String, font: NSFont) -> CGSize {
            if let measured, measured.text == text, measured.font == font { return measured.size }
            let size = (text as NSString).size(withAttributes: [.font: font])
            let result = CGSize(width: ceil(size.width) + 2, height: ceil(size.height))
            measured = (text, font, result)
            return result
        }
        private var measured: (text: String, font: NSFont, size: CGSize)?

        func show(text: String, font: NSFont) {
            guard text != shown || font != self.font else { return }
            shown = text
            self.font = font
            for layer in [base, lit] {
                layer.string = text
                layer.font = font
                layer.fontSize = font.pointSize
            }
            needsLayout = true
        }

        func sweep(from progress: Double, over duration: Double, playing: Bool, key: String) {
            guard key != self.key else { return }
            self.key = key
            pending = (progress, duration, playing)
            needsLayout = true
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let scale = window?.backingScaleFactor ?? 2
            base.contentsScale = scale
            lit.contentsScale = scale
            // Animations are dropped while a view is off screen.
            if window == nil { key = "" }
        }

        override func layout() {
            super.layout()
            base.frame = bounds
            lit.frame = bounds
            let solid = bounds.width + Self.edge
            fill.bounds = CGRect(x: 0, y: 0, width: solid + Self.edge, height: bounds.height)
            fill.locations = [0, NSNumber(value: Double(solid / (solid + Self.edge))), 1]
            guard let sweep = pending, bounds.width > 1 else { return }
            pending = nil
            let share = min(max(sweep.progress, 0), 1)
            let from = -(solid + Self.edge) + (solid + Self.edge) * CGFloat(share)
            fill.removeAnimation(forKey: "sweep")
            guard sweep.playing, share < 1 else {
                fill.position = CGPoint(x: share >= 1 ? 0 : from, y: 0)
                return
            }
            fill.position = .zero
            let animation = CABasicAnimation(keyPath: "position.x")
            animation.fromValue = from
            animation.toValue = 0
            animation.duration = max(sweep.duration * (1 - share), 0.05)
            fill.add(animation, forKey: "sweep")
        }
    }
}

/// The whole song's words. The line being sung stays in the middle; click any line to go there.
struct FullLyrics: View {
    @ObservedObject var media: MediaController
    let lines: [LyricLine]
    let sweep: Bool
    var size: CGFloat = 18
    /// Longer lines wrap instead of filling, which only works on a single line.
    var sweepLimit = 58
    @State private var scroller = LyricScroller()

    var body: some View {
        TimelineView(.explicit(LyricsPanel.lineChanges(lines, media: media))) { context in
            let index = LyricsPanel.index(in: lines, at: media.position(at: context.date) + LyricsPanel.lead)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: size / 2) {
                    Color.clear.frame(height: 52)
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        LyricRow(line: line, next: i + 1 < lines.count ? lines[i + 1] : nil, distance: i - index, media: media, sweep: sweep, size: size, sweepLimit: sweepLimit)
                            .background(GeometryReader { row in
                                let middle = row.frame(in: .named("words")).midY
                                Color.clear
                                    .onAppear { scroller.middles[i] = middle }
                                    .onChange(of: middle) { _, new in scroller.middles[i] = new }
                            })
                    }
                    Color.clear.frame(height: 90)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .coordinateSpace(name: "words")
                .background(LyricScrollFinder(scroller: scroller, start: max(index, 0)))
            }
            .onChange(of: index) { _, now in scroller.follow(max(now, 0)) }
            // Another song: its lines are somewhere else.
            .onChange(of: lines) { _, _ in scroller.restart(at: max(index, 0)) }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }
}

/// Moves the words along with the song, gliding from line to line. When you scroll to read ahead it lets you,
/// and picks up again a few seconds after you stop.
final class LyricScroller {
    /// Where the middle of each line is, from the top of the text.
    var middles: [Int: CGFloat] = [:]
    fileprivate weak var scrollView: NSScrollView?
    private var watching: NSObjectProtocol?
    private var letGoAt = Date.distantPast

    fileprivate func attach(_ view: NSScrollView, start: Int) {
        guard view !== scrollView else { return }
        scrollView = view
        if let watching { NotificationCenter.default.removeObserver(watching) }
        watching = NotificationCenter.default.addObserver(forName: NSScrollView.didLiveScrollNotification, object: view, queue: .main) { [weak self] _ in
            self?.letGoAt = Date()
        }
        restart(at: start)
    }

    deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }

    func restart(at index: Int) {
        letGoAt = .distantPast
        // Once the lines have been laid out.
        DispatchQueue.main.async { [weak self] in self?.go(to: index, animated: false) }
    }

    func follow(_ index: Int) {
        guard Date().timeIntervalSince(letGoAt) > 4 else { return }
        go(to: index, animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func go(to index: Int, animated: Bool) {
        guard let scrollView, let text = scrollView.documentView, let middle = middles[index] else { return }
        let clip = scrollView.contentView
        let y = min(max(middle - clip.bounds.height * 0.42, 0), max(text.frame.height - clip.bounds.height, 0))
        let place = NSPoint(x: clip.bounds.origin.x, y: y)
        guard animated else {
            clip.setBoundsOrigin(place)
            return scrollView.reflectScrolledClipView(clip)
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.65
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0.75, 0.25, 1)
            context.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(place)
            scrollView.reflectScrolledClipView(clip)
        }
    }
}

/// Finds the scroll view the words are in.
private struct LyricScrollFinder: NSViewRepresentable {
    let scroller: LyricScroller
    let start: Int

    func makeNSView(context: Context) -> FinderView {
        let view = FinderView()
        view.scroller = scroller
        view.start = start
        return view
    }

    func updateNSView(_ view: FinderView, context: Context) { view.start = start }

    final class FinderView: NSView {
        weak var scroller: LyricScroller?
        var start = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let found = enclosingScrollView else { return }
            scroller?.attach(found, start: start)
        }
    }
}

private struct LyricRow: View {
    let line: LyricLine
    let next: LyricLine?
    /// Lines away from the one being sung.
    let distance: Int
    @ObservedObject var media: MediaController
    let sweep: Bool
    let size: CGFloat
    let sweepLimit: Int
    @State private var hovering = false

    var body: some View {
        Button { media.seek(to: line.time) } label: {
            Group {
                // The line just sung stays the same view while it dims. Swapping it for plain text at that moment
                // would show both for an instant, one slightly bigger than the other.
                if distance == 0 || distance == -1, sweep, !line.text.isEmpty, line.text.count < sweepLimit {
                    SweepLine(text: line.text, size: size, start: line.time, duration: SweepLine.length(of: line, until: next), media: media,
                              stamp: media.sampledAt, playing: media.isPlaying)
                        .opacity(distance == 0 ? 1 : (hovering ? 0.85 : 0.4))
                        .transition(.identity)
                } else {
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: size, weight: .bold))
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(.white.opacity(distance == 0 ? 1 : (hovering ? 0.85 : max(0.45 - 0.05 * Double(abs(distance)), 0.2))))
                        .transition(.identity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .scaleEffect(distance == 0 ? 1 : 0.95, anchor: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: distance == 0)
        .help("Go to this line")
    }
}
