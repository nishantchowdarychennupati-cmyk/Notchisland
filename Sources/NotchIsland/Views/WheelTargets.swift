import SwiftUI

/// Things in the island the mouse wheel turns, like knobs: point at one and roll.
enum WheelTarget: Hashable {
    case tabs, volume, brightness, scrub, dial, month
    /// One app's slider in the volume mixer.
    case app(String)
}

/// Remembers where each of them is on the island. Not observed by anything: it's only looked at when the
/// wheel turns, so keeping it up to date costs no redraws.
final class WheelTargets {
    private struct Entry {
        let target: WheelTarget
        var frame: CGRect
        var turn: (Double) -> Void
    }

    /// By view rather than by kind: while one tab slides out and the next slides in, there can be two volume
    /// sliders, and the one leaving mustn't take the other with it.
    private var entries: [UUID: Entry] = [:]

    func place(_ id: UUID, _ target: WheelTarget, frame: CGRect, turn: @escaping (Double) -> Void) {
        entries[id] = Entry(target: target, frame: frame, turn: turn)
    }

    func remove(_ id: UUID) { entries[id] = nil }

    /// Keeps the action current, so it works with today's values and not those from when the view appeared.
    func refresh(_ id: UUID, turn: @escaping (Double) -> Void) { entries[id]?.turn = turn }

    /// What the wheel does at a point. The smallest target there wins (a slider inside a bigger area).
    func action(at point: CGPoint) -> ((Double) -> Void)? {
        entries.values.filter { $0.frame.contains(point) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?.turn
    }
}

private struct WheelTargetsKey: EnvironmentKey {
    static let defaultValue: WheelTargets? = nil
}

extension EnvironmentValues {
    /// Set inside the island; nil in module windows, where the wheel scrolls as usual.
    var wheelTargets: WheelTargets? {
        get { self[WheelTargetsKey.self] }
        set { self[WheelTargetsKey.self] = newValue }
    }
}

extension View {
    /// Lets the mouse wheel turn this. `action` gets the number of steps, positive for rolling away from you.
    func wheelTarget(_ target: WheelTarget, outset: CGFloat = 4, action: @escaping (Double) -> Void) -> some View {
        modifier(WheelTargetModifier(target: target, outset: outset, action: action))
    }
}

private struct WheelTargetModifier: ViewModifier {
    let target: WheelTarget
    let outset: CGFloat
    let action: (Double) -> Void
    @Environment(\.wheelTargets) private var targets
    @State private var id = UUID()

    func body(content: Content) -> some View {
        targets?.refresh(id, turn: action)
        return content.background {
            if let targets {
                GeometryReader { geo in
                    let frame = geo.frame(in: .global).insetBy(dx: -outset, dy: -outset)
                    Color.clear
                        .onAppear { targets.place(id, target, frame: frame, turn: action) }
                        .onChange(of: frame) { _, new in targets.place(id, target, frame: new, turn: action) }
                        .onDisappear { targets.remove(id) }
                }
            }
        }
    }
}

/// A row that scrolls sideways. Where it goes on, it fades out instead of being cut off, and for people without a trackpad
/// there's an arrow while the pointer is on it.
struct SideScroller<Content: View>: View {
    var spacing: CGFloat = 8
    /// How far one click of an arrow goes.
    var page: CGFloat = 320
    /// So many that only those in view are drawn.
    var isLong = false
    /// (Too much for a row that's hardly higher than they are.)
    var hasArrows = true
    @ViewBuilder let content: () -> Content

    /// Whether there's more that way. Only that, and not how far it has scrolled: the row would be made anew with every step.
    @State private var hasLeft = false
    @State private var hasRight = false
    @State private var hovering = false
    @State private var scroller = SideScrollProxy()

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Group { if isLong { LazyHStack(spacing: spacing, content: content) } else { HStack(spacing: spacing, content: content) } }
                .background(SideScrollReader(proxy: scroller) { x, width, visible in
                    let left = x > 4, right = x < width - visible - 4
                    if left != hasLeft { hasLeft = left }
                    if right != hasRight { hasRight = right }
                })
        }
        // (The middle reaches under both ends. Side by side they'd leave a hairline through whatever lies there, at every size
        // where their edges fall between two pixels.)
        .mask {
            ZStack {
                Color.black.padding(.horizontal, 17.5)
                HStack(spacing: 0) {
                    end(.leading, goesOn: hasLeft)
                    Spacer(minLength: 0)
                    end(.trailing, goesOn: hasRight)
                }
            }
        }
        .overlay(alignment: .leading) {
            if hasArrows { arrow("chevron.left", "Further left", shown: hasLeft) { scroller.scroll(by: -page) }.padding(.leading, 4) }
        }
        .overlay(alignment: .trailing) {
            if hasArrows { arrow("chevron.right", "Further right", shown: hasRight) { scroller.scroll(by: page) }.padding(.trailing, 4) }
        }
        .onHover { if hasArrows { hovering = $0 } }
    }

    private func end(_ side: UnitPoint, goesOn: Bool) -> some View {
        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.85)], startPoint: side, endPoint: side == .leading ? .trailing : .leading)
            .overlay(Color.black.opacity(goesOn ? 0 : 1))
            .frame(width: 20)
            .animation(Motion.quick, value: goesOn)
    }

    private func arrow(_ symbol: String, _ name: String, shown: Bool, action: @escaping () -> Void) -> some View {
        let visible = shown && hovering
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(.black.opacity(0.72)).overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.75)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .opacity(visible ? 1 : 0)
        .scaleEffect(visible ? 1 : 0.7)
        .allowsHitTesting(visible)
        .accessibilityLabel(name)
        .accessibilityHidden(!shown)
        .animation(Motion.quick, value: visible)
    }
}

/// Reaches the AppKit scroll view behind a SwiftUI one, to read where it is and glide it along.
final class SideScrollProxy {
    weak var scrollView: NSScrollView?

    func scroll(by distance: CGFloat) {
        guard let scrollView, let document = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let most = max(document.frame.width - clip.bounds.width, 0)
        let x = min(max(clip.bounds.origin.x + distance, 0), most)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.38
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.9, 0.3, 1)
            context.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(NSPoint(x: x, y: clip.bounds.origin.y))
            scrollView.reflectScrolledClipView(clip)
        }
    }
}

private struct SideScrollReader: NSViewRepresentable {
    let proxy: SideScrollProxy
    let changed: (CGFloat, CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.proxy = proxy
        view.changed = changed
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.changed = changed
        DispatchQueue.main.async { [weak view] in view?.report() }
    }

    final class ReaderView: NSView {
        weak var proxy: SideScrollProxy?
        var changed: ((CGFloat, CGFloat, CGFloat) -> Void)?
        private var observer: NSObjectProtocol?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil, let scrollView = enclosingScrollView else { return }
            proxy?.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView,
                                                              queue: .main) { [weak self] _ in self?.report() }
            DispatchQueue.main.async { [weak self] in self?.report() }
        }

        func report() {
            guard let scrollView = enclosingScrollView, let document = scrollView.documentView else { return }
            let clip = scrollView.contentView.bounds
            changed?(clip.origin.x, document.frame.width, clip.width)
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
