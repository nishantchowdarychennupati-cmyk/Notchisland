import SwiftUI
import UniformTypeIdentifiers

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    /// Only this view follows your fingers; what's inside the island stays as it is.
    @ObservedObject private var motion: IslandMotion
    /// Count alerts: each one sets off a glow and a wobble, also when the last one hasn't faded yet.
    @State private var glows = 0
    @State private var wobbles = 0
    @State private var hasBubbles = false

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        motion = model.motion
    }

    var body: some View {
        let size = model.currentSize
        let flare = model.topRadius
        let shape = NotchShape(topRadius: flare, bottomRadius: model.bottomRadius, gap: model.floatGap)
        let workspace = NSWorkspace.shared
        let glass = prefs.islandStyle.isGlass && !workspace.accessibilityDisplayShouldReduceTransparency
            && !workspace.accessibilityDisplayShouldIncreaseContrast
        let card = model.card
        let expanded = model.isOpen || card != nil
        // Opening has a soft overshoot; closing is quicker and lands without one. While two fingers pull on
        // the island it simply keeps up with them.
        let follow = Animation.interactiveSpring(response: 0.16, dampingFraction: 0.86)
        // (Pulled by a corner, it's exactly where the pointer is.)
        let down: Animation? = model.liveSize != nil ? nil : model.pull != 0 ? follow : (expanded ? islandSpring : islandCloseSpring)
        let across: Animation? = model.liveSize != nil ? nil : model.pull != 0 ? follow : (expanded ? islandSpreadSpring : islandCloseSpring)

        ZStack(alignment: .top) {
            IslandBackground(
                shape: shape,
                style: glass ? prefs.islandStyle : .black,
                dim: prefs.glassDim,
                isOpen: expanded,
                notchHeight: model.notchSize.height,
                accent: model.accent,
                dropTargeted: model.isDropTargeted,
                ambient: prefs.ambientLight && !model.reduceEffects ? model.accent : nil,
                ambientStrength: model.media.isPlaying ? 1 : 0.55
            )
            // The shadow sits behind, cut out under the island: a shadow drawn beneath see-through glass
            // shows through it and turns it muddy.
            // It's always in place and only its strength changes: anything inserted while the island opens
            // appears at the final size at once instead of growing along.
            .background {
                if prefs.showShadow {
                    shape.fill(.black)
                        .shadow(color: .black.opacity(glass ? 0.34 : 0.5), radius: 16, y: 8)
                        .mask(OutsideShape(base: shape).fill(style: FillStyle(eoFill: true)))
                        .allowsHitTesting(false)
                        .opacity(expanded ? 1 : 0)
                }
            }

            PointerSwell(trail: model.trail, isClosed: !expanded, edge: shape.straightEdge(size.width))
                .offset(y: size.height - 1)
                .allowsHitTesting(false)

            GlowBorder(shape: shape, style: prefs.glowStyle, accent: model.accent,
                       animate: model.isOpen && !model.reduceEffects, intensity: prefs.glowIntensity)
                .opacity(model.isOpen || model.compactSide > 0 ? 1 : 0)
                .allowsHitTesting(false)

            if prefs.idleBreathing && !model.isOpen && model.compact == .media && model.animateVisualizer {
                BreathingGlow(shape: shape, color: model.accent, intensity: prefs.glowIntensity)
                    .allowsHitTesting(false)
            }

            // The microphone is listening: the island's edge lights up with your voice.
            if (model.dictation.isRecording || model.assistant.isListening) && !model.reduceEffects {
                VoiceGlow(dictation: model.assistant.isListening ? model.assistant.ear : model.dictation, shape: shape)
                    .allowsHitTesting(false)
                    .transition(.opacity.animation(.easeInOut(duration: 0.35)))
            }

            // A soft flash of light around the island when an alert arrives. Always in place, so that it widens
            // together with the island: one put there on arrival would start at the final size, ahead of it.
            if prefs.glowStyle != .off && !model.reduceEffects {
                KeyframeAnimator(initialValue: 0.0, trigger: glows) { light in
                    shape
                        .stroke(model.accent, lineWidth: 2)
                        .blur(radius: 5)
                        .opacity(light)
                } keyframes: { _ in
                    CubicKeyframe(0.9, duration: 0.22)
                    LinearKeyframe(0.8, duration: 0.14)
                    CubicKeyframe(0, duration: 0.95)
                }
                .allowsHitTesting(false)
            }

            content(glass: glass, card: card)
                // Going sideways, the content runs a little ahead of the island around it.
                .offset(x: model.lean * 9)
                // Clip to the real outline, so nothing pokes out of the rounded corners mid-animation.
                .clipShape(shape)
        }
        .frame(width: size.width + 2 * flare)
        .animation(across, value: size.width)
        .frame(height: size.height)
        .opacity(model.isVisible ? 1 : 0)
        // (At once: Search is black where they meet, so there's nothing to see of it.)
        .animation(model.isYielding ? .easeOut(duration: 0.16) : nil) { $0.opacity(model.isCovered && (!model.isOpen || model.isYielding) ? 0 : 1) }
        .allowsHitTesting(!model.isYielding)
        .contentShape(shape)
        .keyframeAnimator(initialValue: 0.0, trigger: wobbles) { view, squash in
            view.scaleEffect(x: 1 + squash, y: 1 - squash, anchor: .top)
        } keyframes: { _ in
            CubicKeyframe(0.035, duration: 0.12)
            SpringKeyframe(0, duration: 0.7, spring: Spring(response: 0.4, dampingRatio: 0.6))
        }
        // Gives way slightly under a click, like something soft.
        .scaleEffect(x: model.isPressed ? 0.965 : 1, y: model.isPressed ? 0.94 : 1, anchor: .top)
        .animation(Motion.press, value: model.isPressed)
        .offset(x: model.lean * 8)
        .animation(model.lean == 0 ? Motion.move : follow, value: model.lean)
        .onTapGesture {
            // Letting go after dragging the island isn't a click.
            if model.wasDragged { return }
            if let card = model.card {
                model.activateCard(card)
            } else if case .peek(.notification) = model.compact {
                model.activateNotification()
            } else if !model.isOpen && model.compact == .screenRecording {
                // Like the iPhone's recording pill: click to stop.
                model.screenCapture.stopRecording()
            } else if !model.isOpen {
                model.open()
            }
        }
        .onChange(of: model.peek?.key) { _, key in
            guard key != nil, !model.reduceEffects, !model.isOpen, model.card == nil, key != "volume", key != "brightness" else { return }
            glows += 1
            // And a quick liquid wobble.
            if prefs.alertWobble, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { wobbles += 1 }
        }
        .onDrop(of: ShelfStore.acceptedTypes, isTargeted: $model.isDropTargeted) { providers in
            model.handleDrop(providers)
        }
        // Right-click the notch for quick options.
        .contextMenu {
            if !model.isOpen, model.activities.contains(model.primaryActivity) {
                Button("Hide \(model.primaryActivity.title) Until It Ends") { model.hide(model.primaryActivity) }
            }
            if model.activities.count > 1 {
                Menu("Show Activity") {
                    ForEach(model.activities, id: \.key) { activity in
                        Button {
                            model.chooseActivity(activity)
                        } label: {
                            if activity == model.primaryActivity {
                                Label(activity.title, systemImage: "checkmark")
                            } else {
                                Label(activity.title, systemImage: activity.symbol)
                            }
                        }
                    }
                }
                Divider()
            }
            Button("Search…") { model.search.show() }
            Button("Settings…") { model.openSettings() }
            Menu("Open in Window") {
                ForEach(prefs.enabledTabs) { tab in
                    Button(tab.title) { model.openModuleWindow(tab) }
                }
            }
            Divider()
            Toggle("Show in Screenshots & Recordings", isOn: Binding(
                get: { !prefs.hideFromCapture }, set: { prefs.hideFromCapture = !$0 }))
            Toggle("Keep Menu Bar Items Usable", isOn: $prefs.menuBarFriendly)
            Toggle("Incognito (pause clipboard & tracking)", isOn: $prefs.incognito)
            AwakeMenu(awake: model.keepAwake)
            Menu("Capture") {
                Button("Screenshot of an Area") { model.screenCapture.screenshot(.selection) }
                Button("Screenshot of a Window") { model.screenCapture.screenshot(.window) }
                Button(model.screenCapture.isRecording ? "Stop Recording" : "Record the Screen") {
                    model.screenCapture.toggleRecording()
                }
                Button("Pin a Part of the Screen") { model.screenCapture.pinArea() }
                if !PinBoard.shared.isEmpty { Button("Close Pinned Pictures") { PinBoard.shared.closeAll() } }
                Button("Copy Text or a QR Code") { model.screenCapture.copyTextFromScreen() }
                Button("Pick a Colour") { model.screenCapture.pickColor() }
            }
            Divider()
            Button("Hide the Island") { prefs.islandEnabled = false }
            // (The icon in the menu bar can be switched off, and there's none in the Dock.)
            Button("Quit NotchIsland") { NSApp.terminate(nil) }
        }
        // (Added after the island's hit area so the bubble is clickable. And from behind, so that it never lies over what the island shows.)
        .background(alignment: .topTrailing) { bubbles(beside: size) }
        .onChange(of: model.bubbles.isEmpty, initial: true) { hasBubbles = !$1 }
        .animation(Motion.page, value: model.bubbles.map(\.key))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Album art doesn't fade out in one place and in at another: it travels between the closed island
        // and the player.
        .overlayPreferenceValue(ArtworkSpot.self) { spots in
            GeometryReader { proxy in
                if let closed = spots["closed"], let open = spots["open"] {
                    FlyingArtwork(progress: model.isOpen ? 1 : 0, closed: proxy[closed], open: proxy[open],
                                  image: model.media.thumbnail, accent: model.accent)
                        .animation(model.isOpen ? islandSpring : islandCloseSpring, value: model.isOpen)
                        .opacity(model.artworkInFlight ? 1 : 0)
                        .transaction(value: model.artworkInFlight) { $0.animation = nil }
                }
            }
            .allowsHitTesting(false)
        }
        .fontDesign(prefs.roundedFont ? .rounded : .default)
        .environment(\.colorScheme, .dark)
        .environment(\.onGlass, glass)
        .environment(\.wheelTargets, model.wheelTargets)
        .animation(down, value: size)
        .animation(down, value: model.isOpen)
        .animation(down, value: model.compact.key)
        .animation(down, value: card?.key)
    }

    /// A second live activity sits in its own little bubble beside the island (click it to swap), and a third beside that one. They come
    /// out from behind the island and split off it like drops of liquid.
    private func bubbles(beside size: CGSize) -> some View {
        let bubbles = model.bubbles, gap: CGFloat = 6, diameter = model.bubbleSize
        // (Its lower corner is further down when the island is higher than a bubble.)
        let lower = model.bottomRadius - max(size.height - model.floatGap - diameter, 0)
        return ForEach(Array(bubbles.enumerated()), id: \.element.key) { index, activity in
            let place = CGSize(width: (diameter + gap) * CGFloat(index + 1), height: model.floatGap)
            let drop = Droplet(diameter: diameter, wall: index == 0 ? gap + model.topRadius : gap,
                               corners: index > 0 ? (diameter, diameter) : (model.isFloating ? model.bottomRadius : 0, lower))
            // The first waits for the island to finish closing, and the second for the first. One that joins them needn't wait.
            let wait = hasBubbles ? 0.05 : 0.3 + Double(index) * 0.26
            ActivityBubble(model: model, prefs: prefs, activity: activity,
                           extra: index == bubbles.count - 1 ? model.activities.count - 1 - bubbles.count : 0)
                .offset(place)
                .zIndex(Double(-index))
                .transition(.asymmetric(
                    insertion: .droplet(drop, place: place).animation(Motion.page.delay(wait)),
                    // Gone in a blink: it usually leaves because the island is opening over it.
                    removal: .opacity.combined(with: .scale(scale: 0.6, anchor: .leading)).animation(.easeOut(duration: 0.09))
                ))
        }
    }

    /// Everything inside the outline. Each part is laid out at its own final size, centred under the camera,
    /// so it keeps still while the island grows or shrinks around it.
    private func content(glass: Bool, card: Peek?) -> some View {
        let open = model.openSize
        let compact = !model.isOpen && card == nil
        return Color.clear.overlay(alignment: .top) {
            ZStack(alignment: .top) {
                // Always there, so closing has something to come back to and the album art a place to land.
                VStack(spacing: 0) {
                    CompactView(model: model, prefs: prefs)
                    if let lines = model.closedLyricLines {
                        ClosedLyricsView(media: model.media, lines: lines)
                            .frame(width: model.currentSize.width, height: 22)
                            .transition(.opacity.animation(.easeOut(duration: 0.2)))
                    } else if let title = model.closedTitle {
                        ClosedTitle(text: title)
                            .frame(width: model.currentSize.width, height: 22)
                            .transition(.opacity.animation(.easeOut(duration: 0.2)))
                    }
                }
                .animation(compact ? .easeOut(duration: 0.22).delay(0.12) : .easeOut(duration: 0.1)) { view in
                    // Waits for the open content to clear, so the two are never readable on top of each other.
                    view.opacity(compact ? 1 : 0).blur(radius: compact ? 0 : 5)
                }
                .allowsHitTesting(compact)
                .reachable(compact)

                if model.isPrimed || model.isOpen {
                    ExpandedView(model: model, prefs: prefs)
                        .frame(width: open.width, height: open.height, alignment: .top)
                        .modifier(GlassLegibility(active: glass && model.page != .mirror))
                        .modifier(ContentReveal(style: prefs.contentEntrance, shown: model.isOpen && !model.isYielding))
                        .padding(.top, model.isFloating ? 6 : 0)
                        .allowsHitTesting(model.isOpen)
                        .reachable(model.isOpen)
                        .transition(.identity)
                }

                if let card {
                    AlertCardView(model: model, prefs: prefs, peek: card)
                        .frame(width: model.cardSize.width, height: model.cardSize.height - model.notchSize.height - 6)
                        .padding(.top, model.notchSize.height)
                        .modifier(GlassLegibility(active: glass))
                        .id(card.key)
                        // Unfolds out of the notch, and clears before the island shrinks back.
                        .transition(.asymmetric(
                            insertion: .modifier(active: CardReveal(isOut: false), identity: CardReveal(isOut: true))
                                .animation(islandSpring.delay(0.02)),
                            removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)).animation(.easeOut(duration: 0.13))
                        ))
                }
            }
        }
    }
}

