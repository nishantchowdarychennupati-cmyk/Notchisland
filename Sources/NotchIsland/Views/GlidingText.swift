import SwiftUI

/// One line. When it's too long for its place it glides past now and then, as on the iPhone, instead of ending in “…”.
struct GlidingText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let color: Color
    @Environment(\.islandIsOpen) private var isOpen
    /// How wide it is, and how wide it may be.
    @State private var width: CGFloat = 0
    @State private var room: CGFloat = 0

    init(_ text: String, size: CGFloat, weight: Font.Weight, color: Color = .white) {
        (self.text, self.size, self.weight, self.color) = (text, size, weight, color)
    }

    private var line: some View { Text(text).font(.system(size: size, weight: weight)).foregroundStyle(color).lineLimit(1) }

    var body: some View {
        let glides = room > 0 && width > room + 1 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // (The plain line keeps the place, so everything around it stays as it is.)
        line
            .opacity(glides ? 0 : 1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .background(alignment: .leading) {
                line.fixedSize().hidden().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .overlay(alignment: .leading) {
                if glides {
                    Belt(look: "\(text)|\(size)|\(weight)|\(color)", distance: width + Belt.gap, isOpen: isOpen) {
                        AnyView(HStack(spacing: Belt.gap) { line; line }.fixedSize())
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// The line twice, one behind the other, drawn along by macOS itself: that stays even whatever the app is busy with, and the
/// app has nothing to do for it. (Moved picture by picture, it cost a fifth of a processor core.)
private struct Belt: NSViewRepresentable {
    /// Between its end and where it begins again.
    static let gap: CGFloat = 44
    /// What it looks like, in one word, to know when it has changed.
    let look: String
    let distance: CGFloat
    let isOpen: Bool
    let words: () -> AnyView

    func makeNSView(context: Context) -> BeltView { BeltView() }
    func updateNSView(_ view: BeltView, context: Context) { view.show(self) }

    final class BeltView: NSView {
        private let words = NSHostingView(rootView: AnyView(EmptyView()))
        private let edges = CAGradientLayer()
        private var look = "", distance: CGFloat = 0, isOpen = false, isNew = false

        private static let speed = 36.0
        private static let plain = [NSColor.black, .black, .black, .clear].map(\.cgColor)
        private static let soft = [NSColor.clear, .black, .black, .clear].map(\.cgColor)

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            words.safeAreaRegions = []
            words.setAccessibilityHidden(true)
            addSubview(words)
            edges.startPoint = CGPoint(x: 0, y: 0.5)
            edges.endPoint = CGPoint(x: 1, y: 0.5)
            edges.colors = Self.plain
            layer?.mask = edges
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ belt: Belt) {
            let isOther = belt.look != look || abs(belt.distance - distance) > 0.5
            if isOther {
                (look, distance) = (belt.look, belt.distance)
                words.rootView = belt.words()
            }
            // (While the island closes it goes on as it was; nothing jumps.)
            if belt.isOpen, isOther || !isOpen { isNew = true }
            isOpen = belt.isOpen
            if isOther || isNew { needsLayout = true }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Movement is dropped while a view is off the screen.
            if window != nil, isOpen { isNew = true; needsLayout = true }
        }

        override func layout() {
            super.layout()
            words.frame = CGRect(origin: .zero, size: words.fittingSize)
            guard bounds.width > 40 else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // (Room for what hangs below the line.)
            edges.frame = bounds.insetBy(dx: 0, dy: -4)
            edges.locations = [0, 14 / bounds.width, 1 - 22 / bounds.width, 1].map { NSNumber(value: Double($0)) }
            CATransaction.commit()
            guard isNew, window != nil else { return }
            isNew = false
            start()
        }

        /// First time to read the beginning, then once past, and a good while of rest. After a few times it stays where it is.
        private func start() {
            let trip = Double(distance) / Self.speed, rest = 7.0, rounds = 4
            let whole = 2.2 + trip + Double(rounds - 1) * (rest + trip)
            let even = CAMediaTimingFunction(name: .linear), gentle = CAMediaTimingFunction(controlPoints: 0.1, 0.04, 0.9, 0.96)
            var places: [CGFloat] = [0], placeTimes = [0.0], ways: [CAMediaTimingFunction] = []
            var looks = [Self.plain], lookTimes = [0.0]
            for round in 0..<rounds {
                let begin = 2.2 + Double(round) * (rest + trip), end = begin + trip
                // At the end the second one stands exactly where the first began: nobody sees it start from there again.
                places += [0, -distance, 0]; placeTimes += [begin, end, end]; ways += [even, gentle, even]
                looks += [Self.plain, Self.soft, Self.soft, Self.plain]
                lookTimes += [begin, begin + 0.35, end - 0.3, end]
            }
            func way(_ key: String, _ values: [Any], _ times: [Double]) -> CAKeyframeAnimation {
                let movement = CAKeyframeAnimation(keyPath: key)
                movement.values = values
                movement.keyTimes = times.map { NSNumber(value: $0 / whole) }
                movement.duration = whole
                return movement
            }
            let move = way("position.x", places, placeTimes)
            move.isAdditive = true
            move.timingFunctions = ways
            words.layer?.add(move, forKey: "glide")
            edges.add(way("colors", looks, lookTimes), forKey: "glide")
        }
    }
}
