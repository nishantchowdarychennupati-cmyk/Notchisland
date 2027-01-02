import SwiftUI

/// Which tab icon the pointer is on. Kept apart from the model, so only the header reacts to it.
final class TabHover: ObservableObject {
    @Published var tab: IslandTab?
}

struct ExpandedView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @StateObject private var hover = TabHover()

    var body: some View {
        VStack(spacing: 6) {
            header
            let plain = CGSize(width: model.openSize.width - 36, height: model.contentHeight)
            let zoom = IslandSize.zoom(plain, needs: CGSize(width: 700, height: 136))
            ZStack(alignment: .top) {
                PageDeck(model: model, prefs: prefs, hover: hover, isCovered: model.assistant.isBusy || model.showsAllModules)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    // Steps back while the island is listening to you or answering.
                    .opacity(model.assistant.isBusy || model.showsAllModules ? 0 : 1)
                    .blur(radius: model.assistant.isBusy || model.showsAllModules ? 12 : 0)
                    .scaleEffect(model.assistant.isBusy || model.showsAllModules ? 0.96 : 1)
                    .allowsHitTesting(!model.assistant.isBusy && !model.showsAllModules)
                if model.showsAllModules, !model.assistant.isBusy {
                    ModuleStage(size: CGSize(width: plain.width / zoom, height: plain.height / zoom), zoom: zoom) { AllModules(model: model, prefs: prefs) }
                        .transition(.blurReplace.combined(with: .scale(1.03)))
                }
                if model.assistant.isBusy {
                    ModuleStage(size: CGSize(width: plain.width / zoom, height: plain.height / zoom), zoom: zoom) { AssistantView(model: model) }
                        .transition(.blurReplace.combined(with: .scale(1.03)))
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: model.assistant.isBusy)
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: model.showsAllModules)
            // Top-anchored: if a tab is ever taller than this, only its bottom can be clipped, never the top.
            .frame(height: model.contentHeight, alignment: .top)
            .padding(.horizontal, 18)
            .clipped()
            // Volume, chargers, finished downloads…: everything still tells you while the island is open.
            .overlay(alignment: .top) {
                if let toast = model.openToast {
                    IslandToast(model: model, peek: toast)
                        .padding(.top, 2)
                        .id(toast.key)
                        .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9, anchor: .top)))
                }
            }
            .animation(Motion.move, value: model.openToast?.key)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .environment(\.islandIsOpen, model.isOpen)
        .overlay(alignment: .bottom) { Grabber(model: model) }
        .overlay(alignment: .bottomLeading) { ResizeCorner(model: model, isRight: false, radius: CGFloat(prefs.cornerRadius)) }
        .overlay(alignment: .bottomTrailing) { ResizeCorner(model: model, isRight: true, radius: CGFloat(prefs.cornerRadius)) }
        .overlay { if let size = model.liveSize { SizeReadout(size: size).allowsHitTesting(false) } }
    }

    /// Header row: tabs on the left of the physical notch; the tab's name, battery and settings on the right.
    /// Each side gets exactly the space beside the notch, so nothing is ever pushed out of view.
    private var header: some View {
        let side = max((model.openSize.width - model.notchSize.width) / 2, 60)
        return HStack(spacing: 0) {
            HStack(spacing: 2) {
                TabSwitcher(model: model, cursor: model.cursor, swipe: model.tabSwipe, hover: hover, tabs: model.rowTabs, style: prefs.tabIndicator,
                            shelfCount: model.shelf.items.count, accent: model.accent,
                            maxWidth: side - TabSwitcher.sidePadding - 29)
                headerButton("ellipsis", "All modules", active: model.showsAllModules) { model.showsAllModules.toggle() }
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(width: side)

            Color.clear.frame(width: model.notchSize.width)

            information(side - 26)
                .padding(.leading, 10)
                .padding(.trailing, 16)
                .frame(width: side)
        }
        .frame(height: model.notchSize.height)
    }

    /// What's on the right of the notch: only as much as there's room for (see `HeaderPlan`), so nothing is ever squeezed.
    private func information(_ room: CGFloat) -> some View {
        let now = prefs.weatherEnabled && prefs.weatherInHeader ? model.weather.current : nil
        let names = model.rowTabs, big = HeaderPlan.sizes.first ?? 13, little = HeaderPlan.sizes.last ?? 10
        // (With room for the widest picture and for three figures, so that it stays the same from rain to sun and from 99 to 100 per cent.)
        let widths = HeaderPlan.Widths(
            full: names.map { Self.width($0.title, big) }.max() ?? 0, short: names.map { Self.width($0.shortTitle, big) }.max() ?? 0,
            small: names.map { Self.width($0.shortTitle, little) }.max() ?? 0,
            badges: [model.keepAwake.isOn ? Self.width(of: ["cup.and.saucer.fill"], 11) : 0, model.focus.isOn == true ? Self.width(of: ["moon.fill"], 11) : 0]
                .filter { $0 > 0 }.reduce(0) { $0 == 0 ? $1 : $0 + HeaderPlan.gap + $1 },
            weather: now.map { Self.width(of: WeatherService.symbols, 12, .medium) + 3 + Self.width(model.weather.formatted($0.temperature), 12, isFigure: true) } ?? 0,
            battery: prefs.batteryInHeader && model.battery.hasBattery ? Self.width(of: BatteryMonitor.symbols, 15) : 0,
            percent: prefs.batteryPercent ? 5 + Self.width("100%", 12, isFigure: true) : 0)
        let plan = HeaderPlan.fitting(room, widths, isPinned: model.isPinned, isListening: model.assistant.isListening)
        return HStack(spacing: HeaderPlan.gap) {
            HeaderInfo(model: model, cursor: model.cursor, hover: hover, plan: plan) {
                if model.keepAwake.isOn {
                    Button { model.keepAwake.stop() } label: {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(PressableStyle())
                    .hint(model.keepAwake.until.map { "Keeping the Mac awake until \($0.formatted(date: .omitted, time: .shortened)) — click to stop" }
                          ?? "Keeping the Mac awake — click to stop")
                    .transition(.scale.combined(with: .opacity))
                }
                if model.focus.isOn == true {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.indigo)
                        .help(model.focus.modeName ?? "Focus is on")
                }
                if plan.weather, let now {
                    HStack(spacing: 3) {
                        Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                            .symbolRenderingMode(.multicolor)
                        Text(model.weather.formatted(now.temperature)).monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize()
                    .help("\(WeatherService.describe(code: now.code))\(model.weather.place.isEmpty ? "" : " in " + model.weather.place)")
                }
                if prefs.batteryInHeader {
                    BatteryBadge(battery: model.battery, showPercent: plan.percent && prefs.batteryPercent).fixedSize()
                }
            }
            HStack(spacing: 0) {
                // (While it's listening to you, the same button stops it.)
                if model.assistant.isListening {
                    headerButton("waveform", "Stop listening", active: true) { model.assistant.toggle() }
                } else if plan.search {
                    headerButton("magnifyingglass", "Search apps, files, settings, sums…" + (prefs.searchKey == .none ? "" : " (\(prefs.searchKey.title))")) { model.search.show() }
                }
                if plan.pin {
                    headerButton(model.isPinned ? "pin.fill" : "pin", model.isPinned ? "Let it close again" : "Keep the island open",
                                 active: model.isPinned) { model.isPinned.toggle() }
                }
                headerButton("gearshape.fill", "NotchIsland Settings") { model.openSettings() }
            }
            .padding(.trailing, -6)
        }
    }

    /// How wide a name is in the header, or a figure. (Measured once.)
    private static var widths: [String: CGFloat] = [:]
    private static func width(_ text: String, _ size: CGFloat, isFigure: Bool = false) -> CGFloat {
        let key = "\(size) \(isFigure) \(text)"
        if let known = widths[key] { return known }
        let font = isFigure ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium) : .systemFont(ofSize: size, weight: .semibold)
        let width = (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        widths[key] = width
        return width
    }

    /// The widest of some pictures: they're wider than their letters are high, and not the same on every macOS.
    private static func width(of pictures: [String], _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
        let key = "\(size) \(pictures[0])"
        if let known = widths[key] { return known }
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
        let width = pictures.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.withSymbolConfiguration(look)?.size.width }.max()?.rounded(.up) ?? size * 1.5
        widths[key] = width
        return width
    }

    /// The whole height of the top row is the button, right up to the edge of the screen, so a quick flick of
    /// the mouse upwards always lands on it.
    private func headerButton(_ symbol: String, _ help: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(HeaderButtonStyle(active: active, accent: model.accent))
        .hint(help)
    }
}

