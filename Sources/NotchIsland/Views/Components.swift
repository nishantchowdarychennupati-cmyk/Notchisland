import AppKit
import Combine
import SwiftUI

/// The island outline, with the continuous curvature Apple uses for its hardware, windows and icons (the
/// edge eases into the curve instead of switching to it, which is what makes plain rounded corners look
/// slightly off next to them).
///
/// Around a camera housing it has a flat top that flares into the menu bar. On screens without one it
/// floats just below the top edge as a pill (`gap` > 0).
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var gap: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(topRadius, AnimatablePair(bottomRadius, gap)) }
        set { topRadius = newValue.first; bottomRadius = newValue.second.first; gap = newValue.second.second }
    }

    /// A continuous corner starts bending 1.53 radii before the corner.
    private static let reach: CGFloat = 1.528665

    func path(in rect: CGRect) -> Path {
        gap > 0.01 ? pill(in: rect) : attached(in: rect)
    }

    /// How long the straight part of the lower edge is, between the round corners of an island this wide.
    func straightEdge(_ width: CGFloat) -> CGFloat { width - 2 * Self.reach * bottomRadius }

    private func attached(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let left = rect.minX + t
        let right = rect.maxX - t
        let room = min((rect.height - t) / Self.reach, (right - left) / 2 / Self.reach)
        let b = max(0, min(bottomRadius, room))

        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addCurve(to: CGPoint(x: left, y: rect.minY + t),
                   control1: CGPoint(x: rect.minX + t * 0.5523, y: rect.minY),
                   control2: CGPoint(x: left, y: rect.minY + t * 0.4477))
        Self.corner(&p, at: CGPoint(x: left, y: rect.maxY), radius: b, from: CGVector(dx: 0, dy: -1), to: CGVector(dx: 1, dy: 0))
        Self.corner(&p, at: CGPoint(x: right, y: rect.maxY), radius: b, from: CGVector(dx: -1, dy: 0), to: CGVector(dx: 0, dy: -1))
        p.addLine(to: CGPoint(x: right, y: rect.minY + t))
        p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                   control1: CGPoint(x: right, y: rect.minY + t * 0.4477),
                   control2: CGPoint(x: rect.maxX - t * 0.5523, y: rect.minY))
        p.closeSubpath()
        return p
    }

    private func pill(in full: CGRect) -> Path {
        let rect = CGRect(x: full.minX, y: full.minY + gap, width: full.width, height: max(full.height - gap, 1))
        let half = min(rect.width, rect.height) / 2
        // A true pill has plain round ends; continuous corners need room to ease in.
        if bottomRadius >= half - 0.5 { return Path(roundedRect: rect, cornerRadius: half) }
        let r = min(bottomRadius, half / Self.reach * 1.2, half)
        return Path(roundedRect: rect, cornerRadius: r, style: .continuous)
    }

    /// One continuous corner. `from` points back along the edge we arrive on, `to` along the one we leave on.
    private static func corner(_ p: inout Path, at c: CGPoint, radius r: CGFloat, from a: CGVector, to b: CGVector) {
        func at(_ along: CGFloat, _ away: CGFloat) -> CGPoint {
            CGPoint(x: c.x + a.dx * along * r + b.dx * away * r, y: c.y + a.dy * along * r + b.dy * away * r)
        }
        p.addLine(to: at(reach, 0))
        p.addCurve(to: at(0.631494, 0.074911), control1: at(1.088493, 0), control2: at(0.868407, 0))
        p.addCurve(to: at(0.074911, 0.631494), control1: at(0.372824, 0.169060), control2: at(0.169060, 0.372824))
        p.addCurve(to: at(0, reach), control1: at(0, 0.868407), control2: at(0, 1.088493))
    }
}

extension InsettableShape {
    /// A hairline that catches the light. For shapes that change their size: a line drawn with a gradient would be painted anew
    /// by the processor in every frame, a plain one under a mask isn't.
    func litRim(_ light: [Double], lineWidth: CGFloat = 0.75) -> some View {
        strokeBorder(.white, lineWidth: lineWidth)
            .mask { LinearGradient(colors: light.map { .black.opacity($0) }, startPoint: .top, endPoint: .bottom) }
    }
}

// MARK: - Liquid Glass (macOS 26+) with graceful fallback

extension View {
    /// Liquid Glass on macOS 26 and later; a frosted material on older systems.
    /// `clear` is the see-through variant, which bends what's behind it instead of frosting it.
    @ViewBuilder
    func liquidGlass<S: Shape>(in shape: S, interactive: Bool = false, clear: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            self.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            self.background(VisualEffectBackground().clipShape(shape))
        }
        #else
        self.background(VisualEffectBackground().clipShape(shape))
        #endif
    }

    /// Translucent card used for widgets inside the island: a soft top-lit surface with a fine rim
    /// that catches the light along its top edge, like frosted glass.
    func islandCard(cornerRadius: CGFloat = 16) -> some View {
        self.background(IslandCardSurface(cornerRadius: cornerRadius))
    }
}