/// The open content comes into focus as the island opens, and slips back out of it as it closes.
/// The content is already built and laid out by then; only cheap drawing effects change.
struct ContentReveal: ViewModifier {
    let style: ContentEntrance
    let shown: Bool

    func body(content: Content) -> some View {
        let motion: Animation = shown ? islandSpring.delay(0.02) : .easeOut(duration: 0.17)
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content
            .animation(motion) { view in
                view
                    .blur(radius: shown || reduce ? 0 : style.blur)
                    // Drawn smaller, but not laid out smaller: the album art needs to know where it will land.
                    .modifier(DrawnScale(scale: shown || reduce ? 1 : style.scale, dy: shown || reduce ? 0 : style.lift).ignoredByLayout())
            }
            .animation(shown ? .easeOut(duration: 0.24).delay(0.03) : .easeOut(duration: 0.14)) { view in
                view.opacity(shown ? 1 : 0)
            }
    }
}

/// Scales from the top centre and shifts vertically.
struct DrawnScale: GeometryEffect {
    var scale: CGFloat
    var dy: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(scale, dy) }
        set { scale = newValue.first; dy = newValue.second }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: size.width / 2 * (1 - scale), ty: dy))
    }
}

// MARK: - Travelling album art

/// Where album art sits in the closed island and in the player.
struct ArtworkSpot: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Marks a place album art travels to and from; the picture itself hides while it's on its way.
    func artworkSpot(_ name: String, inFlight: Bool) -> some View {
        anchorPreference(key: ArtworkSpot.self, value: .bounds) { [name: $0] }
            .opacity(inFlight ? 0 : 1)
            .transaction(value: inFlight) { $0.animation = nil }
    }
}

