import SwiftUI

/// The top of every page: what it is and what it's for.
struct PaneHeader: View {
    let pane: SettingsPane
    let title: String

    var body: some View {
        HStack(spacing: 14) {
            SettingsIcon(symbol: pane.symbol, color: pane.color, size: 46)
                .shadow(color: pane.color.opacity(0.35), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 22, weight: .bold))
                Text(pane.summary).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A breath of the page's colour behind its top.
struct PaneBackdrop: View {
    let color: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Color(nsColor: .windowBackgroundColor)
            LinearGradient(colors: [color.opacity(scheme == .dark ? 0.2 : 0.13), color.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 260)
        }
        .ignoresSafeArea()
    }
}

extension SettingsPane {
    var summary: String {
        switch self {
        case .home: return "Your island at a glance"
        case .lock: return "The player, the record scenes, and what’s behind them"
        case .permissions: return "What NotchIsland may use on this Mac"
        case .paper: return "Grain instead of glare, for long hours of reading"
        case .desk: return "A full-screen display for when you step away"
        case .studio: return "Fifty cards on three boards"
        case .breaks: return "Rest for your eyes, back and neck"
        case .jobs: return "Builds, renders and coding agents, seen from across the room"
        case .general: return "How the island opens, where it shows, and your settings file"
        case .appearance: return "Material, colour and size"
        case .animation: return "How the island moves"
        case .gestures: return "The wheel, buttons, swipes and shortcuts"
        case .tabs: return "Which tabs are in the island, and their order"
        case .activities: return "What the closed island tells you about"
        case .dashboard: return "Widgets on the Dashboard tab"
        case .world: return "Weather, world clocks and live scores"
        case .widgets: return "Timers, focus sessions and your calendar"
        case .media: return "Players, the Now Playing tab and lyrics"
        case .teleprompter: return "Scripts that scroll under the camera"
        case .mirror: return "The camera in the notch"
        case .capture: return "Screenshots, recordings and text from the screen"
        case .clipboard: return "What you’ve copied, and snippets"
        case .actions: return "Speaking to the island, and Apple’s Shortcuts"
        case .convert: return "The ring around the notch, and what comes out of it"
        case .dropSnap: return "Halves and thirds, by dragging or with the arrow keys"
        case .code: return "Claude Code and pull requests"
        case .integrations: return "Notifications, Focus and your browser"
        case .performance: return "What the island may use, and when"
        case .about: return "Version and updates"
        case .typing: return "Text shortcuts, writing tools and the Hyper key"
        case .helpers: return "Showing keys, dimming, displays and your microphone"
        case .secrets: return "What stays hidden, and who used your camera"
        case .online: return "Lights, share links, feeds and folders that tidy themselves"
        }
    }
}

/// A raised card for the pages that aren't forms.
private struct SettingsCard: ViewModifier {
    var hovering = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content
            .background(shape.fill(scheme == .dark ? Color.white.opacity(hovering ? 0.1 : 0.06) : Color.white.opacity(hovering ? 1 : 0.8)))
            .overlay(shape.strokeBorder(.primary.opacity(scheme == .dark ? 0.1 : 0.06), lineWidth: 0.75))
            .shadow(color: .black.opacity(hovering ? 0.12 : 0.05), radius: hovering ? 12 : 5, y: hovering ? 5 : 2)
    }
}