struct IslandCardSurface: View {
    let cornerRadius: CGFloat
    @Environment(\.onGlass) private var onGlass
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(colors: [.white.opacity(0.085), .white.opacity(0.045)], startPoint: .top, endPoint: .bottom))
            .overlay(shape.fill(.white.opacity(0.028)).opacity(hovering ? 1 : 0))
            // On glass, cards are lightly smoked so their text stays readable over a bright window.
            .background(shape.fill(.black.opacity(onGlass ? 0.2 : 0)))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [.white.opacity(onGlass ? 0.3 : 0.16), .white.opacity(0.05), .white.opacity(onGlass ? 0.13 : 0.07)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75
                )
            )
            .overlay(CardLight(cornerRadius: cornerRadius))
            .onHover { inside in withAnimation(.easeOut(duration: 0.18)) { hovering = inside } }
    }
}

/// A soft light under the pointer that catches the edge of the card. Core Animation moves it, so nothing in the
/// island is laid out or drawn again while the pointer travels.
private struct CardLight: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> LightView { LightView() }
    func updateNSView(_ view: LightView, context: Context) { view.radius = cornerRadius }

    final class LightView: NSView {
        private let glow = CAGradientLayer(), rim = CAGradientLayer(), edge = CAShapeLayer()
        private static let reach: CGFloat = 300
        var radius: CGFloat = 16 { didSet { if radius != oldValue { needsLayout = true } } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.cornerCurve = .continuous
            for (light, strength) in [(glow, CGFloat(0.09)), (rim, CGFloat(0.55))] {
                light.type = .radial
                light.colors = [CGColor(gray: 1, alpha: strength), CGColor(gray: 1, alpha: strength * 0.42), CGColor(gray: 1, alpha: 0)]
                light.locations = [0, 0.45, 1]
                light.startPoint = CGPoint(x: 0.5, y: 0.5)
                light.endPoint = CGPoint(x: 1, y: 1)
                light.bounds = CGRect(x: 0, y: 0, width: Self.reach, height: Self.reach)
            }
            // The rim shows only where the edge is, wherever the light goes.
            let frame = CALayer()
            frame.name = "rim"
            edge.fillColor = nil
            edge.strokeColor = .white
            edge.lineWidth = 1.5
            frame.mask = edge
            frame.addSublayer(rim)
            layer?.addSublayer(glow)
            layer?.addSublayer(frame)
            layer?.opacity = 0
        }
        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.cornerRadius = radius
            layer?.sublayers?.first { $0.name == "rim" }?.frame = bounds
            edge.frame = bounds
            edge.path = Path(roundedRect: bounds, cornerRadius: radius, style: .continuous).cgPath
            CATransaction.commit()
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        }

        private func shine(_ event: NSEvent, glide: Double) {
            let point = convert(event.locationInWindow, from: nil)
            CATransaction.begin()
            CATransaction.setAnimationDuration(glide)
            CATransaction.setDisableActions(glide == 0)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
            glow.position = point
            rim.position = point
            CATransaction.commit()
        }
        private func fade(to opacity: Float, in seconds: Double) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(seconds)
            layer?.opacity = opacity
            CATransaction.commit()
        }

        override func mouseEntered(with event: NSEvent) { shine(event, glide: 0); fade(to: 1, in: 0.22) }
        override func mouseMoved(with event: NSEvent) { shine(event, glide: 0.09) }
        override func mouseExited(with event: NSEvent) { fade(to: 0, in: 0.35) }
    }
}

/// The one glass surface shared by every floating panel (baskets, previews, lock screen cards), so they
/// all match the island: clear or tinted glass, a light dim for legibility and a rim that catches the light.
struct GlassSurface<S: InsettableShape>: View {
    let shape: S
    let tint: Color?
    @ObservedObject private var prefs: Preferences

    init(shape: S, tint: Color? = nil) {
        self.shape = shape
        self.tint = tint
        prefs = Preferences.shared
    }

    var body: some View {
        ZStack {
            if prefs.islandStyle.isGlass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                Color.clear.liquidGlass(in: shape, clear: prefs.islandStyle == .clear)
                shape.fill(.black.opacity(prefs.glassDim + 0.06))
            } else {
                shape.fill(Color(white: 0.07))
            }
            if let tint {
                shape.fill(LinearGradient(colors: [tint.opacity(0.26), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom))
            }
            shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.07), .white.opacity(0.16)],
                               startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75
            )
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Always-active behind-window blur (SwiftUI materials dim in non-key panels).
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

/// Animated border glow around the island. The rainbow only animates while visible and not in Low Power Mode.
struct GlowBorder: View {
    let shape: NotchShape
    let style: GlowStyle
    let accent: Color
    let animate: Bool
    var intensity: Double = 1

    var body: some View {
        switch style {
        case .off:
            EmptyView()
        case .accent:
            shape
                .stroke(accent.opacity(min(1, 0.8 * intensity)), lineWidth: 1.5 * intensity)
                .shadow(color: accent.opacity(min(1, 0.7 * intensity)), radius: 8 * intensity)
        case .rainbow:
            RainbowGlow(shape: shape, animate: animate, intensity: intensity)
        }
    }
}