private struct FlyingArtwork: View, Animatable {
    /// 0 beside the notch, 1 in the player.
    var progress: CGFloat
    let closed: CGRect
    let open: CGRect
    let image: NSImage?
    let accent: Color

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        func between(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * progress }
        return ArtworkView(image: image, cornerRadius: max(between(6, 20), 0), accent: accent)
            .frame(width: max(between(closed.width, open.width), 1), height: max(between(closed.height, open.height), 1))
            .position(x: between(closed.midX, open.midX), y: between(closed.midY, open.midY))
    }
}

/// Keeps what's beside the cover out of sight until the travelling cover has gone past it. It follows the cover's
/// own progress rather than a clock, so the two can't overlap however slowly the island opens.
struct ClearOfArtwork: ViewModifier, Animatable {
    var progress: CGFloat
    let active: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(active ? Double(min(max((progress - 0.93) / 0.06, 0), 1)) : 1)
    }
}

// MARK: - Droplet

extension AnyTransition {
    /// Splits off what's beside it.
    static func droplet(_ drop: Droplet, place: CGSize) -> AnyTransition {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .opacity }
        return .modifier(active: DropletSplit(isOut: false, drop: drop, place: place), identity: DropletSplit(isOut: true, drop: drop, place: place))
    }
}

/// A bubble leaving the island, or the bubble before it: joined to it by a neck that thins and snaps, like a drop of liquid
/// splitting in two. It's put around a bubble that's already in its `place`, and is only seen on the way there.
///
/// (Each part goes its way by itself. With one `progress` for the whole, worked out anew for every frame, whatever is inside is animated a
/// second time by the animation the transition brings: the bubble stayed small and pale until everything else had long arrived.)
struct DropletSplit: ViewModifier {
    let isOut: Bool
    let drop: Droplet
    /// The bubble's corner, seen from where it's laid out.
    let place: CGSize