/// Round highlight, full-height hit area.
struct HeaderButtonStyle: ButtonStyle {
    var active = false
    var accent: Color = .white

    func makeBody(configuration: Configuration) -> some View { HeaderButtonBody(configuration: configuration, active: active, accent: accent) }

    private struct HeaderButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let active: Bool
        let accent: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? accent : Color.white.opacity(hovering ? 1 : 0.75))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white.opacity(configuration.isPressed ? 0.24 : (hovering ? 0.14 : 0))))
                .scaleEffect(configuration.isPressed ? 0.86 : 1)
                .frame(width: 27)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .animation(Motion.press, value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .animation(.easeOut(duration: 0.2), value: active)
                .onHover { hovering = $0 }
        }
    }
}

/// A handle that appears when the pointer reaches the bottom edge: click it, or drag it up, to put the island away.
private struct Grabber: View {
    @ObservedObject var model: IslandModel
    @State private var hovering = false
    @State private var dragging = false

    var body: some View {
        let shown = hovering || dragging
        Capsule()
            .fill(.white.opacity(dragging ? 0.8 : 0.5))
            .frame(width: shown ? 44 : 26, height: 4.5)
            .opacity(shown ? 1 : 0)
            .frame(width: 190, height: 15)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let up = max(-value.translation.height, 0)
                        guard up > 2 || dragging else { return }
                        dragging = true
                        model.pull = -min(up / 90, 1)
                    }
                    .onEnded { value in
                        let up = -value.translation.height
                        let clicked = !dragging
                        dragging = false
                        if clicked || up > 34 { model.close() } else { model.pull = 0 }
                    }
            )
            .animation(Motion.quick, value: shown)
            .help("Close the island")
            .accessibilityHidden(true)
    }
}

