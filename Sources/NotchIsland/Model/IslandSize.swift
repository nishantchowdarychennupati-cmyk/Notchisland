import SwiftUI

/// How big the open island is, and how its modules fill it.
///
/// Every module is drawn for one size and then grown or shrunk as a whole to the size it has. So nothing is ever cut
/// off, and a bigger island isn't an empty one. What's left over in width or height goes to the module's own layout.
enum IslandSize {
    static let widths: ClosedRange<Double> = 460...1300
    static let heights: ClosedRange<Double> = 100...400

    /// Ready-made ones, from a small island to one you can read from the sofa.
    static let presets: [(name: String, width: Double, height: Double)] = [
        ("Small", 600, 112), ("Standard", 820, 140), ("Large", 960, 180), ("Huge", 1160, 230)
    ]

    /// The smallest space a module needs at its normal size.
    static func needs(_ tab: IslandTab) -> CGSize {
        switch tab {
        case .home: return CGSize(width: 700, height: 136)
        case .controls: return CGSize(width: 784, height: 136)
        case .teleprompter: return CGSize(width: 520, height: 136)
        default: return CGSize(width: 700, height: 136)
        }
    }

    /// How much a module grows or shrinks to fill its space.
    static func zoom(_ space: CGSize, needs: CGSize, taste: Double = 1) -> CGFloat {
        let fits = min(space.width / needs.width, space.height / needs.height)
        return min(max(fits * CGFloat(min(taste, 1)), 0.3), 2.6)
    }
}

extension IslandModel {
    /// What you've chosen for a module: its own size, or the one for all of them.
    private func chosen(_ tab: IslandTab) -> CGSize {
        if prefs.ownSizes, let own = prefs.moduleSizes[tab.rawValue], own.count == 2 { return CGSize(width: own[0], height: own[1]) }
        // (A picture and a script need more height than a row of switches, so these two have their own.)
        let height = tab == .mirror ? prefs.mirrorSize : tab == .teleprompter ? prefs.tpHeight : prefs.contentHeight
        return CGSize(width: prefs.expandedWidth, height: height)
    }

    /// Size of the island when open, whatever its current state. The open content is always laid out at
    /// this size, so it keeps still while the island grows or shrinks around it.
    var openSize: CGSize { size(of: page) }

    private func size(of tab: IslandTab) -> CGSize {
        let isRing = showsRing && tab == page
        var width = liveSize?.width ?? chosen(tab).width
        // (The ring has one size, and the places beside it need room.)
        if isRing { width = max(width, RingSpace.outer * 2 + 220) }
        if tab == .mirror, !showsAllModules { width = max(width, mirrorWidth) }
        width = min(max(width, notchSize.width + 260), maxOpenWidth)
        return CGSize(width: width, height: notchSize.height + 25 + height(of: tab) + (isFloating ? 6 : 0))
    }

    /// Height of the module's space.
    var contentHeight: CGFloat { height(of: page) }

    private func height(of tab: IslandTab) -> CGFloat {
        if showsRing, tab == page { return RingSpace.height }
        let height = max(liveSize?.height ?? chosen(tab).height, IslandSize.heights.lowerBound)
        if tab == .home, isShowingAllLyrics { return max(height, 190) }
        return tab == .mirror ? max(height, 130) : height
    }

    /// The camera's picture is as high as the island. Its buttons beside it are never squeezed out.
    private var mirrorWidth: CGFloat {
        let ring = prefs.mirrorRingLight ? 10 * CGFloat(prefs.mirrorRingIntensity) + 4 : 0, high = height(of: .mirror) - 6
        return (high - 2 * ring) * prefs.mirrorShape.aspect + 2 * ring + MirrorView.gap + 36 + MirrorView.controls.width * min(max(high / MirrorView.controls.height, 0.8), 1.45)
    }

    /// The space a module is laid out in, and how much that is then grown.
    func stage(for tab: IslandTab) -> (size: CGSize, zoom: CGFloat) {
        let space = CGSize(width: size(of: tab).width - 36, height: height(of: tab))
        // (The ring keeps its size: you aim at it. The camera sees to itself.)
        guard !(showsRing && tab == page), tab != .mirror else { return (space, 1) }
        let zoom = IslandSize.zoom(space, needs: IslandSize.needs(tab), taste: prefs.contentZoom)
        return (CGSize(width: space.width / zoom, height: space.height / zoom), zoom)
    }

    /// How much modules are grown at the size you've chosen, whichever is open.
    var usualZoom: CGFloat {
        let space = CGSize(width: min(prefs.expandedWidth, maxOpenWidth) - 36, height: prefs.contentHeight)
        return max(IslandSize.zoom(space, needs: IslandSize.needs(.agenda), taste: prefs.contentZoom), prefs.enabledTabs.contains(.mirror) || tab == .mirror ? prefs.mirrorSize / MirrorView.controls.height : 0)
    }