/// The rainbow rim. The colours cycle with a hue rotation that the render server animates on its own,
/// so SwiftUI doesn't rebuild the stroke and its shadow on every frame (that was ~30 redraws a second).
private struct RainbowGlow: View {
    let shape: NotchShape
    let animate: Bool
    let intensity: Double
    @State private var spin = false

    var body: some View {
        // (Cut to the line, not used to draw it: that would be painted anew in every frame in which the island grows.)
        AngularGradient(colors: [.pink, .orange, .yellow, .green, .cyan, .blue, .purple, .pink], center: .center)
            .padding(-2 * intensity)
            .mask { shape.stroke(.black, lineWidth: 1.8 * intensity) }
            .shadow(color: .purple.opacity(min(1, 0.5 * intensity)), radius: 8 * intensity)
            .hueRotation(.degrees(spin ? 360 : 0))
            .animation(animate ? .linear(duration: 6).repeatForever(autoreverses: false) : .default, value: spin)
            .onAppear { spin = animate }
            .onChange(of: animate) { _, on in spin = on }
    }
}

/// Slow glow pulse around the closed island while music plays.
struct BreathingGlow: View {
    let shape: NotchShape
    let color: Color
    var intensity: Double = 1

    @State private var bright = false

    /// A fixed glow whose opacity breathes. Animating only opacity is nearly free for the GPU, whereas
    /// the old version re-blurred a changing shadow radius 15 times a second for as long as music played.
    var body: some View {
        shape
            .stroke(color.opacity(0.7), lineWidth: 1.2 * intensity)
            .shadow(color: color.opacity(0.6 * min(intensity, 1.5)), radius: 9 * intensity)
            .opacity(bright ? 1 : 0.35)
            .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: bright)
            .onAppear { bright = true }
    }
}

// MARK: - Artwork

struct ArtworkView: View {
    let image: NSImage?
    let cornerRadius: CGFloat
    var accent: Color = .white
    var spinning = false
    /// 1 or -1 to bring a new cover in from that side (0 dissolves it).
    var slide: CGFloat = 0