/// The page's name, and what the day and the Mac are up to. On an island too narrow for both, the name takes the place of the
/// rest while you point at an icon or run along the row.
private struct HeaderInfo<Status: View>: View {
    let model: IslandModel
    @ObservedObject var cursor: TabCursor
    @ObservedObject var hover: TabHover
    let plan: HeaderPlan
    @ViewBuilder let status: Status

    var body: some View {
        let isNaming = plan.name == .none && (cursor.isPassing || hover.tab != nil)
        HStack(spacing: 0) {
            // (First in line for what the rest leaves.)
            if plan.name != .none { HeaderTitle(model: model, cursor: cursor, hover: hover, isShort: plan.name != .full).layoutPriority(1) }
            Spacer(minLength: plan.afterName)
            HStack(spacing: HeaderPlan.gap) { status }
                .opacity(isNaming ? 0 : 1)
                .blur(radius: isNaming ? 5 : 0)
                .allowsHitTesting(!isNaming)
        }
        .overlay(alignment: .leading) {
            if isNaming { HeaderTitle(model: model, cursor: cursor, hover: hover, isShort: true, isGuest: true).transition(.blurReplace) }
        }
        .animation(Motion.quick, value: isNaming)
    }
}

/// The name of the tab you're on, or of the one under the pointer.
private struct HeaderTitle: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var cursor: TabCursor
    @ObservedObject var hover: TabHover
    var isShort = false
    /// It's only there while you point at an icon.
    var isGuest = false

    var body: some View {
        // (Running along the row, the name goes with the marker, not with the pointer.)
        let here = cursor.near ?? cursor.tab
        let tab = cursor.isPassing || isGuest && cursor.near != nil ? here : hover.tab ?? here
        let title = model.assistant.isBusy && hover.tab == nil ? "Voice" : model.showsAllModules && hover.tab == nil ? (isShort ? "Modules" : "All Modules") : isShort ? tab.shortTitle : tab.title
        ZStack(alignment: .leading) {
            // As big as it fits. SwiftUI tries the sizes itself: one that had been worked out beside it was a point too wide
            // for some names, and they lost their end. (Is even the smallest too wide, it gives way a little more.)
            ViewThatFits(in: .horizontal) {
                ForEach(HeaderPlan.sizes, id: \.self) { Text(title).font(.system(size: $0, weight: .semibold)) }
                Text(title).font(.system(size: HeaderPlan.sizes.last ?? 10, weight: .semibold)).minimumScaleFactor(0.7)
            }
                .lineLimit(1)
                .foregroundStyle(.white.opacity(tab == here ? 0.92 : 0.6))
                .id(title)
                // One soft change is lovely; ten blurs on top of each other are a smudge that costs frames.
                .transition(cursor.isPassing ? .identity : AnyTransition(.blurReplace))
        }
        .animation(cursor.isPassing ? nil : .spring(response: 0.28, dampingFraction: 0.9), value: title)
        // You've gone somewhere: that's the name to show, until the pointer moves to another icon.
        .onChange(of: cursor.tab) { if hover.tab != nil, !isGuest { hover.tab = nil } }
        .onChange(of: cursor.near) { if hover.tab != nil, !isGuest { hover.tab = nil } }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Where the row of tabs is and which of them are in view: for the row itself, and for files that are carried to it.
final class RowPlace {
    /// From the top left corner of the window.
    var frame = CGRect.zero
    var plan = TabRow(count: 0, room: 0)
    var first: CGFloat = 0

    func tab(at x: CGFloat, of tabs: [IslandTab]) -> IslandTab? {
        // (Two points of the bar are its edge.)
        plan.index(at: x - 2, first: first).flatMap { tabs.indices.contains($0) ? tabs[$0] : nil }
    }
}

/// Segmented tab slider modelled on the macOS 26/27 segmented control (e.g. Activity Monitor):
/// a glass "lens" that you can grab and drag. It follows the pointer or your fingers continuously,
/// stretches with speed, magnifies the icon beneath it, and springs into the nearest tab when released.
///
/// If there isn't room for all of them it shows as many whole ones as fit, and glides on as the lens comes near its end.
struct TabSwitcher: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var cursor: TabCursor
    @ObservedObject var swipe: TabSwipe
    let hover: TabHover
    let tabs: [IslandTab]
    let style: TabIndicator
    let shelfCount: Int
    let accent: Color
    @Environment(\.onGlass) private var onGlass
    /// Space available beside the notch.
    var maxWidth: CGFloat = 240

    @State private var springWork: DispatchWorkItem?
    @State private var springTab: IslandTab?
    /// Where the thumb is while the pointer is dragging it, from the left end of the bar (nil when resting).
    @State private var dragCenter: CGFloat?
    @State private var dragSpeed: CGFloat = 0
    @State private var hovered: IslandTab?

    /// Space the header keeps free around the bar on its side of the notch.
    static let sidePadding: CGFloat = 20
    private let height: CGFloat = 22

    var body: some View {
        let row = TabRow(count: tabs.count, room: maxWidth - 4), segment = row.segment, last = CGFloat(max(tabs.count - 1, 0))
        // Where the lens is, in tabs.
        let at = CGFloat(tabs.firstIndex(of: model.tab) ?? 0) + CGFloat(swipe.progress)
        // (With the lens in your hand, the icons stay where they are.)
        let first = dragCenter == nil ? row.first(for: min(max(at, 0), last), from: model.row.first) : model.row.first
        let _ = remember(row, first)
        let width = segment * CGFloat(row.shown)
        let center = dragCenter ?? (at - first + 0.5) * segment
        let moving = dragCenter != nil || swipe.progress != 0
        // Stretch along the direction of travel, like a drop of liquid.
        let stretch = moving ? min(0.12 + abs(dragSpeed) / 2400, 0.4) : 0

        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(.white.opacity(0.07))
                .overlay(Capsule().strokeBorder(.white.opacity(0.06), lineWidth: 0.5))

            thumb(moving: moving, segment: segment)
                .frame(width: max(segment + 2, height) + segment * stretch, height: height * (moving ? 1.12 : 1))
                .position(x: center, y: height / 2)

            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element) { i, tab in
                    icon(tab, distance: abs((CGFloat(i) - first + 0.5) * segment - center) / segment, presence: row.presence(of: i, first: first), moving: moving, segment: segment)
                }
            }
            .offset(x: -first * segment)
            .frame(width: width, alignment: .leading)
        }
        .frame(width: width, height: height)
        .padding(2)
        // The icons can be hit anywhere up to the edge of the screen, so there's nothing to aim for vertically.
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.row.frame = $0 }
        // (For files dragged out of the island. Those from elsewhere are followed by the window, which sees them on every macOS.)
        .onDrop(of: [.fileURL], delegate: springs)
        .onContinuousHover { phase in
            var tab: IslandTab?
            if case .active(let point) = phase { tab = model.row.tab(at: point.x, of: tabs) }
            if hovered != tab {
                hovered = tab
                hover.tab = tab
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if abs(value.translation.width) > 2 || dragCenter != nil {
                        dragCenter = min(max(value.location.x - 2, segment * 0.5), width - segment * 0.5)
                        dragSpeed = value.velocity.width
                        selectTab(at: dragCenter! + 2)
                    }
                }
                .onEnded { value in
                    if model.assistant.isBusy { model.assistant.dismiss() }
                    selectTab(at: min(max(value.location.x, 2), width + 1))
                    dragSpeed = 0
                    withAnimation(Motion.move) { dragCenter = nil }
                }
        )
        .animation(moving ? .interactiveSpring(response: 0.16, dampingFraction: 0.86) : islandSpring, value: [center, first])
        .animation(Motion.quick, value: moving)
    }

    private func remember(_ row: TabRow, _ first: CGFloat) {
        model.row.plan = row
        model.row.first = first
    }

    private func icon(_ tab: IslandTab, distance: CGFloat, presence: CGFloat, moving: Bool, segment: CGFloat) -> some View {
        let lensScale = moving && style == .glass ? 1 + 0.3 * max(0, 1 - distance) : 1
        let lit = distance < 0.5
        let pointed = hovered == tab && !moving
        return TabIcon(symbol: tab.symbol, selected: model.page == tab, hops: !model.reduceEffects)
            .font(.system(size: min(13, max(segment * 0.47, min(9.5, segment * 0.56))), weight: .semibold))
            .foregroundStyle(lit ? (style == .underline || style == .dot ? accent : Color.white)
                             : Color.white.opacity(pointed ? 0.95 : 0.55))
            .scaleEffect(lensScale * (pointed && !lit ? 1.22 : 1))
            .animation(Motion.quick, value: pointed)
            .frame(width: segment, height: height)
            .overlay(alignment: .topTrailing) {
                if tab == .shelf && shelfCount > 0 {
                    Circle().fill(accent).frame(width: 4, height: 4).offset(x: -3, y: 3)
                }
            }
            // On its way out of the row it gets smaller and is gone before it reaches what's beside it.
            .scaleEffect(0.6 + 0.4 * presence)
            .opacity(presence * presence)
            .allowsHitTesting(presence > 0.5)
            .help(presence > 0.5 ? tab.title : "")
            // (The bar is one surface to slide on. For VoiceOver it's a row of buttons.)
            .accessibilityElement()
            .accessibilityLabel(tab.title)
            .accessibilityAddTraits(model.tab == tab ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { model.select(tab) }
            .contextMenu {
                Button("Open \(tab.title) in Window") { model.openModuleWindow(tab) }
                Divider()
                if tab != .home {
                    Button("Hide \(tab.title)") { setShown(tab, false) }
                }
                // Tick the tabs you want in the island (also in Settings → Modules).
                Menu("Choose Tabs") {
                    ForEach(model.prefs.orderedTabs.filter { $0 != .home }) { item in
                        Toggle(item.title, isOn: Binding(get: { model.prefs.isEnabled(item) },
                                                         set: { setShown(item, $0) }))
                    }
                }
            }
    }

    /// Shows or hides a tab, resizing the island smoothly to fit the ones that are left.
    private func setShown(_ tab: IslandTab, _ shown: Bool) {
        if !shown && model.tab == tab { model.select(.home) }
        withAnimation(islandSpring) { model.prefs.setEnabled(tab, shown) }
    }

    /// Rest on an icon with a file in hand and its page opens, like a folder in Finder. (Only pages that take files.)
    private var springs: SpringLoadedRow {
        SpringLoadedRow(work: $springWork, over: $springTab) { x in
            model.row.tab(at: x, of: tabs).flatMap { [.shelf, .convert, .apps].contains($0) ? $0 : nil }
        } open: { model.select($0) }
    }

    private func selectTab(at x: CGFloat) {
        guard let tab = model.row.tab(at: x, of: tabs), tab != model.tab else { return }
        model.select(tab)
    }

    @ViewBuilder private func thumb(moving: Bool, segment: CGFloat) -> some View {
        switch style {
        case .glass:
            // Glass can't refract other glass, so on a glass island the lens is a bright, solid highlight.
            Group {
                if onGlass {
                    Capsule().fill(.white.opacity(moving ? 0.34 : 0.26))
                } else {
                    Capsule()
                        .fill(.white.opacity(moving ? 0.22 : 0.16))
                        .liquidGlass(in: Capsule(), interactive: true)
                }
            }
                .overlay(Capsule().litRim([0.55, 0.05, 0.2], lineWidth: 0.8))
                .shadow(color: .black.opacity(0.35), radius: moving ? 6 : 3, y: moving ? 3 : 1)
        case .pill:
            Capsule().fill(.white.opacity(0.18))
        case .underline:
            VStack {
                Spacer()
                Capsule().fill(accent).frame(width: segment * 0.55, height: 2.5)
            }
        case .dot:
            VStack {
                Spacer()
                Circle().fill(accent).frame(width: 4, height: 4).offset(y: 2)
            }
        }
    }
}

