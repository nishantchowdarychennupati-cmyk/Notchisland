import SwiftUI

/// The module you're on, and for a moment the one you came from.
///
/// A page isn't made when you click but when you point at its icon, so changing over is only movement: both pages are
/// there already, and each goes to its place as a whole. Change your mind halfway and they simply turn round.
struct PageDeck: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var hover: TabHover
    /// Besides the one on show: the last one while it leaves, and the one you're pointing at.
    @State private var kept: [IslandTab] = []
    @State private var tidying: Task<Void, Never>?
    @State private var preparing: Task<Void, Never>?
    @Environment(\.wheelTargets) private var wheelTargets

    var body: some View {
        let order = model.rowTabs, now = order.firstIndex(of: model.tab) ?? order.count
        ZStack(alignment: .top) {
            // (Always in the same order: pages that change places in the list are work, and they'd do it just as they start to move.)
            ForEach(IslandTab.allCases.filter { $0 == model.tab || kept.contains($0) }, id: \.self) { tab in
                let isOn = tab == model.tab, stage = model.stage(for: tab)
                // Pages lie beside each other in the order of their icons.
                let side: CGFloat = isOn ? 0 : (order.firstIndex(of: tab) ?? order.count) > now ? 1 : -1
                ModuleStage(size: stage.size, zoom: stage.zoom) { ModuleContent(model: model, prefs: prefs, tab: tab) }
                    .transformPreference(ArtworkSpot.self) { if !isOn { $0 = [:] } }
                    .environment(\.wheelTargets, isOn ? wheelTargets : nil)
                    .modifier(PageMotion(style: prefs.tabTransition, side: side))
                    .allowsHitTesting(isOn)
                    .accessibilityHidden(!isOn)
                    .zIndex(isOn ? 1 : 0)
                    // Not prepared (a key or a link got you here): it comes in from its side all the same.
                    .transition(.asymmetric(insertion: isOn ? .modifier(active: PageMotion(style: prefs.tabTransition, side: model.tabForward ? 1 : -1), identity: PageMotion(style: prefs.tabTransition, side: 0)) : .identity,
                                            removal: .identity))
            }
        }
        .onAppear { kept = [model.tab] }
        .onChange(of: model.tab) { old, new in
            if Set(kept) != [new, old] { kept = [new, old] }
            tidying?.cancel()
            tidying = Task {
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { still { kept = [model.tab] } }
            }
        }
        .onChange(of: hover.tab) { _, tab in
            // (Only where the pointer rests: running along the row shouldn't make ten pages.)
            prepare(tab, after: 0.04)
        }
        // Two fingers have started towards the next one.
        .onReceive(model.tabSwipe.$progress.map { $0 == 0 ? 0 : $0 > 0 ? 1 : -1 }.removeDuplicates()) { way in
            let order = model.rowTabs
            guard way != 0, let now = order.firstIndex(of: model.tab), order.indices.contains(now + way) else { return }
            prepare(order[now + way], after: 0)
        }
        .onChange(of: model.isOpen) { _, open in if !open { preparing?.cancel(); kept = [model.tab] } }
    }

    private func prepare(_ tab: IslandTab?, after wait: Double) {
        preparing?.cancel()
        guard let tab, tab != model.tab, model.isOpen, !model.showsRing, !kept.contains(tab) else { return }
        preparing = Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, tab != model.tab else { return }
            still { kept = [model.tab, tab] + kept.filter { $0 != model.tab && $0 != tab }.prefix(1) }
        }
    }

    private func still(_ change: () -> Void) {
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet, change)
    }
}

/// Where a page is: on show (0), or waiting to the left or right of it (-1, 1).
struct PageMotion: ViewModifier {
    let style: TabTransition
    let side: CGFloat

    private var away: Bool { side != 0 }
    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func body(content: Content) -> some View {
        moved(content)
            // The two meet halfway, so the island is never empty in between.
            .animation(away ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.24)) { $0.opacity(away ? 0 : 1) }
    }

    /// Each style only has what it needs: a blur or a turn of nothing at all is still drawn, on every frame.
    @ViewBuilder private func moved(_ content: Content) -> some View {
        let glide = Animation.spring(response: 0.42, dampingFraction: 0.9)
        switch calm ? .fade : style {
        case .depth: content.animation(glide) { $0.offset(x: side * 46) }
        case .slide: content.animation(glide) { $0.offset(x: side * 420) }
        case .zoom: content.animation(glide) { $0.scaleEffect(away ? 0.86 : 1) }
        case .flip: content.animation(glide) { $0.rotation3DEffect(.degrees(Double(side) * 55), axis: (x: 0, y: 1, z: 0), perspective: 0.6) }
        case .blur: content.animation(.easeOut(duration: 0.2)) { $0.blur(radius: away ? 9 : 0) }
        case .fade: content
        }
    }
}