    /// How big the camera's picture is.
    func cameraSize(_ height: Double) {
        withAnimation(islandSpring) {
            if prefs.ownSizes, let own = prefs.moduleSizes[IslandTab.mirror.rawValue] { prefs.moduleSizes[IslandTab.mirror.rawValue] = [own[0], height] } else { prefs.mirrorSize = height }
        }
    }

    /// Portrait, Studio Light and the rest are in a window of macOS. The island and its camera stay on while you're over there.
    func openEffects() {
        effectsHold = .waiting
        camera.showVideoEffects()
    }

    // MARK: Pulling a corner

    func resize(to size: CGSize) {
        let new = CGSize(width: min(max(size.width, notchSize.width + 260), maxOpenWidth).rounded(),
                         height: min(max(size.height, tab == .mirror ? 130 : IslandSize.heights.lowerBound), IslandSize.heights.upperBound).rounded())
        if liveSize != new { liveSize = new }
    }

    func resized() {
        guard let size = liveSize else { return }
        keep(size)
        liveSize = nil
    }

    func keep(_ size: CGSize) {
        if prefs.ownSizes { prefs.moduleSizes[tab.rawValue] = [size.width, size.height]; return }
        prefs.expandedWidth = size.width
        switch tab {
        case .mirror: prefs.mirrorSize = size.height
        case .teleprompter: prefs.tpHeight = size.height
        default: prefs.contentHeight = size.height
        }
    }

    /// Back to how it came.
    func usualSize() {
        if prefs.ownSizes { prefs.moduleSizes[tab.rawValue] = nil } else { keep(CGSize(width: 820, height: tab == .mirror ? 180 : tab == .teleprompter ? 150 : 140)) }
    }
}

/// A module, laid out for its space and grown to fill it.
struct ModuleStage<Content: View>: View {
    let size: CGSize
    let zoom: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(width: size.width, height: size.height, alignment: .top)
            .environment(\.stageWidth, size.width)
            .environment(\.stageHeight, size.height)
            .scaleEffect(zoom, anchor: .topLeading)
            .frame(width: size.width * zoom, height: size.height * zoom, alignment: .topLeading)
    }
}

private struct StageWidthKey: EnvironmentKey { static let defaultValue: CGFloat = 800 }
private struct StageHeightKey: EnvironmentKey { static let defaultValue: CGFloat = 136 }

extension EnvironmentValues {
    /// How wide the module has it, before it's grown.
    var stageWidth: CGFloat {
        get { self[StageWidthKey.self] }
        set { self[StageWidthKey.self] = newValue }
    }
    /// And how high.
    var stageHeight: CGFloat {
        get { self[StageHeightKey.self] }
        set { self[StageHeightKey.self] = newValue }
    }
}

/// The two lower corners of the island: pull one, and the island becomes the size you want. Double-click for the usual size.
struct ResizeCorner: View {
    @ObservedObject var model: IslandModel
    let isRight: Bool
    let radius: CGFloat
    @State private var hovering = false
    @State private var start: CGSize?

    var body: some View {
        let shown = hovering || start != nil
        Path { path in
            path.addArc(center: CGPoint(x: isRight ? 0 : 40, y: 0), radius: max(min(radius, 36) - 6, 8), startAngle: .degrees(isRight ? 15 : 165), endAngle: .degrees(isRight ? 75 : 105), clockwise: !isRight)
        }
        .offsetBy(dx: (isRight ? 1 : -1) * (40 - min(radius, 36)), dy: 40 - min(radius, 36))
        .stroke(.white.opacity(start != nil ? 0.95 : 0.6), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
        .frame(width: 40, height: 40)
        .opacity(shown ? 1 : 0)
        .overlay(alignment: isRight ? .bottomTrailing : .bottomLeading) {
            // (Big enough to reach inside the rounded corner: outside of it the island isn't there.)
            Color.clear.frame(width: 18 + min(radius, 60) * 0.5, height: 18 + min(radius, 60) * 0.5).contentShape(Rectangle())
                .onHover { hovering = $0 }
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { value in
                            let from = start ?? CGSize(width: model.openSize.width, height: model.contentHeight)
                            if start == nil { start = from }
                            // (It grows to both sides, so the corner stays under the pointer.)
                            model.resize(to: CGSize(width: from.width + 2 * value.translation.width * (isRight ? 1 : -1), height: from.height + value.translation.height))
                        }
                        .onEnded { _ in start = nil; model.resized() }
                )
                .simultaneousGesture(TapGesture(count: 2).onEnded { withAnimation(islandSpring) { model.usualSize() } })
                .help("Drag to change the size. Double-click for the usual one")
        }
        .animation(.easeOut(duration: 0.15), value: shown)
        .accessibilityHidden(true)
    }
}

/// The size in numbers, while you're changing it.
struct SizeReadout: View {
    let size: CGSize

    var body: some View {
        Text("\(Int(size.width)) × \(Int(size.height))").font(.system(size: 13, weight: .semibold)).monospacedDigit()
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.7)).overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.75)))
    }
}