    func body(content: Content) -> some View {
        let progress: CGFloat = isOut ? 1 : 0
        content
            // (Its icon comes into view as it leaves. The black is there from the start.)
            .opacity(isOut ? 1 : 0)
            .modifier(DropletWay(progress: progress, drop: drop, place: place))
            .background(alignment: .topLeading) {
                ZStack {
                    DropletShape(progress: progress, drop: drop, isNeck: true)
                    DropletShape(progress: progress, drop: drop, isNeck: false)
                }
                .foregroundStyle(.black)
                .frame(width: drop.diameter, height: drop.diameter)
                .offset(place)
                .allowsHitTesting(false)
            }
    }
}

/// What's in the bubble grows and moves along with the drop.
private struct DropletWay: GeometryEffect {
    var progress: CGFloat
    let drop: Droplet
    let place: CGSize
    var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let scale = drop.scale(progress), x = place.width + drop.diameter / 2, y = place.height + drop.diameter / 2
        return ProjectionTransform(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x * (1 - scale) + drop.middle(progress) - drop.middle(1), ty: y * (1 - scale)))
    }
}

/// The drop itself, or its neck. (Nothing before it sets out: what it leaves may still be on its way itself. And nothing once it's there.)
private struct DropletShape: Shape {
    var progress: CGFloat
    let drop: Droplet
    let isNeck: Bool
    var animatableData: CGFloat { get { progress } set { progress = newValue } }

    func path(in rect: CGRect) -> Path {
        guard progress > 0.001, progress < 1 else { return Path() }
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: rect.minX - drop.wall + p.x, y: rect.midY + p.y) }
        var path = Path()
        if !isNeck {
            let radius = drop.diameter / 2 * drop.scale(progress), middle = at(CGPoint(x: drop.middle(progress), y: 0))
            path.addEllipse(in: CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2))
        } else if let neck = drop.neck(progress) {
            path.move(to: at(neck.top))
            path.addQuadCurve(to: at(neck.topJoin), control: at(neck.topBend))
            path.addLine(to: at(neck.bottomJoin))
            path.addQuadCurve(to: at(neck.bottom), control: at(neck.bottomBend))
            path.closeSubpath()
        }
        return path
    }
}

// MARK: - Voice

/// Coloured light along the island's edge that swells with your voice while dictating.
/// Watches only the dictation service, so the rest of the island isn't redrawn with it.
private struct VoiceGlow: View {
    @ObservedObject var dictation: DictationService
    let shape: NotchShape
    @State private var turned = false

    var body: some View {
        let level = CGFloat(min(max(dictation.level, 0), 1))
        LinearGradient(colors: [.cyan, .blue, .purple, .pink, .orange], startPoint: .leading, endPoint: .trailing)
            .padding(-3)
            .mask { shape.stroke(.black, lineWidth: 2 + 2.5 * level) }
            .hueRotation(.degrees(turned ? 40 : -40))
            .blur(radius: 3 + 5 * level)
            .opacity(0.55 + 0.45 * level)
            .animation(.easeOut(duration: 0.12), value: level)
            .animation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true), value: turned)
            .onAppear { turned = true }
    }
}

/// The pointer disappears behind the camera. So you know where it is, the black swells there and goes along with it, as on
/// the Macs that have Apple's own island.
private struct PointerSwell: View {
    @ObservedObject var trail: PointerTrail
    let isClosed: Bool
    /// The straight part of the lower edge, between the round corners.
    let edge: CGFloat

    /// It stays on the straight edge: at a corner it's squeezed on that side, and doesn't stick out past it. Its top row lies on the
    /// black of the island, so that there's no seam. Without depth there's nothing at all: that row alone would be a line.
    private struct Bump: Shape {
        let x: CGFloat
        var depth: CGFloat
        var animatableData: CGFloat { get { depth } set { depth = newValue } }
        func path(in rect: CGRect) -> Path {
            guard depth > 0.05, let (x, left, right) = Swelling.place(x, on: rect.width) else { return Path() }
            let middle = rect.midX + x, top = rect.minY, edge = top + 1, low = edge + depth
            var p = Path()
            p.move(to: CGPoint(x: middle - left, y: top))
            p.addLine(to: CGPoint(x: middle - left, y: edge))
            p.addCurve(to: CGPoint(x: middle, y: low), control1: CGPoint(x: middle - left * 0.52, y: edge), control2: CGPoint(x: middle - left * 0.46, y: low))
            p.addCurve(to: CGPoint(x: middle + right, y: edge), control1: CGPoint(x: middle + right * 0.46, y: low), control2: CGPoint(x: middle + right * 0.52, y: edge))
            p.addLine(to: CGPoint(x: middle + right, y: top))
            p.closeSubpath()
            return p
        }
    }

    /// Where it is and how deep each move in their own time.
    private struct Place: View, Animatable {
        var x: CGFloat
        let isOn: Bool
        var animatableData: CGFloat { get { x } set { x = newValue } }
        var body: some View {
            Bump(x: x, depth: isOn ? 8 : 0).fill(.black).animation(Motion.move, value: isOn)
        }
    }

    var body: some View {
        Place(x: trail.x, isOn: trail.isInside && isClosed && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            .frame(width: max(edge, 0), height: 12)
            .opacity(isClosed ? 1 : 0)
            // Runs after the pointer a little, like something soft.
            .animation(trail.isNew ? nil : .interactiveSpring(response: 0.2, dampingFraction: 0.86), value: trail.x)
    }
}

/// Card content sharpens and settles downwards as it comes out of the notch. (Each effect by itself: see `DropletSplit`.)
struct CardReveal: ViewModifier {
    let isOut: Bool

    func body(content: Content) -> some View {
        let settled = isOut || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        content
            .blur(radius: settled ? 0 : 6)
            .modifier(DrawnScale(scale: settled ? 1 : 0.88, dy: settled ? 0 : -14).ignoredByLayout())
            // Readable well before the card has finished unfolding.
            .animation(.easeOut(duration: 0.2).delay(0.03)) { $0.opacity(isOut ? 1 : 0) }
    }
}

/// Everything around the island: used to keep its shadow from showing through the glass.
struct OutsideShape: Shape {
    var base: NotchShape