private struct SpringLoadedRow: DropDelegate {
    @Binding var work: DispatchWorkItem?
    @Binding var over: IslandTab?
    let tab: (CGFloat) -> IslandTab?
    let open: (IslandTab) -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let now = tab(info.location.x)
        if now != over {
            work?.cancel()
            over = now
            if let now {
                let next = DispatchWorkItem { open(now) }
                work = next
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: next)
            }
        }
        // (It isn't a place to let go of anything.)
        return DropProposal(operation: .cancel)
    }

    func dropExited(info: DropInfo) {
        work?.cancel()
        over = nil
    }

    func performDrop(info: DropInfo) -> Bool { false }
}

/// A tab's icon. It gives a small hop when you land on it.
private struct TabIcon: View {
    let symbol: String
    let selected: Bool
    let hops: Bool
    @State private var landed = 0

    var body: some View {
        Image(systemName: symbol)
            .symbolEffect(.bounce, value: landed)
            .onChange(of: selected) { _, on in
                if on && hops && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { landed += 1 }
            }
    }
}

struct BatteryBadge: View {
    @ObservedObject var battery: BatteryMonitor
    var showPercent: Bool

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 5) {
                if showPercent {
                    Text("\(battery.level)%")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
                ZStack {
                    Image(systemName: battery.symbolName)
                        .font(.system(size: 15))
                        .foregroundStyle(battery.level <= 20 && !battery.isPluggedIn ? Color.red : Color.white)
                    if battery.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.green)
                            .offset(x: -1)
                    }
                }
            }
        }
    }
}