    private var change: AnyTransition {
        if slide == 0 || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return AnyTransition.opacity }
        return AnyTransition.push(from: slide > 0 ? .trailing : .leading)
    }

    var body: some View {
        ZStack {
            if let image {
                // The picture fills the box without ever being larger than it: a wide video thumbnail used to
                // stretch this view to its own width and cover the text beside it.
                Color.clear
                    // (A cover is five times as large as it's shown beside the notch. Drawn with all its points, it isn't jagged there.)
                    .overlay { Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
                    .clipped()
                    // A new cover dissolves over the old one (or slides in) instead of popping in.
                    .id(ObjectIdentifier(image))
                    .transition(change)
            } else {
                Color.white.opacity(0.09)
                GeometryReader { geo in
                    Image(systemName: "music.note")
                        .font(.system(size: max(10, geo.size.width * 0.32), weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
        .clipShape(spinning ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        .modifier(SpinModifier(active: spinning))
        .animation(slide == 0 ? .easeInOut(duration: 0.4) : .spring(response: 0.46, dampingFraction: 0.86), value: image.map { ObjectIdentifier($0) })
    }
}

/// Slowly rotates a view like a record (only while playing).
struct SpinModifier: ViewModifier {
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            SpinningContent(content: content)
        } else {
            content
        }
    }
}

// MARK: - Audio visualizer

struct AudioVisualizer: View {
    var style: VisualizerStyle
    var playing: Bool
    var animate: Bool
    var color: Color
    var height: CGFloat = 14
    /// When given (and running), the bars follow the real sound instead of a made-up rhythm.
    var tap: AudioTap? = nil

    var body: some View {
        if let tap, style != .off, animate {
            LiveLevels(tap: tap, style: style, color: color, height: height) { simulated }
        } else {
            simulated
        }
    }

    @ViewBuilder private var simulated: some View {
        switch style {
        case .off:
            Image(systemName: playing ? "waveform" : "pause.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
        case .pulse:
            TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: !animate)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let s = animate ? 0.7 + 0.3 * abs(sin(t * 3.2)) : 0.6
                ZStack {
                    Circle().fill(color.opacity(0.25)).frame(width: height * s * 1.3, height: height * s * 1.3)
                    Circle().fill(color).frame(width: height * 0.55, height: height * 0.55)
                }
                .frame(width: height * 1.3, height: height)
            }
        case .bars, .wave:
            LayerBars(style: style, mode: animate ? .rhythm : .rest(playing: playing), color: color, height: height)
        }
    }
}

/// The visualizer's bars as Core Animation layers. The repeating rhythm runs in the system's render
/// server, so while music plays the app itself has nothing to do; live sound levels only nudge a few layers.
struct LayerBars: View {
    enum Mode: Equatable {
        case rhythm
        case rest(playing: Bool)
        case live
    }

    let style: VisualizerStyle
    let mode: Mode
    let color: Color
    let height: CGFloat
    var tap: AudioTap? = nil

    static func width(_ style: VisualizerStyle) -> CGFloat { style == .bars ? 16 : 19.5 }

    var body: some View {
        Host(style: style, mode: mode, color: color, height: height, tap: tap)
            .frame(width: Self.width(style), height: height)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    private struct Host: NSViewRepresentable {
        let style: VisualizerStyle
        let mode: Mode
        let color: Color
        let height: CGFloat
        let tap: AudioTap?

        func makeNSView(context: Context) -> BarsView { BarsView() }

        func updateNSView(_ view: BarsView, context: Context) {
            view.configure(style: style, mode: mode, color: NSColor(color).cgColor, height: height, tap: tap)
        }
    }
}

final class BarsView: NSView {
    private var bars: [CALayer] = []
    private var style: VisualizerStyle?
    private var mode: LayerBars.Mode?
    private var barHeight: CGFloat = 0
    private var stream: AnyCancellable?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Layer animations are dropped while a view is out of its window; start them again.
        if window != nil, mode == .rhythm { startRhythm() }
    }

    func configure(style: VisualizerStyle, mode: LayerBars.Mode, color: CGColor, height: CGFloat, tap: AudioTap?) {
        if style != self.style || height != barHeight { build(style: style, height: height); self.mode = nil }
        for bar in bars where bar.backgroundColor != color { bar.backgroundColor = color }
        guard mode != self.mode else { return }
        self.mode = mode
        stream = nil
        switch mode {
        case .rhythm:
            startRhythm()
        case .rest(let playing):
            settle(playing: playing)
        case .live:
            bars.forEach { $0.removeAnimation(forKey: "rhythm") }
            stream = tap?.levels.sink { [weak self] levels in self?.follow(levels) }
        }
    }

    private func build(style: VisualizerStyle, height: CGFloat) {
        self.style = style
        barHeight = height
        bars.forEach { $0.removeFromSuperlayer() }
        let count = style == .bars ? 4 : 6
        let width: CGFloat = style == .bars ? 2.5 : 2
        let gap: CGFloat = style == .bars ? 2 : 1.5
        bars = (0..<count).map { i in
            let bar = CALayer()
            bar.cornerRadius = width / 2
            bar.bounds = CGRect(x: 0, y: 0, width: width, height: width)
            bar.position = CGPoint(x: CGFloat(i) * (width + gap) + width / 2, y: height / 2)
            bar.actions = ["bounds": NSNull(), "position": NSNull(), "backgroundColor": NSNull()]
            layer?.addSublayer(bar)
            return bar
        }
    }

    /// Each bar loops over its own length, so together they don't visibly repeat.
    private func startRhythm() {
        for (i, bar) in bars.enumerated() {
            guard bar.animation(forKey: "rhythm") == nil else { continue }
            let d = Double(i)
            let duration: Double = style == .bars ? 2.3 + d * 0.61 : 1.05
            let steps = 24
            let animation = CAKeyframeAnimation(keyPath: "bounds.size.height")
            let isBars = style == .bars
            let speed: Double = i.isMultiple(of: 2) ? 1.5 : 2
            let least = bar.bounds.width
            let full = barHeight
            var heights: [CGFloat] = []
            for step in 0...steps {
                // Whole numbers of cycles, so the end of the loop meets its start.
                let t: Double = Double(step) / Double(steps) * 2 * Double.pi
                let level: Double
                if isBars {
                    let beat: Double = abs(sin(t * speed + d * 1.3))
                    let swell: Double = 0.75 + 0.25 * sin(t + d)
                    level = 0.28 + 0.72 * beat * swell
                } else {
                    let wave: Double = 0.5 + 0.5 * sin(t - d * 0.9)
                    level = 0.3 + 0.7 * wave
                }
                heights.append(max(least, full * CGFloat(level)))
            }
            animation.values = heights
            animation.duration = duration
            animation.repeatCount = .infinity
            animation.calculationMode = .cubic
            // The bars don't need the full 60–120 frames a second.
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
            bar.add(animation, forKey: "rhythm")
        }
    }

    private func settle(playing: Bool) {
        for (i, bar) in bars.enumerated() {
            let from = bar.presentation()?.bounds.height ?? bar.bounds.height
            bar.removeAnimation(forKey: "rhythm")
            let level: Double = playing ? 0.35 + 0.25 * sin(Double(i) * 1.7) : 0.22
            let to = max(bar.bounds.width, barHeight * CGFloat(level))
            set(bar, from: from, to: to, duration: 0.35)
        }
    }

    private func follow(_ levels: [Float]) {
        guard levels.count >= 6 else { return }
        let picked = style == .bars ? [levels[0], levels[1], levels[3], levels[5]] : levels
        for (bar, level) in zip(bars, picked) {
            let from = bar.presentation()?.bounds.height ?? bar.bounds.height
            let share = CGFloat(0.18 + 0.82 * level)
            set(bar, from: from, to: max(bar.bounds.width, barHeight * share), duration: 0.09)
        }
    }

    private func set(_ bar: CALayer, from: CGFloat, to: CGFloat, duration: Double) {
        guard abs(from - to) > 0.2 || abs(bar.bounds.height - to) > 0.2 else { return }
        bar.bounds.size.height = to
        let animation = CABasicAnimation(keyPath: "bounds.size.height")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        bar.add(animation, forKey: "level")
    }
}

// MARK: - Progress that glides

/// The filled part of a song's progress bar.
///
/// It moves by about a point a second, which showed as small ticks. Here Core Animation moves it, outside the app and
/// between the pixels, so it glides and costs next to nothing. The app only speaks up when the song is paused, skipped
/// or changed.
struct GlidingBar: NSViewRepresentable {
    /// Seconds into the song, and how long it is.
    let position: Double
    let duration: Double
    let isMoving: Bool
    let color: Color

    func makeNSView(context: Context) -> BarView { BarView() }
    func updateNSView(_ view: BarView, context: Context) {
        view.show(position, of: duration, isMoving: isMoving, color: NSColor(color).cgColor)
    }

    final class BarView: NSView {
        private let fill = CALayer()
        private var start = 0.0, duration = 0.0, isMoving = false, since = CACurrentMediaTime(), drawnWidth: CGFloat = -1

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            fill.anchorPoint = CGPoint(x: 0, y: 0.5)
            fill.cornerCurve = .continuous
            fill.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
            layer?.addSublayer(fill)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        /// Where it is by now, going by what was said last.
        private var now: Double { min(start + (isMoving ? CACurrentMediaTime() - since : 0), duration) }

        func show(_ position: Double, of duration: Double, isMoving: Bool, color: CGColor) {
            if fill.backgroundColor != color { fill.backgroundColor = color }
            let isSame = duration == self.duration && isMoving == self.isMoving
            // On its way already, and in the right place.
            if isSame, isMoving, abs(now - position) < 0.4 { return }
            if isSame, !isMoving, abs(start - position) < 0.001 { return }
            // Skipping ahead or back slides there; following your finger, or another song, doesn't.
            let slides = isMoving && self.isMoving && duration == self.duration
            (start, self.duration, self.isMoving, since) = (min(max(position, 0), max(duration, 0)), duration, isMoving, CACurrentMediaTime())
            draw(sliding: slides)
        }

        override func layout() {
            super.layout()
            fill.position = CGPoint(x: 0, y: bounds.midY)
            fill.bounds.size.height = bounds.height
            fill.cornerRadius = bounds.height / 2
            if bounds.width != drawnWidth { draw(sliding: false) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Animations are dropped while a view is out of its window.
            if window != nil { draw(sliding: false) }
        }

        private func draw(sliding: Bool) {
            let full = bounds.width
            drawnWidth = full
            guard full > 0, duration > 0 else { return fill.bounds.size.width = 0 }
            let at = now, from = full * CGFloat(at / duration), left = duration - at
            let before = fill.presentation()?.bounds.width ?? from
            fill.removeAnimation(forKey: "glide")
            fill.bounds.size.width = isMoving ? full : from
            guard isMoving, left > 0.05 else { return }
            let glide = CAKeyframeAnimation(keyPath: "bounds.size.width")
            let slide = sliding && left > 1 ? 0.28 : 0
            glide.values = slide > 0 ? [before, full * CGFloat((at + slide) / duration), full] : [from, full]
            glide.keyTimes = slide > 0 ? [0, NSNumber(value: slide / left), 1] : [0, 1]
            glide.timingFunctions = slide > 0 ? [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .linear)] : [CAMediaTimingFunction(name: .linear)]
            glide.duration = left
            // It moves a few pixels a second: this is plenty, and lets the graphics chip rest.
            glide.preferredFrameRateRange = slide > 0 ? CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60) : CAFrameRateRange(minimum: 10, maximum: 30, preferred: 20)
            fill.add(glide, forKey: "glide")
        }
    }
}

// MARK: - HUD bar and meters

/// iOS-style level bar used by the volume and brightness HUDs.
struct LevelBar: View {
    let value: Double
    var color: Color = .white
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: value)
    }
}

