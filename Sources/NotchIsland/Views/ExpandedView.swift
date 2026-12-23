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
            ZStack(alignment: .top) {
                content(for: model.tab)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id(model.tab)
                    .transition(prefs.tabTransition.transition(forward: model.tabForward))
            }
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
            .animation(.spring(response: 0.36, dampingFraction: 0.78), value: model.openToast?.key)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private func content(for tab: IslandTab) -> some View {
        ModuleContent(model: model, prefs: prefs, tab: tab)
    }

    /// Header row: tabs on the left of the physical notch; the tab's name, battery and settings on the right.
    /// Each side gets exactly the space beside the notch, so nothing is ever pushed out of view.
    private var header: some View {
        let side = max((model.openSize.width - model.notchSize.width) / 2, 60)
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                TabSwitcher(model: model, hover: hover, tabs: prefs.enabledTabs, style: prefs.tabIndicator,
                            shelfCount: model.shelf.items.count, accent: model.accent,
                            maxWidth: side - TabSwitcher.sidePadding)
                Spacer(minLength: 0)
            }
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(width: side)

            Color.clear.frame(width: model.notchSize.width)

            HStack(spacing: 8) {
                if side > 190 { HeaderTitle(model: model, hover: hover) }
                Spacer(minLength: 0)
                if model.keepAwake.isOn {
                    Button { model.keepAwake.stop() } label: {
                        Image(systemName: "cup.and.saucer.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(PressableStyle())
                    .help(model.keepAwake.until.map { "Keeping the Mac awake until \($0.formatted(date: .omitted, time: .shortened)) — click to stop" }
                          ?? "Keeping the Mac awake — click to stop")
                    .transition(.scale.combined(with: .opacity))
                }
                if model.focus.isOn == true {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.indigo)
                        .help(model.focus.modeName ?? "Focus is on")
                }
                if prefs.weatherEnabled && prefs.weatherInHeader, let now = model.weather.current {
                    HStack(spacing: 3) {
                        Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay))
                            .symbolRenderingMode(.multicolor)
                        Text(model.weather.formatted(now.temperature)).monospacedDigit()
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .help("\(WeatherService.describe(code: now.code))\(model.weather.place.isEmpty ? "" : " in " + model.weather.place)")
                }
                if prefs.batteryInHeader {
                    BatteryBadge(battery: model.battery, showPercent: prefs.batteryPercent)
                }
                Button { model.openSettings() } label: {
                    Image(systemName: "gearshape.fill")
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("NotchIsland Settings")
            }
            .padding(.leading, 10)
            .padding(.trailing, 16)
            .frame(width: side)
        }
        .frame(height: model.notchSize.height)
    }
}

/// The name of the tab you're on, or of the one under the pointer.
private struct HeaderTitle: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var hover: TabHover

    var body: some View {
        let tab = hover.tab ?? model.tab
        ZStack(alignment: .leading) {
            Text(tab.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(tab == model.tab ? 0.92 : 0.6))
                .lineLimit(1)
                .fixedSize()
                .id(tab)
                .transition(.blurReplace)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.9), value: tab)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Segmented tab slider modelled on the macOS 26/27 segmented control (e.g. Activity Monitor):
/// a glass "lens" that you can grab and drag. It follows the pointer or your fingers continuously,
/// stretches with speed, magnifies the icon beneath it, and springs into the nearest tab when released.
struct TabSwitcher: View {
    @ObservedObject var model: IslandModel
    let hover: TabHover
    let tabs: [IslandTab]
    let style: TabIndicator
    let shelfCount: Int
    let accent: Color
    @Environment(\.onGlass) private var onGlass
    /// Space available beside the notch; segments shrink to fit so every tab stays visible.
    var maxWidth: CGFloat = 240

    /// Thumb centre while the pointer is dragging it (nil when resting).
    @State private var dragCenter: CGFloat?
    @State private var dragSpeed: CGFloat = 0
    @State private var pressed = false
    @State private var hovered: IslandTab?

    /// Space the header keeps free around the bar on its side of the notch.
    static let sidePadding: CGFloat = 26
    /// Room the bar needs to show this many tabs at a comfortable size.
    static func idealWidth(tabs: Int) -> CGFloat { CGFloat(tabs) * 20 + 4 }

    /// On a screen too narrow for them all, the bar scrolls instead of shrinking icons too small to hit.
    private var needsScroll: Bool { CGFloat(tabs.count) * 17 + 4 > maxWidth }

    private var segment: CGFloat {
        if needsScroll { return 20 }
        let fit = (maxWidth - 4) / CGFloat(max(tabs.count, 1))
        return floor(min(28, max(17, fit)))
    }
    private var iconSize: CGFloat { min(12, segment * 0.46) }
    private let height: CGFloat = 22