/// One module's content — used both inside the island and in a module's own window.
struct ModuleContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let tab: IslandTab

    var body: some View {
        switch tab {
        case .home: NowPlayingView(model: model, prefs: prefs)
        case .dashboard: DashboardView(model: model, prefs: prefs)
        case .timer: TimerTabView(model: model)
        case .world: WorldView(model: model, prefs: prefs)
        case .notes: NotesView(model: model, accent: model.accent)
        case .agenda: AgendaView(calendar: model.calendar, prefs: prefs, onAdd: { model.search.show(for: $0) })
        case .shelf: ShelfView(shelf: model.shelf, accent: model.accent, isTargeted: model.isDropTargeted,
                               fileDragActive: model.isFileDragActive, model: model)
        case .clipboard where Toolbox.shared.veil.isWatched: EmptyHint(symbol: "eye.slash.fill", text: "Hidden while your screen is shared")
        case .clipboard: ClipboardView(store: model.clipboard, prefs: prefs, accent: model.accent, model: model)
        case .system: SystemView(model: model)
        case .teleprompter: TeleprompterView(model: model, prefs: prefs, accent: model.accent)
        case .mirror: MirrorView(model: model, prefs: prefs, height: model.contentHeight, accent: model.accent)
        case .actions: ActionsView(model: model, prefs: prefs, accent: model.accent)
        case .screenTime: ScreenTimeView(model: model, tracker: model.screenTime)
        case .bluetooth: BluetoothView(bluetooth: model.bluetooth, accent: model.accent)
        case .translate: TranslateView(model: model, prefs: prefs)
        case .code: CodeView(model: model, prefs: prefs)
        case .capture: CaptureView(model: model, prefs: prefs)
        case .terminal: TerminalView(terminal: model.terminal, prefs: prefs, model: model)
        case .controls: ControlsView(model: model)
        case .convert: ConvertView(model: model, prefs: prefs)
        case .apps: AppsView(model: model, prefs: prefs)
        case .tools: ToolsView(model: model)
        case .workspaces: WorkspacesView(model: model)
        case .passwords: PasswordsView(model: model)
        case .news: NewsView(model: model)
        case .house: HomeDeskView(model: model)
        case .habits: HabitsView(model: model)
        case .mail: MailView(model: model)
        }
    }
}