    var animatableData: NotchShape.AnimatableData {
        get { base.animatableData }
        set { base.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect.insetBy(dx: -70, dy: -70))
        p.addPath(base.path(in: rect))
        return p
    }
}

/// A tight, soft shadow behind text and icons, so white content stays readable on clear glass.
struct GlassLegibility: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content.shadow(color: .black.opacity(active ? 0.4 : 0), radius: active ? 2 : 0, y: active ? 0.5 : 0)
    }
}

/// Solid notch black, or Liquid Glass that flows out of the notch as the island opens.
struct IslandBackground: View {
    let shape: NotchShape
    let style: IslandStyle
    /// Darkening behind the content on glass (0 = perfectly clear).
    var dim: Double = 0.32
    let isOpen: Bool
    let notchHeight: CGFloat
    let accent: Color
    let dropTargeted: Bool
    /// Soft light from the artwork's colour, rising from the bottom edge of the open island.
    var ambient: Color? = nil
    var ambientStrength: Double = 1
    /// How long it stays black at first. Nil: it's glass at once, because it follows glass.
    var clearsAfter: Double? = 0

    var body: some View {
        let glassy = style.isGlass && isOpen
        ZStack {
            if style.isGlass {
                ZStack {
                    Color.clear.liquidGlass(in: shape, clear: style == .clear)
                    shape.fill(.black.opacity(dim))
                    // The camera housing melts into the glass, and menu bar items behind the header fade out.
                    // An overlay, so it can never make the closed island taller than the notch.
                    Color.clear.overlay(alignment: .top) {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.78), location: 0),
                            .init(color: .black.opacity(0.5), location: 0.5),
                            .init(color: .black.opacity(0.16), location: 0.82),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                        .frame(height: notchHeight * 1.7)
                    }
                    .clipShape(shape)
                }
                // The glass is always there under the black, so it grows and shrinks with the outline. If it
                // were added on opening it would jump straight to the full size ahead of everything else.
            }

            shape.fill(Color.black)
                // Only the fade uses this timing; the outline keeps following the island's spring.
                .animation(glassy && clearsAfter == nil ? nil : .easeOut(duration: glassy ? 0.28 : 0.18).delay(glassy ? clearsAfter ?? 0 : 0)) { $0.opacity(glassy ? 0 : 1) }

            // (Gradients are cut to the outline here, and never used to fill or draw it: that would be painted anew by the
            // processor, at full size, in every frame in which the island grows.)
            if !style.isGlass || ambient != nil {
                ZStack {
                    // A whisper of lift towards the bottom so the surface doesn't look flat.
                    if !style.isGlass { LinearGradient(colors: [.clear, .white.opacity(0.035)], startPoint: .top, endPoint: .bottom) }
                    if let ambient {
                        EllipticalGradient(colors: [ambient.opacity(0.2), ambient.opacity(0.05), .clear], center: .bottom, startRadiusFraction: 0, endRadiusFraction: 0.8)
                            .opacity(ambientStrength)
                            .animation(.easeInOut(duration: 0.8), value: ambientStrength)
                            .animation(.easeInOut(duration: 0.8), value: ambient)
                    }
                }
                .clipShape(shape)
                .opacity(isOpen ? 1 : 0)
            }

            // Rim light: a hairline that catches the light along the sides and bottom edge.
            shape
                .stroke(.white.opacity(style.isGlass ? 0.3 : 0.13), lineWidth: 1)
                .mask { LinearGradient(colors: [.clear, .black.opacity(0.4), .black], startPoint: .top, endPoint: .bottom).padding(.horizontal, -1).padding(.bottom, -1) }
                .opacity(isOpen ? 1 : 0)

            shape
                .stroke(accent, lineWidth: 2)
                .shadow(color: accent.opacity(0.6), radius: 8)
                .opacity(dropTargeted ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: dropTargeted)
        }
    }
}

// MARK: - Closed state