/// Draggable slider in the island's style.
struct IslandSlider: View {
    let value: Double
    let symbol: String
    var color: Color = .white
    var height: CGFloat = 26
    let onChange: (Double) -> Void

    @State private var dragValue: Double?

    var body: some View {
        let shown = dragValue ?? value
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.14))
                Capsule()
                    .fill(color)
                    .frame(width: max(28, geo.size.width * min(max(shown, 0), 1)))
                    // Follows the finger at once, and glides when the change came from elsewhere.
                    .animation(dragValue == nil ? .smooth(duration: 0.25) : nil, value: shown)
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.7))
                    .padding(.leading, 9)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let v = min(max(g.location.x / max(geo.size.width, 1), 0), 1)
                        dragValue = v
                        onChange(v)
                    }
                    .onEnded { _ in dragValue = nil }
            )
        }
        .frame(height: height)
        // (For VoiceOver it's a slider like any other.)
        .accessibilityRepresentation { Slider(value: Binding(get: { min(max(value, 0), 1) }, set: onChange), in: 0...1) }
    }
}

/// Control Center's tall slider: pull it up or down anywhere, or roll the wheel over it. At either end it gives a little.
struct TallSlider: View {
    let value: Double
    let symbol: String
    let name: String
    let onChange: (Double) -> Void
    @State private var dragValue: Double?
    @State private var beyond: CGFloat = 0
    @State private var hovering = false