    var body: some View {
        if needsScroll {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { bar }
                    .frame(width: maxWidth)
                    // Soft ends, so icons slide out of view instead of being cut off.
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                                 .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                    .onChange(of: model.tab) { _, tab in
                        withAnimation(islandSpring) { proxy.scrollTo(tab, anchor: .center) }
                    }
                    .onAppear { proxy.scrollTo(model.tab, anchor: .center) }
            }
        } else {
            bar
        }
    }

    @ViewBuilder private var bar: some View {
        let index = CGFloat(tabs.firstIndex(of: model.tab) ?? 0)
        let width = segment * CGFloat(tabs.count)
        let swipeShift = CGFloat(model.swipeProgress) * segment
        let center = dragCenter ?? ((index + 0.5) * segment + swipeShift)
        let moving = dragCenter != nil || model.swipeProgress != 0
        // Stretch along the direction of travel, like a drop of liquid.
        let stretch = moving ? min(0.12 + abs(dragSpeed) / 2400, 0.4) : 0

        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(.white.opacity(0.07))
                .overlay(Capsule().strokeBorder(.white.opacity(0.06), lineWidth: 0.5))

            thumb(moving: moving)
                .frame(width: segment * (1 + stretch) + 2, height: height * (moving ? 1.12 : 1))
                .position(x: center, y: height / 2)

            HStack(spacing: 0) {
                ForEach(Array(tabs.enumerated()), id: \.element) { i, tab in
                    let distance = abs((CGFloat(i) + 0.5) * segment - center) / segment
                    let lensScale = moving && style == .glass ? 1 + 0.3 * max(0, 1 - distance) : 1
                    let lit = distance < 0.5
                    let pointed = hovered == tab && !moving
                    Image(systemName: tab.symbol)
                        .font(.system(size: iconSize, weight: .semibold))
                        .foregroundStyle(lit ? (style == .underline || style == .dot ? accent : Color.white)
                                         : Color.white.opacity(pointed ? 0.95 : 0.55))
                        .scaleEffect(lensScale * (pointed && !lit ? 1.22 : 1))
                        .animation(.spring(response: 0.26, dampingFraction: 0.62), value: pointed)
                        .frame(width: segment, height: height)
                        .overlay(alignment: .topTrailing) {
                            if tab == .shelf && shelfCount > 0 {
                                Circle().fill(accent).frame(width: 4, height: 4).offset(x: -3, y: 3)
                            }
                        }
                        .help(tab.title)
                        .id(tab)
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
            }
        }
        .frame(width: width, height: height)
        .padding(2)
        .background(Capsule().fill(.black.opacity(0.001)))
        .contentShape(Capsule())
        .onContinuousHover { phase in
            var tab: IslandTab?
            if case .active(let point) = phase {
                let i = Int((point.x - 2) / segment)
                if point.x >= 2, tabs.indices.contains(i) { tab = tabs[i] }
            }
            if hovered != tab {
                hovered = tab
                hover.tab = tab
            }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    pressed = true
                    let x = min(max(value.location.x - 2, segment * 0.5), width - segment * 0.5)
                    if abs(value.translation.width) > 2 || dragCenter != nil {
                        dragCenter = x
                        dragSpeed = value.velocity.width
                        selectTab(at: x)
                    }
                }
                .onEnded { value in
                    pressed = false
                    selectTab(at: min(max(value.location.x - 2, 0), width - 1))
                    dragSpeed = 0
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.68)) { dragCenter = nil }
                }
        )
        .animation(moving ? .interactiveSpring(response: 0.16, dampingFraction: 0.86) : islandSpring, value: center)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: moving)
    }

    /// Shows or hides a tab, resizing the island smoothly to fit the ones that are left.
    private func setShown(_ tab: IslandTab, _ shown: Bool) {
        if !shown && model.tab == tab { model.select(.home) }
        withAnimation(islandSpring) { model.prefs.setEnabled(tab, shown) }
    }

    private func selectTab(at x: CGFloat) {
        let i = Int(x / segment)
        guard tabs.indices.contains(i), tabs[i] != model.tab else { return }
        model.select(tabs[i])
    }

    @ViewBuilder private func thumb(moving: Bool) -> some View {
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
                .overlay(
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.05), .white.opacity(0.2)],
                                       startPoint: .top, endPoint: .bottom),
                        lineWidth: 0.8
                    )
                )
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
        case .agenda: AgendaView(calendar: model.calendar, prefs: prefs)
        case .shelf: ShelfView(shelf: model.shelf, accent: model.accent, isTargeted: model.isDropTargeted,
                               fileDragActive: model.isFileDragActive, model: model)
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
                        .fill(LinearGradient(colors: [.white, .white.opacity(0.85)], startPoint: .leading, endPoint: .trailing))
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
            withAnimation(.spring(response: 0.34, dampingFraction: 0.42).delay(0.07)) { nudge = 0 }
        }
    }
}