/// Where Settings opens: the island as it looks now, and the pages people go to most.
struct OverviewPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let open: (SettingsPane) -> Void
    @State private var needsAccess = !OtherApps.areAllowed
    private let recheck = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    AppIcon(path: Bundle.main.bundlePath, points: 128).frame(width: 54, height: 54)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("NotchIsland").font(.system(size: 26, weight: .bold))
                        Text(Updater.shown).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("Show the island", isOn: $prefs.islandEnabled).controlSize(.large)
                }

                NotchStage(act: .open(prefs.enabledTabs), style: prefs.islandStyle, accent: model.accent)
                    .frame(height: 196)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.16), radius: 16, y: 8)

                if needsAccess {
                    HStack(spacing: 14) {
                        SettingsIcon(symbol: "hand.raised.fill", color: .orange, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("One permission is missing").font(.system(size: 13, weight: .semibold))
                            Text("For the volume display, notifications and arranging windows").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Allow…") { PermissionCenter.shared.ask(.accessibility) }.buttonStyle(.borderedProminent)
                    }
                    .padding(14)
                    .modifier(SettingsCard())
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    OverviewTile(pane: .appearance, value: prefs.islandStyle.title, open: open)
                    OverviewTile(pane: .tabs, value: "\(prefs.enabledTabs.count) in the row", open: open)
                    OverviewTile(pane: .convert, value: prefs.dropRing ? "Drag a file to the notch" : "Ring off", open: open)
                    OverviewTile(pane: .media, value: model.media.current?.title ?? "Nothing playing", open: open)
                    OverviewTile(pane: .actions, value: prefs.assistantEnabled ? "Hold the notch and speak" : "Off", open: open)
                    OverviewTile(pane: .lock, value: lockText, open: open)
                    OverviewTile(pane: .desk, value: DeskStore.shared.s.idleStart ? "Starts when you step away" : "Press ⌃⌥⌘D", open: open)
                    OverviewTile(pane: .breaks, value: DeskStore.shared.s.breaks ? "Every \(DeskStore.shared.s.eyeMinutes) minutes" : "Off", open: open)
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 26)
        }
        .onReceive(recheck) { _ in
            let now = !OtherApps.areAllowed
            if now != needsAccess { withAnimation(.easeOut(duration: 0.25)) { needsAccess = now } }
        }
    }

    private var lockText: String {
        guard prefs.lockScreenMedia else { return "Player off" }
        return "\(prefs.lockPlayerSize.title) · \(prefs.lockBackground.title)"
    }
}

private struct OverviewTile: View {
    let pane: SettingsPane
    let value: String
    let open: (SettingsPane) -> Void
    @State private var hovering = false

    var body: some View {
        Button { open(pane) } label: {
            HStack(spacing: 13) {
                SettingsIcon(symbol: pane.symbol, color: pane.color, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pane.title).font(.system(size: 13.5, weight: .semibold))
                    Text(value).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
                    .offset(x: hovering ? 2 : 0)
            }
            .padding(14)
            .contentShape(Rectangle())
            .modifier(SettingsCard(hovering: hovering))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
    }
}

// MARK: - Lock Screen

struct LockPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                LockPreview(model: model, prefs: prefs)
                    .aspectRatio(1.6, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .frame(height: 270)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            }

            Section {
                Toggle("Show what’s playing", isOn: $prefs.lockScreenMedia)
                if prefs.lockScreenMedia {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Player")
                        HStack(spacing: 12) {
                            ForEach(LockPlayerSize.allCases) { size in
                                ChoiceTile(title: size.title, isOn: prefs.lockPlayerSize == size) { prefs.lockPlayerSize = size } picture: { SizePicture(size: size) }
                            }
                        }
                    }
                    if prefs.lockPlayerSize == .full { Toggle("Lyrics beside the player", isOn: $prefs.lockLyrics) }
                }
            } footer: {
                if prefs.lockScreenMedia && prefs.lockPlayerSize == .full {
                    Note("The full-size player shows the whole picture, wide or square. Lyrics appear when the song has them; to find them, its title, artist, album and length are sent to LRCLIB.")
                }
            }

            if prefs.lockScreenMedia {
                Section {
                    HStack(spacing: 12) {
                        ForEach(LockBackground.allCases) { kind in
                            ChoiceTile(title: kind.title, isOn: prefs.lockBackground == kind) { prefs.lockBackground = kind } picture: {
                                switch kind {
                                case .wallpaper: SampleWallpaper()
                                case .artwork: MusicBackdrop(media: model.media, kind: .artwork)
                                case .vinyl: RecordSceneView(model: model, scene: prefs.recordScene)
                                }
                            }
                        }
                    }
                    if prefs.lockBackground == .artwork { Toggle("On the desktop too, behind your icons", isOn: $prefs.desktopBackground) }
                } header: {
                    Text("Background while music plays")
                } footer: {
                    Note("Your wallpaper comes back when the music stops, or half a minute after you pause. The password field always stays clear, and the arrow on the player puts everything away until next time.")
                }
            }

            if prefs.lockBackground == .vinyl { RecordOptions(model: model, prefs: prefs) }

            Section("Also on the lock screen") {
                Toggle("Timer, charging and weather", isOn: $prefs.lockScreenStatus)
                if prefs.lockScreenStatus {
                    Toggle("Time of your next event", isOn: $prefs.lockScreenEvent)
                        .help("Only the time is shown, never the event’s name")
                }
                Toggle("Unlock animation in the notch", isOn: $prefs.unlockAnimation)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: prefs.lockBackground)
        .animation(.easeInOut(duration: 0.25), value: prefs.lockPlayerSize)
    }
}