struct CompactView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    /// Drawn in the small bubble beside the island rather than in the island itself.
    var inBubble = false
    /// For the copies of the island on other displays, which have their own notch size.
    var notch: CGSize? = nil
    var side: CGFloat? = nil

    var body: some View {
        let side = self.side ?? model.compactSide
        let notch = self.notch ?? model.notchSize
        let content = model.compact
        let grow: CGFloat = model.isHovering && prefs.hoverGrow ? 7 : 0

        HStack(spacing: 0) {
            // (Without a side, while it steps aside for the menu bar, half of an icon would still be drawn behind the camera. On the
            // screen nobody sees that, but in a screenshot everybody does.)
            leading(content)
                .frame(width: side + grow)
                .opacity(side > 0 ? 1 : 0)
                .id(content.key + "-l")
                .transition(.blurReplace.combined(with: .scale(0.6)))
            Color.clear.frame(width: notch.width)
            trailing(content)
                .frame(width: side + grow)
                .opacity(side > 0 ? 1 : 0)
                .id(content.key + "-r")
                .transition(.blurReplace.combined(with: .scale(0.6)))
        }
        .frame(height: notch.height)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white)
    }

    private var bounce: Bool { prefs.alertBounce && !model.reduceEffects }

    @ViewBuilder func leading(_ content: CompactContent) -> some View {
        switch content {
        case .none:
            EmptyView()
        case .peek(let peek):
            peekLeading(peek)
        case .cameraRecording:
            Image(systemName: "record.circle")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .screenRecording:
            Image(systemName: "record.circle.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .recording:
            Image(systemName: "mic.fill")
                .foregroundStyle(.red)
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .micLive:
            Image(systemName: model.mic.isMuted ? "mic.slash.fill" : (model.isOnCamera ? "video.fill" : "mic.fill"))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(model.mic.isMuted ? Color.red : (model.isOnCamera ? Color.green : Color.orange))
        case .agent:
            Image(systemName: "sparkles")
                .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
                .symbolEffect(.pulse, isActive: !model.reduceEffects)
        case .eventSoon:
            Image(systemName: "calendar.badge.clock").foregroundStyle(.red)
        case .download:
            ZStack {
                Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: model.downloads.overallFraction ?? 0)
                    .stroke(model.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold))
            }
            .frame(width: 18, height: 18)
        case .convert: ConvertRingGauge()
        case .paste: Image(systemName: "square.stack.3d.up.fill")
        case .sports:
            if let game = model.live.game {
                Text("\(game.away.abbreviation) \(game.away.score)").monospacedDigit().lineLimit(1)
            }
        case .weather:
            if let now = model.weather.current {
                Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                    .symbolRenderingMode(.multicolor)
            }
        case .timer:
            Image(systemName: model.timer.isPaused ? "pause.circle.fill" : (model.timer.kind.isPomodoro ? "brain.head.profile" : "timer"))
                .foregroundStyle(model.timer.kind.isBreak ? Color.green : Color.orange)
        case .stopwatch:
            Image(systemName: "stopwatch").foregroundStyle(.orange)
        case .media:
            if prefs.compactArtwork {
                ArtworkView(image: model.media.thumbnail, cornerRadius: 6, accent: model.accent,
                            spinning: prefs.artworkSpin && model.animateVisualizer, slide: model.media.skipDirection)
                    .frame(width: 22, height: 22)
                    .artworkSpot(inBubble ? "bubble" : "closed", inFlight: model.artworkInFlight && !inBubble)
                    .scaleEffect(model.media.isPlaying ? 1 : 0.85)
            } else {
                Image(systemName: "music.note").foregroundStyle(model.accent)
            }
        case .otherMedia:
            OtherPlayerIcon(media: model.media)
        case .shelf:
            Image(systemName: "tray.full.fill").foregroundStyle(.white.opacity(0.8))
        }
    }

    @ViewBuilder private func peekLeading(_ peek: Peek) -> some View {
        switch peek {
        case .charging:
            Image(systemName: "bolt.fill").foregroundStyle(.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .lowBattery:
            Image(systemName: "battery.25").foregroundStyle(.red)
        case .timerDone:
            Image(systemName: "bell.fill").foregroundStyle(.orange)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .pomodoro:
            Image(systemName: "brain.head.profile").foregroundStyle(.orange)
        case .event:
            Image(systemName: "calendar").foregroundStyle(.red)
        case .shelfAdded:
            Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(model.accent)
        case .volume(let v, let muted):
            Image(systemName: Self.volumeSymbol(v, muted: muted))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22)
        case .brightness(let v):
            Image(systemName: v < 0.5 ? "sun.min.fill" : "sun.max.fill")
                .contentTransition(.symbolEffect(.replace))
        case .device(_, let symbol):
            Image(systemName: symbol).foregroundStyle(.white)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .track:
            ArtworkView(image: model.media.thumbnail, cornerRadius: 6, accent: model.accent)
                .frame(width: 22, height: 22)
        case .shortcut(_, let ok):
            Image(systemName: ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .foregroundStyle(ok ? Color.green : Color.red)
        case .copied:
            Image(systemName: "doc.on.clipboard.fill").foregroundStyle(model.accent)
        case .captured(let video):
            Image(systemName: video ? "video.fill" : "camera.fill").foregroundStyle(model.accent)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .notification:
            Image(systemName: "bell.badge.fill").foregroundStyle(model.accent)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .focus(let on, _):
            Image(systemName: on ? "moon.fill" : "moon").foregroundStyle(.indigo)
        case .downloaded:
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .score:
            Image(systemName: "sportscourt.fill").foregroundStyle(.green)
        case .agent(_, let needsInput):
            Image(systemName: needsInput ? "exclamationmark.bubble.fill" : "checkmark.circle.fill")
                .foregroundStyle(needsInput ? Color.orange : Color.green)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .review:
            Image(systemName: "arrow.triangle.pull").foregroundStyle(.purple)
        case .info(let symbol, _):
            Image(systemName: symbol).foregroundStyle(model.accent)
                .contentTransition(.symbolEffect(.replace))
        case .unlocked:
            UnlockGlyph()
        case .network(let on, let name):
            Image(systemName: on ? (name == "Ethernet" ? "cable.connector" : "wifi") : "wifi.slash")
                .foregroundStyle(on ? Color.green : Color.orange)
                .symbolEffect(.bounce, value: bounce ? model.peek : nil)
        case .quitting(let hint):
            QuitBadge(hint: hint)
        case .notice(let notice) where notice.app != nil:
            if let app = notice.app { AppBadge(app: app, progress: notice.progress, side: 22) }
        case .desktop(let index, _):
            Image(systemName: "\(min(index, 50)).square.fill").font(.system(size: 14)).contentTransition(.symbolEffect(.replace))
        default:
            // Shown as cards; this is only for when cards are switched off.
            let summary = peek.summary
            Image(systemName: summary.symbol).foregroundStyle(summary.color)
        }
    }

    @ViewBuilder private func trailing(_ content: CompactContent) -> some View {
        switch content {
        case .none:
            EmptyView()
        case .peek(let peek):
            peekTrailing(peek)
        case .cameraRecording:
            TimelineView(.seconds(since: model.camera.recordingStartedAt)) { context in
                Text(formatTime(context.date.timeIntervalSince(model.camera.recordingStartedAt ?? context.date)))
                    .foregroundStyle(.red)
                    .monospacedDigit()
            }
        case .screenRecording:
            TimelineView(.seconds(since: model.screenCapture.recordingStartedAt)) { context in
                Text(formatTime(context.date.timeIntervalSince(model.screenCapture.recordingStartedAt ?? context.date)))
                    .foregroundStyle(.red)
                    .monospacedDigit()
            }
        case .recording:
            DictationLevelDots(dictation: model.dictation)
        case .micLive:
            // How long you've been on this call.
            if model.mic.isMuted {
                Text("Muted").foregroundStyle(.red)
            } else {
                TimelineView(.seconds(since: model.mic.startedAt)) { context in
                    Text(formatTime(max(context.date.timeIntervalSince(model.mic.startedAt ?? context.date), 0)))
                        .foregroundStyle(model.isOnCamera ? Color.green : Color.orange)
                        .monospacedDigit()
                }
            }
        case .agent:
            Text(model.agents.working.first?.project ?? "Claude")
                .lineLimit(1)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 6)
        case .eventSoon:
            if let next = model.nextEvent {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text("in \(max(1, Int(next.start.timeIntervalSince(context.date) / 60) + 1))m")
                        .foregroundStyle(.red)
                        .monospacedDigit()
                }
                .help(next.title)
            }
        case .convert: ConvertPercent()
        case .paste: PasteCount(queue: model.pasteQueue)
        case .download:
            Text("\(Int(((model.downloads.overallFraction ?? 0) * 100).rounded()))%")
                .monospacedDigit()
                .foregroundStyle(model.accent)
        case .sports:
            if let game = model.live.game {
                Text("\(game.home.score) \(game.home.abbreviation)").monospacedDigit().lineLimit(1)
            }
        case .weather:
            if let now = model.weather.current {
                Text(model.weather.formatted(now.temperature)).monospacedDigit()
            }
        case .timer:
            Text(model.timer.formatted)
                .foregroundStyle(model.timer.kind.isBreak ? Color.green : Color.orange)
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
        case .stopwatch:
            TimelineView(.seconds(since: Date().addingTimeInterval(-model.stopwatch.elapsed(at: Date())))) { context in
                Text(formatStopwatch(model.stopwatch.elapsed(at: context.date), hundredths: false))
                    .foregroundStyle(.orange)
                    .monospacedDigit()
            }
        case .media:
            if model.isHovering && prefs.hoverControls && prefs.openMode != .hover {
                // Hovering the closed island turns the visualizer into a play/pause button.
                Button { model.media.playPause() } label: {
                    Image(systemName: model.media.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(model.accent)
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                .hint(model.media.isPlaying ? "Pause" : "Play")
                .transition(.scale(scale: 0.5).combined(with: .opacity))
            } else {
                AudioVisualizer(style: prefs.visualizer, playing: model.media.isPlaying,
                                animate: model.animateVisualizer, color: model.accent, tap: model.audioTap)
                    .transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        case .otherMedia:
            EmptyView()
        case .shelf:
            Text("\(model.shelf.items.count)").foregroundStyle(.white.opacity(0.8)).monospacedDigit()
        }
    }

    @ViewBuilder private func peekTrailing(_ peek: Peek) -> some View {
        switch peek {
        case .charging(let level):
            Text("\(level)%").foregroundStyle(.green).monospacedDigit()
        case .lowBattery(let level):
            Text("\(level)%").foregroundStyle(.red).monospacedDigit()
        case .timerDone:
            Text("Done").foregroundStyle(.orange)
        case .pomodoro(let text):
            Text(text).foregroundStyle(.orange).lineLimit(1)
        case .event(_, let minutes):
            Text("in \(minutes)m").foregroundStyle(.red)
        case .shelfAdded(let count):
            Text("+\(count)").foregroundStyle(model.accent)
        case .volume(let v, let muted):
            LevelBar(value: muted ? 0 : Double(v), color: model.accent).padding(.horizontal, 12)
        case .brightness(let v):
            LevelBar(value: Double(v), color: .yellow).padding(.horizontal, 12)
        case .device(let name, _):
            Text(name).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .track(let title, _):
            Text(title).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .shortcut(let name, _):
            Text(name).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .copied:
            Text("Copied").foregroundStyle(model.accent)
        case .captured:
            Text("Saved").foregroundStyle(model.accent)
        case .notification(let title, let body):
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 10, weight: .bold)).lineLimit(1)
                if !body.isEmpty {
                    Text(body).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
        case .focus(let on, let name):
            Text(on ? (name ?? "Focus") : "Focus Off").lineLimit(1).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.indigo).padding(.horizontal, 6)
        case .downloaded:
            Text("Done").foregroundStyle(.green)
        case .score(let text):
            Text(text).lineLimit(1).font(.system(size: 10, weight: .bold)).monospacedDigit().padding(.horizontal, 6)
        case .agent(let project, let needsInput):
            VStack(alignment: .leading, spacing: 0) {
                Text(needsInput ? "Needs you" : "Done").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(needsInput ? Color.orange : Color.green)
                Text(project).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        case .info(_, let text):
            Text(text).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
                .contentTransition(.numericText())
        case .unlocked:
            Text("Unlocked").foregroundStyle(.white.opacity(0.9))
        case .network(let on, let name):
            Text(on ? name : "Offline").lineLimit(1).foregroundStyle(on ? Color.white : Color.orange)
        case .quitting(let hint):
            Text(hint.phase == .quitting ? "Quitting" : "Hold to quit").lineLimit(1).font(.system(size: 11, weight: .semibold)).contentTransition(.opacity)
                .animation(Motion.quick, value: hint.phase)
        case .desktop(let index, let count):
            DesktopDots(index: index, count: count)
        case .accessoryLow(_, _, let level):
            Text("\(level)%").foregroundStyle(.red).monospacedDigit()
        case .drive(let name):
            Text(name).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .takeBreak: Text("Rest").foregroundStyle(.green)
        case .morning: Text("Hello")
        case .rain(let minutes): Text("\(minutes)m").foregroundStyle(.cyan).monospacedDigit()
        case .notice(let notice):
            Text(notice.title).lineLimit(1).font(.system(size: 11, weight: .semibold)).padding(.horizontal, 8)
        case .review(let title):
            VStack(alignment: .leading, spacing: 0) {
                Text("Review requested").font(.system(size: 10, weight: .bold)).foregroundStyle(.purple)
                Text(title).font(.system(size: 9)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
        }
    }

    static func volumeSymbol(_ v: Float, muted: Bool) -> String {
        if muted || v == 0 { return "speaker.slash.fill" }
        if v < 0.34 { return "speaker.wave.1.fill" }
        if v < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

/// One dot per desktop, the current one stretched, like the page dots on an iPhone.
private struct DesktopDots: View {
    let index: Int
    let count: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(1...max(min(count, 8), 1), id: \.self) { i in
                Capsule().fill(.white.opacity(i == index ? 1 : 0.32)).frame(width: i == index ? 13 : 5, height: 5)
            }
        }
        .animation(Motion.move, value: index)
    }
}

/// A padlock that springs open, like the iPhone's after Face ID.
private struct UnlockGlyph: View {
    @State private var open = false

    var body: some View {
        Image(systemName: open ? "lock.open.fill" : "lock.fill")
            .font(.system(size: 14, weight: .semibold))
            .contentTransition(.symbolEffect(.replace.downUp))
            .foregroundStyle(open ? Color.green : Color.white)
            .scaleEffect(open ? 1.08 : 0.92)
            .onAppear {
                withAnimation(Motion.pop.delay(0.22)) { open = true }
            }
    }
}

/// Live microphone level shown while dictating.
struct AudioLevelDots: View {
    let level: Float

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(Color.red)
                    .frame(width: 2.5, height: 4 + 10 * CGFloat(level) * CGFloat([0.5, 0.8, 1, 0.8, 0.5][i]))
            }
        }
        .frame(height: 14)
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

/// The app that plays beside the one on show. Click its bubble to swap the two.
private struct OtherPlayerIcon: View {
    @ObservedObject var media: MediaController

    var body: some View {
        ZStack {
            if let id = media.other?.appID {
                AppIcon(bundleID: id).frame(width: 21, height: 21).id(id).transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                Image(systemName: "play.rectangle.fill").foregroundStyle(.white)
            }
        }
        .animation(Motion.move, value: media.other?.appID)
    }
}

/// The second live activity, shown as a small circle beside the island like iPhone's split Dynamic Island.
struct ActivityBubble: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let activity: CompactContent
    /// Further activities waiting behind this one.
    var extra = 0
    @State private var hovering = false

    var body: some View {
        let size = model.bubbleSize
        ZStack {
            Circle().fill(Color.black)
            Circle().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.05), .white.opacity(0.16)], startPoint: .top, endPoint: .bottom),
                lineWidth: 0.75
            )
            CompactView(model: model, prefs: prefs, inBubble: true)
                .leading(activity)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .scaleEffect(0.85)
        }
        .frame(width: size, height: size)
        // With more activities than there's room for, a small count shows how many are waiting.
        // (Bottom corner: the top edge of the bubble touches the top of the screen.)
        .overlay(alignment: .bottomTrailing) {
            if extra > 0 {
                Text("+\(extra)")
                    .font(.system(size: 8, weight: .heavy))
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(model.accent))
                    .foregroundStyle(model.accent.ink)
                    .offset(x: 4, y: 2)
            }
        }
        // (Its top stays at the top of the screen.)
        .scaleEffect(hovering ? 1.12 : 1, anchor: model.isFloating ? .center : .top)
        .contentShape(Circle())
        .onHover { hovering = $0 }
        .onTapGesture { model.chooseActivity(activity) }
        .contextMenu { Button("Hide \(activity.title) Until It Ends") { model.hide(activity) } }
        .help("Bring \(activity.title) to the island")
        .animation(Motion.quick, value: hovering)
    }
}