    var body: some View {
        let shown = min(max(dragValue ?? value, 0), 1), shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.white.opacity(hovering ? 0.17 : 0.13))
                Rectangle().fill(.white.opacity(0.95))
                    .frame(height: geo.size.height * shown)
                    // Follows the finger at once, and glides when the change came from elsewhere.
                    .animation(dragValue == nil ? .smooth(duration: 0.25) : nil, value: shown)
                // Dark on the white part, white above it: the same icon and number twice, each cut off where the other begins.
                face(shown).foregroundStyle(.white.opacity(0.9))
                face(shown).foregroundStyle(.black.opacity(0.62))
                    .mask(alignment: .bottom) { Rectangle().frame(height: geo.size.height * shown).animation(dragValue == nil ? .smooth(duration: 0.25) : nil, value: shown) }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.1), lineWidth: 0.75))
            .contentShape(shape)
            .scaleEffect(x: 1 - abs(beyond) * 0.05, y: 1 + abs(beyond) * 0.05, anchor: beyond > 0 ? .bottom : .top)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let raw = 1 - g.location.y / max(geo.size.height, 1), level = min(max(raw, 0), 1)
                        if level != dragValue, level == 0 || level == 1, dragValue != nil { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
                        dragValue = level
                        // The further beyond the end, the harder it pulls back.
                        let over = raw > 1 ? raw - 1 : raw < 0 ? raw : 0
                        beyond = over / (1 + abs(over)) * 1.6
                        onChange(level)
                    }
                    .onEnded { _ in
                        dragValue = nil
                        withAnimation(Motion.move) { beyond = 0 }
                    }
            )
        }
        .onHover { inside in withAnimation(.easeOut(duration: 0.16)) { hovering = inside } }
        .accessibilityRepresentation { Slider(value: Binding(get: { min(max(value, 0), 1) }, set: onChange), in: 0...1) { Text(name) } }
    }

    private func face(_ shown: Double) -> some View {
        VStack {
            Text("\(Int((shown * 100).rounded()))").font(.system(size: 12, weight: .semibold)).monospacedDigit().opacity(hovering || dragValue != nil ? 1 : 0)
            Spacer(minLength: 0)
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(height: 22)
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity)
    }
}

/// Small line chart for CPU history.
struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let points = values.enumerated().map { index, value in
                CGPoint(
                    x: geo.size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1)),
                    y: geo.size.height * (1 - CGFloat(min(max(value, 0), 1)))
                )
            }
            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: CGPoint(x: first.x, y: geo.size.height))
                    for p in points { path.addLine(to: p) }
                    if let last = points.last { path.addLine(to: CGPoint(x: last.x, y: geo.size.height)) }
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for p in points.dropFirst() { path.addLine(to: p) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Circular gauge.
struct RingGauge: View {
    let value: Double
    let color: Color
    var lineWidth: CGFloat = 5

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(value, 0), 1))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: value)
        }
    }
}

// MARK: - Button styles

/// A button's words stay in one piece: with too little space it's what's around it that gives way. (It may be wider than its words.)
struct NeverNarrower: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        guard let words = subviews.first else { return .zero }
        return words.sizeThatFits(room(proposal, words))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: room(ProposedViewSize(bounds.size), subviews[0]))
    }

    private func room(_ proposal: ProposedViewSize, _ words: LayoutSubview) -> ProposedViewSize {
        let own = words.sizeThatFits(.unspecified).width
        return ProposedViewSize(width: max(proposal.width ?? own, own), height: proposal.height)
    }
}