/// Floating level pill for volume and brightness while the island is open.
struct OpenHUD: View {
    let peek: Peek
    let accent: Color
    /// Changes when a key is pressed with the level already at its limit: the pill nudges against the end.
    var bump = 0
    @State private var nudge: CGFloat = 0

    var body: some View {
        let (symbol, level): (String, Float) = {
            switch peek {
            case .volume(let v, let muted): return (CompactView.volumeSymbol(v, muted: muted), muted ? 0 : v)
            case .brightness(let v): return (v < 0.5 ? "sun.min.fill" : "sun.max.fill", v)
            default: return ("circle", 0)
            }
        }()
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 18)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule()
                        .fill(.white)
                        .frame(width: max(6, geo.size.width * CGFloat(min(max(level, 0), 1))))
                        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: level)
                }
            }
            .frame(width: 150, height: 6)
            Text("\(Int((min(max(level, 0), 1) * 100).rounded()))")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 26, alignment: .trailing)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(ToastSurface())
        .foregroundStyle(.white)
        .offset(x: nudge)
        .onChange(of: bump) { _, _ in
            withAnimation(.easeOut(duration: 0.07)) { nudge = level > 0.5 ? 6 : -6 }
            withAnimation(Motion.pop.delay(0.07)) { nudge = 0 }
        }
    }
}