/// A module shown in its own resizable, floating window.
struct ModuleWindowView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let tab: IslandTab

    var body: some View {
        ModuleContent(model: model, prefs: prefs, tab: tab)
            .padding(14)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(.white)
            .fontDesign(prefs.roundedFont ? .rounded : .default)
            .background {
                // Windows you type in use frosted glass: easier to read than fully clear.
                Group {
                    if prefs.islandStyle.isGlass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
                        ZStack {
                            VisualEffectBackground()
                            Color.black.opacity(0.22)
                        }
                    } else {
                        Color.black
                    }
                }
                .ignoresSafeArea()
            }
            .environment(\.colorScheme, .dark)
            .environment(\.onGlass, prefs.islandStyle.isGlass)
            .environment(\.inModuleWindow, true)
    }
}

/// Observes only the dictation service, so the mic level animates without redrawing the whole island.
private struct DictationLevelDots: View {
    @ObservedObject var dictation: DictationService
    var body: some View { AudioLevelDots(level: dictation.level) }
}

/// How far a conversion is, beside the notch. Only these two follow it closely.
private struct ConvertRingGauge: View {
    @ObservedObject private var converter = Converter.shared

    var body: some View {
        ZStack {
            RingGauge(value: converter.progress?.fraction ?? 1, color: .white, lineWidth: 2.5)
            Image(systemName: "arrow.2.squarepath").font(.system(size: 7.5, weight: .bold))
        }
        .frame(width: 18, height: 18)
    }
}