struct PillButtonStyle: ButtonStyle {
    var tint: Color = .white
    var prominent = false
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        NeverNarrower { HStack(spacing: 4) { configuration.label }.lineLimit(1) }
            .font(.system(size: large ? 13 : 11, weight: .semibold))
            .padding(.horizontal, large ? 14 : 9)
            .padding(.vertical, large ? 7 : 5)
            .foregroundStyle(prominent ? tint.ink : tint)
            .background(
                Capsule().fill(prominent ? tint.opacity(configuration.isPressed ? 0.75 : 0.95)
                                         : Color.white.opacity(configuration.isPressed ? 0.24 : 0.12))
            )
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// As wide as its card: the one thing you came to it for.
struct WideButtonStyle: ButtonStyle {
    var tint: Color = .white
    var prominent = true

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, tint: tint, prominent: prominent) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        let prominent: Bool
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .opacity(isEnabled ? 1 : 0.4)
                .foregroundStyle(prominent && tint.ink == .black ? Color.black.opacity(0.85) : .white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(prominent ? tint : Color.white.opacity(!isEnabled ? 0.05 : hovering ? 0.17 : 0.1)).brightness(prominent && hovering ? 0.06 : 0))
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.965 : 1)
                .animation(Motion.press, value: configuration.isPressed)
                .onHover { inside in withAnimation(.easeOut(duration: 0.14)) { hovering = inside } }
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        IconButtonBody(configuration: configuration, size: size)
    }

    private struct IconButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: size * 0.48, weight: .semibold))
                .foregroundStyle(.white.opacity(hovering ? 1 : 0.8))
                .frame(width: size, height: size)
                .background(
                    Circle()
                        .fill(.white.opacity(configuration.isPressed ? 0.22 : (hovering ? 0.12 : 0)))
                        .overlay(Circle().strokeBorder(.white.opacity(hovering ? 0.12 : 0), lineWidth: 0.5))
                )
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.88 : (hovering ? 1.06 : 1))
                .animation(Motion.press, value: configuration.isPressed)
                .animation(Motion.quick, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Row-style button with hover highlight (lists in the island).
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RowBody(configuration: configuration)
    }

    private struct RowBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.white.opacity(configuration.isPressed ? 0.16 : (hovering ? 0.09 : 0)))
                )
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .animation(Motion.press, value: configuration.isPressed)
                .onHover { hovering = $0 }
        }
    }
}

/// Placeholder shown when a tab needs a permission.
struct PermissionPrompt: View {
    let symbol: String
    let title: String
    let message: String
    let buttonTitle: String
    var tint: Color = .white
    /// Pressed, and macOS's question is on its way.
    var isWaiting = false
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Text(buttonTitle).opacity(isWaiting ? 0 : 1)
                        .overlay { if isWaiting { ProgressView().controlSize(.small).scaleEffect(0.8).transition(.opacity) } }
                }
                .buttonStyle(PillButtonStyle(tint: tint))
                .allowsHitTesting(!isWaiting)
                .animation(Motion.quick, value: isWaiting)
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .islandCard()
    }
}

/// Bars driven by the live audio levels (falls back to the simulated animation while the tap is off).
struct LiveLevels<Fallback: View>: View {
    @ObservedObject var tap: AudioTap
    let style: VisualizerStyle
    let color: Color
    let height: CGFloat
    @ViewBuilder let fallback: () -> Fallback

    var body: some View {
        if tap.isActive && tap.hasSignal {
            if style == .pulse {
                LivePulse(tap: tap, color: color, height: height)
            } else {
                // Bars: 4 bars (bass, low-mid, upper-mid, treble); wave: all 6 bands.
                LayerBars(style: style, mode: .live, color: color, height: height, tap: tap)
            }
        } else {
            fallback()
        }
    }
}

private struct LivePulse: View {
    let tap: AudioTap
    let color: Color
    let height: CGFloat
    @State private var bass: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().fill(color.opacity(0.25)).frame(width: height * (0.6 + 0.7 * bass), height: height * (0.6 + 0.7 * bass))
            Circle().fill(color).frame(width: height * 0.55, height: height * 0.55)
        }
        .frame(width: height * 1.3, height: height)
        .animation(.easeOut(duration: 0.08), value: bass)
        .onReceive(tap.levels) { bass = CGFloat(max($0[0], $0[1])) }
    }
}

extension View {
    /// Within VoiceOver's reach or not, as a whole. (`accessibilityHidden(false)` by itself also brings back everything in there
    /// that's hidden, such as a page that's only being prepared. With a group around it, it doesn't.)
    func reachable(_ isReachable: Bool) -> some View {
        accessibilityElement(children: .contain).accessibilityHidden(!isReachable)
    }

    /// What a button that's only a picture does: for the pointer that rests on it, and by name for VoiceOver.
    func hint(_ text: String) -> some View {
        let end = [": ", " (", ". ", ", ", "; "].compactMap { text.range(of: $0)?.lowerBound }.min() ?? text.endIndex
        return help(text).accessibilityLabel(String(text[..<end]))
    }
}

/// What a player's button is called, from what's drawn on it.
func playerHint(_ symbol: String) -> String {
    let isBack = symbol.contains("backward")
    if symbol.hasPrefix("play") { return "Play" }
    if symbol.hasPrefix("pause") { return "Pause" }
    return symbol.hasSuffix("10") ? (isBack ? "Ten seconds back" : "Ten seconds on") : (isBack ? "Previous" : "Next")
}

/// Reads something again. The arrow goes round once, so you see that it did, even when nothing is new.
struct RefreshButton: View {
    let help: String
    let action: () -> Void
    @State private var turns = 0.0

    var body: some View {
        Button { withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { turns += 1 }; action() } label: { Image(systemName: "arrow.clockwise").rotationEffect(.degrees(turns * 360)) }
            .buttonStyle(IconButtonStyle(size: 20))
            .hint(help)
    }
}