/// Every module with its name. What isn't in the row above is one click away here.
private struct AllModules: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @Environment(\.stageHeight) private var stageHeight

    var body: some View {
        // Those in the row first, in their order.
        let all = prefs.enabledTabs + prefs.orderedTabs.filter { !prefs.isEnabled($0) }
        // (Three rows that fill the height, whatever it is.)
        let columns = max(7, (all.count + 2) / 3), high = min((stageHeight - 8) / 3, 66)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
            ForEach(Array(all.enumerated()), id: \.element) { index, tab in
                ModuleTile(tab: tab, isInRow: prefs.isEnabled(tab), height: high) {
                    model.showsAllModules = false
                    model.select(tab)
                }
                .contextMenu {
                    if tab != .home { Button(prefs.isEnabled(tab) ? "Take Out of the Row" : "Keep in the Row") { withAnimation(islandSpring) { prefs.setEnabled(tab, !prefs.isEnabled(tab)) } } }
                    Button("Open in Window") { model.openModuleWindow(tab) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct ModuleTile: View {
        let tab: IslandTab
        let isInRow: Bool
        let height: CGFloat
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: height > 54 ? 5 : 2) {
                    Image(systemName: tab.symbol).font(.system(size: height > 54 ? 17 : 14.5, weight: .semibold)).frame(height: height > 54 ? 21 : 17)
                    Text(tab.shortTitle).font(.system(size: 10.5, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8).frame(height: 13).padding(.horizontal, 2)
                }
                .foregroundStyle(.white.opacity(hovering ? 1 : isInRow ? 0.92 : 0.66))
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(hovering ? 0.16 : isInRow ? 0.08 : 0)))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(TileStyle())
            .onHover { inside in withAnimation(.easeOut(duration: 0.14)) { hovering = inside } }
            .help(isInRow ? tab.title : tab.title + ". Right-click to keep it in the row")
        }
    }
}