/// A picture to click, ringed when it's the one in use.
struct ChoiceTile<Picture: View>: View {
    let title: String
    let isOn: Bool
    let choose: () -> Void
    @ViewBuilder let picture: Picture
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        Button(action: choose) {
            VStack(spacing: 7) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 92)
                    .overlay { picture }
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.primary.opacity(0.12), lineWidth: 0.75))
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.accentColor, lineWidth: isOn ? 2.5 : 0))
                    .scaleEffect(hovering && !isOn ? 1.015 : 1)
                Text(title).font(.system(size: 12, weight: isOn ? .semibold : .regular)).foregroundStyle(isOn ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct SampleWallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.16, green: 0.3, blue: 0.68), Color(red: 0.47, green: 0.36, blue: 0.75), Color(red: 0.93, green: 0.56, blue: 0.45)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// How big each player is, as a little drawing.
private struct SizePicture: View {
    let size: LockPlayerSize

    var body: some View {
        ZStack {
            SampleWallpaper()
            Group {
                switch size {
                case .compact:
                    HStack(spacing: 5) {
                        art(16)
                        lines(28)
                    }
                    .padding(5)
                case .large:
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) { art(15); lines(26) }
                        Capsule().fill(.white.opacity(0.5)).frame(width: 50, height: 2.5)
                        Capsule().fill(.white.opacity(0.5)).frame(width: 50, height: 2.5)
                    }
                    .padding(6)
                case .full:
                    HStack(spacing: 9) {
                        VStack(spacing: 5) {
                            art(40)
                            Capsule().fill(.white.opacity(0.7)).frame(width: 40, height: 3)
                            Capsule().fill(.white.opacity(0.4)).frame(width: 40, height: 2.5)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach([34, 40, 28, 36], id: \.self) { width in
                                Capsule().fill(.white.opacity(width == 40 ? 0.95 : 0.35)).frame(width: CGFloat(width), height: 4)
                            }
                        }
                    }
                    .padding(8)
                }
            }
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.black.opacity(0.42)))
        }
    }

    private func art(_ side: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: side * 0.15, style: .continuous)
            .fill(LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: side, height: side)
    }

    private func lines(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Capsule().fill(.white.opacity(0.9)).frame(width: width, height: 3)
            Capsule().fill(.white.opacity(0.45)).frame(width: width * 0.7, height: 2.5)
        }
    }
}

/// Your lock screen in miniature: the real views, laid out for a whole screen and drawn small.
private struct LockPreview: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @StateObject private var stage = LockStage()
    private let screen = CGSize(width: 1512, height: 945)

    var body: some View {
        GeometryReader { geo in
            let scale = geo.size.width / screen.width
            let kind = prefs.lockScreenMedia && model.media.current != nil ? prefs.lockBackground : .wallpaper
            let layout = LockLayout(screen: screen)
            ZStack(alignment: .top) {
                SampleWallpaper()
                if kind == .wallpaper {
                    Text(Date().clock)
                        .font(.system(size: 110, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.9)).padding(.top, 60)
                } else {
                    LockBackdropView(model: model, kind: kind)
                }
                LockScreenContent(model: model, stage: stage)
                    .frame(width: screen.width, height: layout.height)
                    .offset(y: layout.top)
                if model.media.current == nil {
                    Text("Play something to see it here").font(.system(size: 34, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                        .frame(maxHeight: .infinity)
                }
                Capsule().fill(.white.opacity(0.35)).frame(width: 190, height: 34).offset(y: screen.height * 0.9)
            }
            .frame(width: screen.width, height: screen.height)
            .allowsHitTesting(false)
            .scaleEffect(scale, anchor: .topLeading)
            .onAppear { stage.backdrop = kind }
            .onChange(of: kind) { _, now in stage.backdrop = now }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 0.75))
    }
}