/// What a module shows when there's nothing in it yet: one icon, one line, centred.
struct EmptyHint: View {
    let symbol: String
    let text: String
    /// What to do about it.
    var button = ""
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.4))
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
            if !button.isEmpty { Button(button, action: action).buttonStyle(PillButtonStyle()) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - The parts of a page

/// The parts of a page by name, down its left side. A dot says that something is going on in one you're not looking at.
struct SideMenu<Item: Hashable>: View {
    struct Entry { let item: Item, name: String, symbol: String; var dot: Color? = nil }
    let entries: [Entry]
    @Binding var selection: Item
    @Namespace private var mark

    var body: some View {
        VStack(spacing: 4) {
            ForEach(entries, id: \.item) { entry in
                let isOn = selection == entry.item
                Button { withAnimation(islandSpring) { selection = entry.item } } label: {
                    HStack(spacing: 7) {
                        Image(systemName: entry.symbol).font(.system(size: 11.5, weight: .semibold)).frame(width: 16)
                        Text(entry.name).font(.system(size: 11.5, weight: .semibold)).lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                        if let dot = entry.dot, !isOn { Circle().fill(dot).frame(width: 5, height: 5).transition(.scale.combined(with: .opacity)) }
                    }
                    .foregroundStyle(.white.opacity(isOn ? 1 : 0.6))
                    .padding(.horizontal, 9)
                    .frame(height: entries.count > 4 ? 24 : 30)
                    .background { if isOn { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.15)).matchedGeometryEffect(id: "mark", in: mark) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .frame(width: 116)
    }
}

// MARK: - Staggered entrance

/// Cards cascade in one after another (a few hundredths of a second apart) when the island opens and when you
/// change tabs.
///
/// The open island is built out of sight while the pointer is still on its way, so appearing isn't the moment to
/// start: the cascade would be over before there was anything to see. It waits for the island to really open.
struct StaggerIn: ViewModifier {
    let index: Int
    @Environment(\.islandIsOpen) private var isOpen
    /// Warming up a tab only helps when it's really drawn.
    @Environment(\.isRehearsal) private var isRehearsal

    func body(content: Content) -> some View {
        // (A page you change to comes in as a whole. The cards only follow one another when the island opens.)
        let shown = isOpen || isRehearsal
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let delay = still ? 0 : Double(index) * 0.036
        content
            .animation(shown ? Motion.page.delay(delay) : Self.reset) { view in
                view.offset(y: shown || still ? 0 : 12).scaleEffect(shown || still ? 1 : 0.965, anchor: .top)
            }
            .animation(shown ? .easeOut(duration: 0.18).delay(delay) : Self.reset) { $0.opacity(shown ? 1 : 0) }
    }

    /// While the island closes the cards leave together with everything else. They're only put back afterwards,
    /// where nobody sees it, ready for the next time.
    private static let reset = Animation.linear(duration: 0.01).delay(0.3)
}

extension View {
    func staggerIn(_ index: Int) -> some View { modifier(StaggerIn(index: index)) }
}

// MARK: - Environment

private struct OnGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// True when content sits on see-through glass rather than solid black.
    var onGlass: Bool {
        get { self[OnGlassKey.self] }
        set { self[OnGlassKey.self] = newValue }
    }
}

private struct InModuleWindowKey: EnvironmentKey {
    static let defaultValue = false
}

private struct IslandIsOpenKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False while the open island is only being built, out of sight. (Always true in windows.)
    var islandIsOpen: Bool {
        get { self[IslandIsOpenKey.self] }
        set { self[IslandIsOpenKey.self] = newValue }
    }
}

extension EnvironmentValues {
    /// True when a module is shown in its own window rather than inside the island.
    var inModuleWindow: Bool {
        get { self[InModuleWindowKey.self] }
        set { self[InModuleWindowKey.self] = newValue }
    }
}

/// Turns once every 12 s, driven by a repeating animation instead of a per-frame body rebuild.
private struct SpinningContent<C: View>: View {
    let content: C
    @State private var turned = false

    var body: some View {
        content
            .rotationEffect(.degrees(turned ? 360 : 0))
            .animation(.linear(duration: 12).repeatForever(autoreverses: false), value: turned)
            .onAppear { turned = true }
    }
}

// MARK: - Long lists and texts

/// A long text that's only laid out where you look. (You can select within a block of some forty lines.)
struct LongText: View {
    let pieces: TextPieces
    var spacing: CGFloat = 0

    var body: some View {
        // (Newlines at either end would only be empty space.)
        if let first = pieces.list.first, pieces.list.count == 1 {
            Text(first.text.trimmingCharacters(in: .newlines))
        } else {
            LazyVStack(alignment: .leading, spacing: spacing) {
                ForEach(pieces.list) { piece in
                    Text(piece.id == pieces.list.last?.id ? piece.text.trimmingCharacters(in: .newlines) : piece.text).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// Rows under each other. A long list only builds those in view.
struct Rows<Content: View>: View {
    let count: Int
    var spacing: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        if count > 30 { LazyVStack(alignment: .leading, spacing: spacing, content: content) } else { VStack(alignment: .leading, spacing: spacing, content: content) }
    }
}