private struct PasteCount: View {
    @ObservedObject var queue: PasteQueue
    var body: some View { Text("\(min(queue.index + 1, queue.items.count))/\(queue.items.count)").monospacedDigit().contentTransition(.numericText()).animation(.easeOut(duration: 0.2), value: queue.index) }
}

/// The song's name under the closed notch.
private struct ClosedTitle: View {
    let text: String

    var body: some View {
        ZStack {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.92)).lineLimit(1).truncationMode(.tail).minimumScaleFactor(0.85)
                .id(text)
                .transition(.push(from: .bottom).combined(with: .opacity))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .padding(.horizontal, 14)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: text)
    }
}

private struct ConvertPercent: View {
    @ObservedObject private var converter = Converter.shared
    var body: some View { Text("\(Int((converter.progress?.fraction ?? 1) * 100))%").monospacedDigit().contentTransition(.numericText()).animation(.easeOut(duration: 0.2), value: converter.progress?.fraction) }
}

/// How long the Mac stays awake.
private struct AwakeMenu: View {
    let awake: KeepAwake
    var body: some View {
        Menu(awake.isOn ? "Keep Awake: On" : "Keep Mac Awake") {
            if awake.isOn {
                Button("Turn Off") { awake.stop() }
                Divider()
            }
            Button("Until I Turn It Off") { awake.start() }
            Button("For 30 Minutes") { awake.start(minutes: 30) }
            Button("For 1 Hour") { awake.start(minutes: 60) }
            Button("For 2 Hours") { awake.start(minutes: 120) }
            Button("For 5 Hours") { awake.start(minutes: 300) }
            Menu("While This App Is Open") {
                ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }, id: \.processIdentifier) { app in Button(app.localizedName ?? "") { awake.start(while: app) } }
            }
        }
    }
}
