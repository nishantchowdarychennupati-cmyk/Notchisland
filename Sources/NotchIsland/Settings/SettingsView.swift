import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

enum SettingsPane: String, CaseIterable, Identifiable {
    case home, permissions, lock, paper, desk, studio, breaks, jobs, general, appearance, animation, gestures, tabs, dashboard, activities, world, widgets, media, teleprompter, mirror, capture, clipboard, actions, convert, dropSnap, code, integrations, performance, about, typing, helpers, secrets, online
    var id: Self { self }

    var title: String {
        switch self {
        case .home: return "Overview"
        case .permissions: return "Permissions"
        case .lock: return "Lock Screen"
        case .paper: return "Paper Screen"
        case .desk: return "Desk Display"
        case .studio: return "Widget Studio"
        case .breaks: return "Breaks"
        case .jobs: return "Jobs & Agents"
        case .general: return "General"
        case .appearance: return "Appearance"
        case .animation: return "Animation"
        case .gestures: return "Mouse & Keys"
        case .tabs: return "Modules"
        case .activities: return "Live Activities & HUDs"
        case .dashboard: return "Dashboard"
        case .convert: return "Files & Convert"
        case .dropSnap: return "Window Snap"
        case .code: return "Code & AI"
        case .world: return "Weather, Clocks & Live"
        case .widgets: return "Timer & Calendar"
        case .media: return "Music"
        case .teleprompter: return "Teleprompter"
        case .mirror: return "Camera"
        case .capture: return "Screenshots & Recording"
        case .clipboard: return "Clipboard"
        case .actions: return "Voice & Shortcuts"
        case .integrations: return "Integrations"
        case .performance: return "Battery & Performance"
        case .about: return "About"
        case .typing: return "Keys & Text"
        case .helpers: return "Screen & Sound"
        case .secrets: return "Privacy"
        case .online: return "Home, Cloud & Folders"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "sparkles.rectangle.stack.fill"
        case .permissions: return "hand.raised.fill"
        case .lock: return "opticaldisc.fill"
        case .paper: return "doc.plaintext.fill"
        case .desk: return "display"
        case .studio: return "square.grid.3x3.square"
        case .breaks: return "eye.fill"
        case .jobs: return "hammer.fill"
        case .general: return "gearshape.fill"
        case .appearance: return "paintbrush.fill"
        case .animation: return "sparkles"
        case .gestures: return "computermouse.fill"
        case .tabs: return "square.grid.3x1.below.line.grid.1x2.fill"
        case .activities: return "slider.horizontal.below.rectangle"
        case .dashboard: return "square.grid.2x2.fill"
        case .convert: return "arrow.2.squarepath"
        case .dropSnap: return "rectangle.split.3x1.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .world: return "globe"
        case .widgets: return "timer"
        case .media: return "music.note"
        case .teleprompter: return "text.alignleft"
        case .mirror: return "camera.fill"
        case .capture: return "camera.viewfinder"
        case .clipboard: return "doc.on.clipboard.fill"
        case .actions: return "waveform"
        case .integrations: return "puzzlepiece.extension.fill"
        case .performance: return "leaf.fill"
        case .about: return "info.circle.fill"
        case .typing: return "wrench.and.screwdriver.fill"
        case .helpers: return "macwindow"
        case .secrets: return "eye.slash.fill"
        case .online: return "house.fill"
        }
    }

    /// Extra words that find this pane in Settings search.
    var keywords: String {
        switch self {
        case .home: return "home start overview summary"
        case .permissions: return "permissions allow access accessibility screen recording microphone speech camera calendar reminders location automation notifications full disk privacy security grant override protection device control data blue mark indicator"
        case .lock: return "lock screen player full size vinyl record turntable album art background wallpaper lyrics desktop widgets unlock snow holiday morning evening room scene framing"
        case .paper: return "paper texture grain matte glare eyes reading linen parchment vellum canvas e-ink warmth contrast overlay"
        case .desk: return "standby clock flip digital analog world map faces palette backdrop aurora rain night mode lid tilt idle second display theme photos burn-in lock"
        case .studio: return "widgets board glass cards countdown moon weather batteries note quote"
        case .breaks: return "eye 20-20-20 stretch posture blink slouch office hours streak rest strict"
        case .jobs: return "claude code codex gemini cursor antigravity builds xcode terminal command chime render docker agents hooks"
        case .general: return "login menu bar hover click delay haptics display full screen standby reset backup export import settings pill floating every display quit hold command q accidentally"
        case .appearance: return "theme style glass black color accent width corner shadow font visualizer preset export import"
        case .animation: return "speed fast slow spring bouncy glow rainbow wobble stretch rubber band transition indicator breathing"
        case .gestures: return "mouse wheel drag middle click side buttons keyboard shortcut hotkey swipe trackpad scroll mute"
        case .tabs: return "modules tabs order reorder default remember shelf windows screen time bluetooth translate"
        case .dashboard: return "widgets slots profiles day progress time schedule work screen time app limit"
        case .convert: return "drop actions compress zip convert jpeg png heic webp pdf word excel mp3 mp4 gif move airdrop combine ring workshop formats quality size watermark ffmpeg flipfile"
        case .dropSnap: return "window snap zones layout arrow keys halves thirds"
        case .code: return "github pull requests reviews claude code ai coding agent terminal allow deny answer permission"
        case .activities: return "hud volume brightness airpods battery charging charged full alert calendar wifi network drive usb desktop rain morning mouse trackpad"
        case .world: return "weather temperature location city clocks time zones sports scores football soccer basketball flight"
        case .widgets: return "timer pomodoro focus reminders presets sound distraction block apps eye break rest"
        case .media: return "music spotify lyrics browser youtube player headphones pause unplug disconnect"
        case .teleprompter: return "script speech speed"
        case .mirror: return "camera photo video record filter shape"
        case .capture: return "screenshot screen recording record capture ocr text colour color picker pin qr code barcode"
        case .clipboard: return "history snippets paste"
        case .actions: return "shortcuts dictation voice assistant commands apple intelligence siri ask focus type typing launcher calculator speed test menu commands windows tabs cheat sheet"
        case .integrations: return "notifications focus do not disturb browser extension microphone mute downloads screenshot screen recording"
        case .performance: return "battery power low power stats"
        case .about: return "version update check token github"
        case .typing: return "snippets text expander abbreviations hyper key caps lock writing tools grammar cheat sheet shortcuts"
        case .helpers: return "show keys keystrokes clicks zoom dim others hazeover push to talk microphone input lock pet cat displays restore windows"
        case .secrets: return "privacy screen sharing hide notifications mute apps vip people camera microphone log vault card numbers"
        case .online: return "smart home assistant hue lights cloud s3 r2 share links rss news stocks feeds folder rules automation watch sort"
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty || title.lowercased().contains(q) || keywords.contains(q)
    }

    var color: Color {
        switch self {
        case .home: return .indigo
        case .permissions: return .orange
        case .lock: return .blue
        case .paper: return .brown
        case .desk: return .indigo
        case .studio: return .purple
        case .breaks: return .green
        case .jobs: return .orange
        case .general: return .gray
        case .appearance: return .purple
        case .animation: return .pink
        case .gestures: return .cyan
        case .tabs: return .purple
        case .activities: return .orange
        case .dashboard: return .blue
        case .convert: return .pink
        case .dropSnap: return .orange
        case .code: return .brown
        case .world: return .cyan
        case .widgets: return .red
        case .media: return .pink
        case .teleprompter: return .yellow
        case .mirror: return .brown
        case .capture: return .red
        case .clipboard: return .teal
        case .actions: return .mint
        case .integrations: return .indigo
        case .performance: return .green
        case .about: return .gray
        case .typing: return .blue
        case .helpers: return .cyan
        case .secrets: return .indigo
        case .online: return .green
        }
    }
}

/// A subject in the sidebar. Its pages are tabs at the top.
private struct Subject: Identifiable, Hashable {
    let title: String
    let symbol: String
    let color: Color
    let pages: [(name: String, pane: SettingsPane)]
    var id: String { title }
    static func == (a: Subject, b: Subject) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(_ title: String, _ main: SettingsPane, _ pages: [(String, SettingsPane)] = []) {
        (self.title, symbol, color) = (title, main.symbol, main.color)
        self.pages = pages.isEmpty ? [(title, main)] : pages.map { (name: $0.0, pane: $0.1) }
    }

    /// From what you see most to what you need least.
    static let groups: [(title: String, subjects: [Subject])] = [
        ("", [
            Subject("Overview", .home),
            // (Updates and quitting are in here: never below the window's edge.)
            Subject("General", .general, [("General", .general), ("Integrations", .integrations), ("Battery", .performance), ("About", .about)]),
            Subject("Permissions", .permissions)
        ]),
        ("The Island", [
            Subject("Look", .appearance, [("Appearance", .appearance), ("Animation", .animation)]),
            Subject("Modules", .tabs, [("Row & Order", .tabs), ("Dashboard", .dashboard)]),
            Subject("Live Activities", .activities),
            Subject("Mouse & Keys", .gestures)
        ]),
        ("What It Does", [
            Subject("Music", .media),
            Subject("Files & Convert", .convert),
            Subject("Clipboard", .clipboard),
            Subject("Time & Weather", .widgets, [("Timer & Calendar", .widgets), ("Weather & Clocks", .world)]),
            Subject("Voice & Shortcuts", .actions),
            Subject("Capture & Camera", .capture, [("Screen", .capture), ("Camera", .mirror), ("Teleprompter", .teleprompter)]),
            Subject("Window Snap", .dropSnap),
            Subject("Tools", .typing, [("Keys & Text", .typing), ("Screen & Sound", .helpers), ("Privacy", .secrets), ("Home & Cloud", .online)]),
            Subject("Code & Jobs", .code, [("Code & AI", .code), ("Jobs", .jobs)])
        ]),
        ("The Whole Screen", [
            Subject("Lock Screen", .lock),
            Subject("Desk Display", .desk, [("Display", .desk), ("Widgets", .studio)]),
            Subject("Paper & Breaks", .paper, [("Paper", .paper), ("Breaks", .breaks)])
        ])
    ]
    static let all = groups.flatMap(\.subjects)
    static func holding(_ pane: SettingsPane) -> Subject { all.first { $0.pages.contains { $0.pane == pane } } ?? all[0] }

    /// The page that has what's searched for.
    func page(for query: String) -> SettingsPane? {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty || title.lowercased().contains(q) { return pages[0].pane }
        return pages.first { $0.pane.matches(query) }?.pane
    }
}

/// Which page to open next, asked for from elsewhere in the app.
final class SettingsDoor: ObservableObject {
    static let shared = SettingsDoor()
    @Published var pane: SettingsPane?
    /// Where you were when you closed the window.
    var latest = SettingsPane.home
    /// One row further down the list (1) or up (-1).
    let step = PassthroughSubject<Int, Never>()
}

/// The window the settings are in. An arrow key that nothing in it takes comes here, and goes through the list: when it has
/// just opened, nothing has the keyboard, and on macOS 27 a click doesn't give it to a list with a search field above it.
final class SettingsWindow: NSWindow {
    override func keyDown(with event: NSEvent) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        switch event.keyCode {
        case 125 where isPlain: SettingsDoor.shared.step.send(1)
        case 126 where isPlain: SettingsDoor.shared.step.send(-1)
        default: super.keyDown(with: event)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject private var door = SettingsDoor.shared
    @State private var pane = SettingsDoor.shared.pane ?? SettingsDoor.shared.latest
    @State private var query = ""
    /// The page you were on last, for every subject.
    @State private var last: [String: SettingsPane] = [:]

    var body: some View {
        NavigationSplitView {
            ScrollViewReader { sidebar in List(selection: Binding(get: { Subject.holding(pane).id }, set: { id in
                if let subject = Subject.all.first(where: { $0.id == id }) { open(subject) }
            })) {
                ForEach(Subject.groups, id: \.title) { group in
                    let found = group.subjects.filter { $0.page(for: query) != nil }
                    if !found.isEmpty {
                        if group.title.isEmpty { ForEach(found) { row($0) } } else { Section(group.title) { ForEach(found) { row($0) } } }
                    }
                }
            }
            // A page opened from somewhere else may be further down the list than you can see.
            .onAppear { DispatchQueue.main.async { sidebar.scrollTo(Subject.holding(pane).id) } }
            .onChange(of: pane) { _, new in withAnimation(.easeOut(duration: 0.2)) { sidebar.scrollTo(Subject.holding(new).id) } } }
            .searchable(text: $query, placement: .sidebar, prompt: "Search")
            .modifier(CleanEdge())
            .onChange(of: query) { _, q in
                guard !q.isEmpty, Subject.holding(pane).page(for: q) == nil || !pane.matches(q), let page = Subject.all.lazy.compactMap({ $0.page(for: q) }).first else { return }
                pane = page
            }
            // (Last, so nothing around the list can override it: narrower than this and the names are cut off.)
            .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 260)
        } detail: {
            PageBeside(pane: $pane) { detail($0) }
        }
        .toggleStyle(.switch)
        .modifier(NoWindowTitle())
        .frame(minWidth: 760, minHeight: 520)
        .onChange(of: pane) { _, new in
            last[Subject.holding(new).id] = new
            door.latest = new
        }
        .onReceive(door.$pane) { if let page = $0 { pane = page; DispatchQueue.main.async { door.pane = nil } } }
        .onReceive(door.step) { step in
            let rows = Subject.all.filter { $0.page(for: query) != nil }
            guard let at = rows.firstIndex(where: { $0.id == Subject.holding(pane).id }), rows.indices.contains(at + step) else { return }
            open(rows[at + step])
        }
    }

    /// Its page you were on last, or the one that has what you're searching for.
    private func open(_ subject: Subject) {
        pane = query.isEmpty ? last[subject.id] ?? subject.pages[0].pane : subject.page(for: query) ?? subject.pages[0].pane
    }

    private func row(_ subject: Subject) -> some View {
        Label { Text(subject.title) } icon: { SettingsIcon(symbol: subject.symbol, color: subject.color) }
            .tag(subject.id)
    }

    @ViewBuilder private func detail(_ pane: SettingsPane) -> some View {
        switch pane {
        case .home: OverviewPane(model: model, prefs: prefs) { self.pane = $0 }
        case .permissions: PermissionsPane()
        case .lock: LockPane(model: model, prefs: prefs)
        case .paper: PaperPane()
        case .desk: DeskPane(model: model)
        case .studio: StudioPane(model: model)
        case .breaks: BreaksPane(model: model)
        case .jobs: JobsPane(model: model)
        case .general: GeneralPane(prefs: prefs)
        case .appearance: AppearancePane(model: model, prefs: prefs)
        case .animation: AnimationPane(model: model, prefs: prefs)
        case .gestures: GesturesPane(prefs: prefs)
        case .mirror: MirrorPane(model: model, prefs: prefs)
        case .capture: CapturePane(model: model, prefs: prefs)
        case .teleprompter: TeleprompterPane(model: model, prefs: prefs)
        case .tabs: TabsPane(model: model, prefs: prefs, shelf: model.shelf)
        case .activities: ActivitiesPane(model: model, prefs: prefs)
        case .widgets: WidgetsPane(prefs: prefs, calendar: model.calendar)
        case .media: MediaPane(prefs: prefs)
        case .clipboard: ClipboardPane(prefs: prefs, store: model.clipboard)
        case .actions: ActionsPane(search: model.search, prefs: prefs, shortcuts: model.shortcuts)
        case .performance: PerformancePane(prefs: prefs, power: model.power)
        case .world: WorldPane(model: model, prefs: prefs)
        case .integrations: IntegrationsPane(model: model, prefs: prefs)
        case .dashboard: DashboardPane(model: model, prefs: prefs)
        case .convert: ConvertPane(model: model, prefs: prefs)
        case .dropSnap: DropSnapPane(prefs: prefs)
        case .code: CodePane(model: model, prefs: prefs)
        case .typing: TypingPane()
        case .helpers: HelpersPane()
        case .secrets: PrivatePane(prefs: prefs)
        case .online: OnlinePane()
        case .about: AboutPane(updater: model.updater, prefs: prefs)
        }
    }
}

/// The page beside the list. It turns a moment after your click: first that shows in the list, then the page is built, which
/// takes longer than a click should.
///
/// (Which page it is, is kept in here. macOS 26 draws the columns of a split view on their own, and whatever changes around
/// them without a click or a key only shows in them with the next one.)
private struct PageBeside<Page: View>: View {
    @Binding var pane: SettingsPane
    let page: (SettingsPane) -> Page
    @State private var shown: SettingsPane
    @State private var aim = Aim()

    /// Where you want to go: the last click counts.
    private final class Aim {
        var page: SettingsPane?
    }

    init(pane: Binding<SettingsPane>, @ViewBuilder page: @escaping (SettingsPane) -> Page) {
        _pane = pane
        self.page = page
        _shown = State(initialValue: pane.wrappedValue)
    }

    var body: some View {
        let subject = Subject.holding(shown)
        VStack(spacing: 0) {
            if shown != .home { PaneHeader(pane: shown, title: subject.title) }
            if subject.pages.count > 1 {
                Picker("Page", selection: Binding(get: { subject.pages.contains { $0.pane == pane } ? pane : shown }, set: { pane = $0 })) {
                    ForEach(subject.pages, id: \.pane) { Text($0.name).tag($0.pane) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize().padding(.top, 8).padding(.bottom, 2)
            }
            page(shown)
                .formStyle(.grouped)
                .scrollContentBackground(.hidden)
                .id(shown)
                .transition(.opacity)
        }
        .background(PaneBackdrop(color: subject.color))
        .animation(.easeOut(duration: 0.18), value: shown)
        .onChange(of: pane) { _, new in turn(to: new) }
    }

    private func turn(to page: SettingsPane) {
        aim.page = page
        let turn = { if aim.page == page { shown = page } }
        // (With a record player on it: its pictures are made first, in the background.)
        guard page == .lock || page == .desk else { return MainLoop.perform(after: 0.02, turn) }
        DispatchQueue.global(qos: .userInitiated).async {
            RecordRoom.warmUp()
            RecordView.warmUp()
            MainLoop.perform(turn)
        }
    }
}

/// Each page has its own header, so the bar above it stays empty.
/// What's scrolled away ends at the search field. (From macOS 26 on it would shine through above and below it.)
private struct CleanEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) { content.scrollEdgeEffectStyle(.hard, for: .top) } else { content }
    }
}

private struct NoWindowTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.toolbar(removing: .title) } else { content }
    }
}

/// A rounded tile with a little depth, like an app icon.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .semibold))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.18), radius: size * 0.03, y: size * 0.02)
            .frame(width: size, height: size)
            .background(shape.fill(color.gradient))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: max(size * 0.02, 0.5)))
    }
}

/// Every symbol gets the same room, so the words of a list stand exactly below each other.
struct ListLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon.frame(width: 20)
            configuration.title
        }
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range)
                    .frame(minWidth: 160)
                Text(format(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 56, alignment: .trailing)
            }
        }
    }
}

// MARK: - General

struct GeneralPane: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject private var login = LaunchAtLogin.shared
    @State private var confirmReset = false
    @State private var backupNote: String?

    private func saveBackup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NotchIsland Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        guard panel.isAnswered(), let url = panel.url, let data = prefs.export() else { return }
        backupNote = (try? data.write(to: url)) != nil ? "Saved" : "It couldn’t be saved there"
    }

    private func restoreBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        guard panel.isAnswered(), let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        backupNote = prefs.restore(from: data) ? "Restored" : "That isn’t a NotchIsland backup"
    }

    var body: some View {
        Form {
            Section {
                Toggle("Show the island", isOn: $prefs.islandEnabled)
                Toggle("Launch at login", isOn: $login.isEnabled).onAppear { login.refresh() }
                Toggle("Show icon in menu bar", isOn: $prefs.showMenuBarIcon)
                Toggle("Hide the notch (black menu bar strip)", isOn: $prefs.hideNotch)
                Toggle("Shortcuts: ⌃⌥V clipboard · ⌃⌥B baskets · ⌃⌥F shelf", isOn: $prefs.droppyHotKeys)
                Toggle("Cards tilt in 3D under the pointer", isOn: $prefs.parallax)
            } footer: {
                if !prefs.showMenuBarIcon {
                    Note("Open NotchIsland again from Applications, or click the gear in the island, to get back here.")
                }
            }

            Section {
                AppPickerList(apps: $prefs.autoHideApps)
            } header: {
                Text("Autofade")
            } footer: {
                Note("The island fades away while one of these apps is in front (Keynote, games, video editors…) and comes back when you switch away.")
            }

            Section {
                Toggle("Hold ⌘Q to quit an app", isOn: $prefs.holdToQuit)
                if prefs.holdToQuit {
                    PermissionNote(permission: .accessibility)
                    Picker("Hold it for", selection: $prefs.quitHoldTime) {
                        Text("Half a second").tag(0.5)
                        Text("A moment").tag(0.8)
                        Text("A second and a half").tag(1.5)
                    }
                    AppPickerList(apps: $prefs.quitAtOnce)
                }
            } header: {
                Text("Quitting")
            } footer: {
                Note("⌘Q sits right beside ⌘W. With this on, a short press only shows a ring at the notch; the app quits once the ring is full. Apps in the list quit at once, as ever. So does ⌘Q in virtual machines and remote desktops, which need it themselves.")
            }

            Section("Interaction") {
                Picker("Open the island", selection: $prefs.openMode) {
                    ForEach(OpenMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if prefs.openMode == .hover {
                    SliderRow(title: "Hover delay", value: $prefs.hoverDelay, range: 0...0.8) { String(format: "%.2fs", $0) }
                }
                SliderRow(title: "Close delay", value: $prefs.closeDelay, range: 0.1...1.5) { String(format: "%.2fs", $0) }
                Toggle("Haptic feedback", isOn: $prefs.haptics)
            }

            Section {
                Toggle("Keep menu bar items usable", isOn: $prefs.menuBarFriendly)
                if prefs.menuBarFriendly {
                    Toggle("Open only from the notch itself", isOn: $prefs.openFromNotchOnly)
                    Toggle("Tuck live activities away near menu bar items", isOn: $prefs.yieldToMenuBar)
                    Picker("Hold to reach the menu bar", selection: $prefs.passThroughKey) {
                        ForEach(PassThroughKey.allCases) { Text($0.title).tag($0) }
                    }
                }
            } header: {
                Text("Menu bar")
            } footer: {
                Note(prefs.menuBarFriendly
                     ? "Live activities (music, timers) cover a little of the menu bar beside the notch. With this on, clicks there go to the menu bar, the activity tucks into the notch when your pointer moves next to it, and holding the key makes the island ignore the mouse entirely, so you can click or ⌘-drag menu bar items underneath it."
                     : "Off: the whole island, including live activities beside the notch, responds to the pointer as it did before.")
            }

            Section("Display") {
                Picker("Show on", selection: $prefs.displayChoice) {
                    ForEach(DisplayChoice.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Show over full-screen apps", isOn: $prefs.showInFullScreen)
                Toggle("Show the island in screenshots, recordings & screen sharing", isOn: Binding(
                    get: { !prefs.hideFromCapture }, set: { prefs.hideFromCapture = !$0 }))
                Toggle("On screens without a notch, always show a small pill", isOn: $prefs.noNotchPill)
                    .help("Otherwise the island stays invisible there until something is happening or you hover the top centre of the screen")
                Toggle("Float below the edge on screens without a notch", isOn: $prefs.floatingPill)
                    .help("A free-standing pill, like the Dynamic Island on iPhone, instead of a shape hanging from the edge of the screen")
            }

            Section {
                HStack {
                    Button("Save a Backup…") { saveBackup() }
                    Button("Restore…") { restoreBackup() }
                    if let backupNote { Text(backupNote).foregroundStyle(.secondary) }
                }
            } header: {
                Text("Settings backup")
            } footer: {
                Note("One small file with all your settings, to keep or to take to another Mac. It leaves out clipboard history, notes, shelf files and access tokens.")
            }

            Section {
                Button("Reset All Settings…", role: .destructive) { confirmReset = true }
            }
        }
        .confirmationDialog("Reset all settings to their defaults?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { prefs.reset() }
        }
    }
}

// MARK: - Appearance

struct AppearancePane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(hex: prefs.customAccentHex) ?? .orange },
            set: { prefs.customAccentHex = $0.hexString }
        )
    }

    private let swatches = ["#FF9F0A", "#FF375F", "#BF5AF2", "#0A84FF", "#64D2FF", "#30D158", "#FFD60A", "#FFFFFF"]

    private static let own = "Custom"

    /// The ready-made size the island has, or your own.
    private var readyMade: Binding<String> {
        Binding(
            get: { IslandSize.presets.first { Int(prefs.expandedWidth) == Int($0.width) && Int(prefs.contentHeight) == Int($0.height) }?.name ?? Self.own },
            set: { name in
                guard let size = IslandSize.presets.first(where: { $0.name == name }) else { return }
                withAnimation(islandSpring) {
                    (prefs.expandedWidth, prefs.contentHeight) = (size.width, size.height)
                    (prefs.mirrorSize, prefs.tpHeight) = (max(size.height * 1.25, 150), max(size.height, 136))
                }
            }
        )
    }

    var body: some View {
        Form {
            Section {
                IslandPreview(model: model, prefs: prefs)
                    .frame(height: 170)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                Picker("Ready-made", selection: readyMade) {
                    ForEach(IslandSize.presets, id: \.name) { Text($0.name).tag($0.name) }
                    // (Only there while it's a size of your own.)
                    if readyMade.wrappedValue == Self.own { Text(Self.own).tag(Self.own) }
                }
                .pickerStyle(.segmented)
                SliderRow(title: "Width", value: $prefs.expandedWidth, range: IslandSize.widths) { "\(Int($0)) pt" }
                SliderRow(title: "Height", value: $prefs.contentHeight, range: IslandSize.heights) { "\(Int($0)) pt" }
                SliderRow(title: "Height of Camera", value: $prefs.mirrorSize, range: 130...400) { "\(Int($0)) pt" }
                SliderRow(title: "Height of Teleprompter", value: $prefs.tpHeight, range: 110...400) { "\(Int($0)) pt" }
                SliderRow(title: "Text and buttons", value: $prefs.contentZoom, range: 0.55...1) { $0 > 0.995 ? "Fill it" : "\(Int(($0 * 100).rounded()))%" }
                SliderRow(title: "Roundness", value: $prefs.cornerRadius, range: 8...60) { "\(Int($0)) pt" }
                Toggle("Each module keeps its own size", isOn: $prefs.ownSizes)
                if prefs.ownSizes, !prefs.moduleSizes.isEmpty { Button("All the Same Again") { prefs.moduleSizes = [:] } }
                Button("Try It") { model.open(); model.keyboardHold = true }
            } header: { Text("Size") } footer: {
                Note("Or pull a lower corner of the open island; double-click the corner for the usual size. Modules grow and shrink with it, so nothing is cut off. With “Text and buttons” below 100% a bigger island shows more instead of showing it larger.")
            }

            ThemesSection(themes: model.themes)

            Section {
                Picker("Material", selection: $prefs.islandStyle) {
                    ForEach(IslandStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                if prefs.islandStyle.isGlass {
                    SliderRow(title: "Darken the glass", value: $prefs.glassDim, range: 0...0.6) {
                        $0 < 0.01 ? "Clear" : "\(Int(($0 * 100).rounded()))%"
                    }
                }
                Toggle("Drop shadow", isOn: $prefs.showShadow)
                Toggle("Ambient light from the album art", isOn: $prefs.ambientLight)
                Toggle("Rounded font", isOn: $prefs.roundedFont)
            } header: {
                Text("Style")
            } footer: {
                if prefs.islandStyle.isGlass {
                    Note("Clear Glass shows what's behind the island; Tinted Glass frosts it for easier reading. Both use Apple's Liquid Glass on macOS 26 and later, and a frosted blur on older versions. If text is hard to read over bright windows, darken the glass a little. The closed island stays black to match the notch.")
                }
            }

            Section("Colour") {
                Picker("Accent colour", selection: $prefs.accentMode) {
                    ForEach(AccentMode.allCases) { Text($0.title).tag($0) }
                }
                if prefs.accentMode == .custom {
                    LabeledContent("Presets") {
                        HStack(spacing: 8) {
                            ForEach(swatches, id: \.self) { hex in
                                Button { prefs.customAccentHex = hex } label: {
                                    Circle()
                                        .fill(Color(hex: hex) ?? .orange)
                                        .frame(width: 18, height: 18)
                                        .overlay(Circle().strokeBorder(.primary.opacity(prefs.customAccentHex == hex ? 0.8 : 0.15), lineWidth: 2))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    ColorPicker("Custom colour", selection: customColor, supportsOpacity: false)
                }
            }

            Section("Top bar") {
                Toggle("Battery", isOn: $prefs.batteryInHeader)
                if prefs.batteryInHeader { Toggle("With its percentage", isOn: $prefs.batteryPercent) }
                if prefs.weatherEnabled { Toggle("Temperature", isOn: $prefs.weatherInHeader) }
            }

            Section("Closed island") {
                SliderRow(title: "Extra width", value: $prefs.closedRoom, range: 0...80) { "\(Int($0)) pt" }
                if !model.hasNotch { SliderRow(title: "Width without a notch", value: $prefs.pillWidth, range: 110...340) { "\(Int($0)) pt" } }
                Picker("Music visualizer", selection: $prefs.visualizer) {
                    ForEach(VisualizerStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Bars follow the actual music", isOn: $prefs.visualizerReactive)
                    .onChange(of: prefs.visualizerReactive) { _, on in if on { model.audioTap.resetAvailability() } }
                    .help("The sound is only turned into bar heights, while music plays and the bars are visible. Nothing is recorded.")
                if prefs.visualizerReactive, prefs.visualizer != .off { PermissionNote(permission: .systemAudio) }
                Toggle("Show album art", isOn: $prefs.compactArtwork)
            }
        }
    }
}

/// Live, scaled-down preview of the island on a fake desktop.
struct IslandPreview: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        let scale: CGFloat = 0.42
        let width = CGFloat(prefs.expandedWidth) * scale
        let shape = NotchShape(topRadius: 7, bottomRadius: CGFloat(prefs.cornerRadius) * scale)

        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.35, blue: 0.75), Color(red: 0.6, green: 0.3, blue: 0.7), Color(red: 0.95, green: 0.55, blue: 0.4)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Rectangle().fill(.black.opacity(0.25)).frame(height: 14)

            ZStack(alignment: .top) {
                IslandBackground(shape: shape, style: prefs.islandStyle, dim: prefs.glassDim, isOpen: true, notchHeight: 16,
                                 accent: model.accent, dropTargeted: false)
                GlowBorder(shape: shape, style: prefs.glowStyle, accent: model.accent, animate: true)
                HStack(spacing: 10) {
                    ArtworkView(image: model.media.artwork, cornerRadius: 8, accent: model.accent, spinning: prefs.artworkSpin)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(.white.opacity(0.9)).frame(width: 70, height: 6)
                        Capsule().fill(.white.opacity(0.45)).frame(width: 46, height: 5)
                        Capsule().fill(model.accent).frame(width: 90, height: 3)
                    }
                    Spacer()
                    AudioVisualizer(style: prefs.visualizer, playing: true, animate: true, color: model.accent, height: 12)
                }
                .padding(.horizontal, 22)
                .padding(.top, 24)
            }
            .frame(width: width + 14, height: min(max((CGFloat(prefs.contentHeight) + 57) * scale, 62), 170))
            .shadow(color: .black.opacity(prefs.showShadow && !prefs.islandStyle.isGlass ? 0.5 : 0), radius: 10, y: 4)
            .fontDesign(prefs.roundedFont ? .rounded : .default)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(10)
        .animation(islandSpring, value: prefs.expandedWidth)
        .animation(islandSpring, value: prefs.cornerRadius)
    }
}

// MARK: - Animation

struct AnimationPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @State private var demoOpen = false

    var body: some View {
        Form {
            Section {
                Picker("Spring style", selection: $prefs.animationStyle) {
                    ForEach(AnimationStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                SliderRow(title: "Speed", value: $prefs.animationSpeed, range: 0.6...1.6) { abs($0 - 1) < 0.03 ? "Normal" : String(format: "%.1f×", $0) }
                LabeledContent("Try it") {
                    Button(demoOpen ? "Close" : "Open") {
                        withAnimation(prefs.animationStyle.animation.speed(prefs.animationSpeed)) { demoOpen.toggle() }
                    }
                }
                ZStack(alignment: .top) {
                    Color.black.opacity(0.05)
                    NotchShape(topRadius: 6, bottomRadius: demoOpen ? 20 : 8)
                        .fill(.black)
                        .frame(width: demoOpen ? 260 : 110, height: demoOpen ? 80 : 18)
                }
                .frame(height: 90)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Motion")
            } footer: {
                Note("When Reduce Motion is on in System Settings, NotchIsland uses simple fades instead.")
            }

            Section("Transitions") {
                Picker("Opening content", selection: $prefs.contentEntrance) {
                    ForEach(ContentEntrance.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Switching tabs", selection: $prefs.tabTransition) {
                    ForEach(TabTransition.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Tab indicator", selection: $prefs.tabIndicator) {
                    ForEach(TabIndicator.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section("Effects") {
                Picker("Border glow", selection: $prefs.glowStyle) {
                    ForEach(GlowStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                SliderRow(title: "Glow intensity", value: $prefs.glowIntensity, range: 0.4...2) { String(format: "%.1f×", $0) }
                Toggle("Breathing glow while music plays", isOn: $prefs.idleBreathing)
                Toggle("Grow slightly when hovering", isOn: $prefs.hoverGrow)
                Toggle("Bounce icons on alerts", isOn: $prefs.alertBounce)
                Toggle("Spin album art like a record", isOn: $prefs.artworkSpin)
                Toggle("Lean towards the pointer as it comes near", isOn: $prefs.hoverStretch)
                Toggle("Swell where the pointer is behind the camera", isOn: $prefs.pointerSwell)
                Toggle("A soft wobble when an alert arrives", isOn: $prefs.alertWobble)
            }
        }
    }
}

// MARK: - Gestures

struct GesturesPane: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                Toggle("Wheel: open the island, change tabs, volume and more", isOn: $prefs.mouseWheel)
                Toggle("Drag the notch down to open it, or sideways to skip", isOn: $prefs.mouseDrag)
                Toggle("Middle click pauses, side buttons change track or tab", isOn: $prefs.mouseButtons)
                if prefs.openMode == .hover {
                    Toggle("Wait until the pointer settles before opening", isOn: $prefs.hoverIntent)
                        .help("Keeps the island closed when you’re only passing over it on the way to a menu")
                }
            } header: {
                Text("Mouse")
            } footer: {
                Note("The wheel works on whatever is under the pointer: the tab bar, a volume slider, the song’s progress bar, the timer dial, the month in Agenda. Over the closed notch it opens the island. To close it, click or drag up the handle that appears at its bottom edge, or just move away. The pin beside Settings keeps it open.")
            }

            Section {
                Toggle("Swipe left or right to switch tabs", isOn: $prefs.swipeTabs)
                if prefs.swipeTabs {
                    Picker("Style", selection: $prefs.swipeStyle) {
                        ForEach(SwipeStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if prefs.swipeStyle == .continuous {
                        Toggle("Keep gliding after a flick (momentum)", isOn: $prefs.swipeMomentum)
                    }
                    SliderRow(title: "Sensitivity", value: $prefs.swipeSensitivity, range: 0.5...2) { String(format: "%.1f×", $0) }
                    Toggle("Reverse swipe direction", isOn: $prefs.swipeReversed)
                    Toggle("Wrap around from last tab to first", isOn: $prefs.wrapTabs)
                }
                Toggle("Haptic tick when the tab changes", isOn: $prefs.tabHaptics)
            } header: {
                Text("Two-finger swipe")
            } footer: {
                Note("Swipe with two fingers on the trackpad while the cursor is over the open island. Continuous moves through tabs as your fingers travel, like a slider; you can also drag across the tab bar with the mouse. Where a page has a row that scrolls sideways itself, like Clipboard or Files, swipe over the tabs at the top.")
            }

            Section {
                Toggle("Scroll down on the notch to open", isOn: $prefs.scrollToOpen)
                Toggle("Swipe sideways on the closed notch to change track", isOn: $prefs.swipeTrack)
                Toggle("Hover the closed notch for a play/pause button (when opening by click)", isOn: $prefs.hoverControls)
            } footer: {
                Note("Swipe down with two fingers over the notch to open the island; swipe up over the top row to close it.")
            }

            Section {
                // (What Search has isn't offered: macOS lets an app take a shortcut only once.)
                Picker("Open or close the island", selection: $prefs.hotKey) {
                    ForEach(HotKeyChoice.allCases.filter { $0 == prefs.hotKey || !sameKeys($0.combo, prefs.searchKey.combo) }) { Text($0.title).tag($0) }
                }
                ShortcutNote(combo: prefs.hotKey.combo)
                Toggle("⌃⌥1 – ⌃⌥9 jump straight to a tab", isOn: $prefs.tabHotKeys)
                Toggle("⌃⌥M mutes the microphone for every app", isOn: $prefs.muteHotKey)
            } header: {
                Text("Shortcuts from any app")
            } footer: {
                Note("Optional: turn off any you don’t want. Tab numbers follow the order of your tabs.")
            }
        }
    }
}

// MARK: - Teleprompter

struct TeleprompterPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                LabeledContent("Scripts") {
                    Button("Open Teleprompter Editor…") { model.openTeleprompterEditor() }
                }
                LabeledContent("Current script", value: Preferences.scriptTitle(prefs.currentScript))
            } footer: {
                Note("Write, paste and manage your speeches in the Teleprompter editor (also in the menu bar icon's menu). The notch only shows the script and plays it.")
            }

            Section("Playback") {
                Toggle("Follow my voice instead of a fixed speed", isOn: $prefs.tpFollowVoice)
                    .help("Listens as you read and keeps your place: it waits when you pause and catches up when you skip ahead. Recognised on this Mac when possible.")
                SliderRow(title: "Speed", value: $prefs.tpSpeed, range: 10...200) { "\(Int($0)) pt/s" }
                    .disabled(prefs.tpFollowVoice)
                Stepper(prefs.tpCountdown == 0 ? "No countdown" : "Countdown: \(prefs.tpCountdown) s",
                        value: $prefs.tpCountdown, in: 0...10)
                Toggle("Start again from the top when it ends", isOn: $prefs.tpLoop)
                Toggle("Keep the island open while it plays", isOn: $prefs.tpKeepOpen)
            }

            Section {
                SliderRow(title: "Text size", value: $prefs.tpFontSize, range: 14...44) { "\(Int($0)) pt" }
                SliderRow(title: "Height", value: $prefs.tpHeight, range: 110...400) { "\(Int($0)) pt" }
                Toggle("Center the text", isOn: $prefs.tpCenter)
                Toggle("Reading line marker", isOn: $prefs.tpReadingLine)
                Toggle("Mirror the text (for teleprompter glass)", isOn: $prefs.tpMirror)
            } header: {
                Text("Display")
            } footer: {
                Note("While reading: press play, swipe up or down with two fingers to move through the text, and use the tortoise and hare buttons to change speed. Keeping the island open means it stays put even when the cursor is elsewhere; press pause to let it close.")
            }
        }
    }
}

// MARK: - Mirror

struct MirrorPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var camera: CameraController
    let accent: Color

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        camera = model.camera
        accent = model.accent
    }

    var body: some View {
        Form {
            Section {
                Picker("Camera", selection: Binding(
                    get: { camera.currentDeviceID ?? prefs.cameraDeviceID },
                    set: { id in if let device = camera.devices.first(where: { $0.uniqueID == id }) { camera.select(device) } }
                )) {
                    if camera.devices.isEmpty { Text("No cameras found").tag(prefs.cameraDeviceID) }
                    ForEach(camera.devices, id: \.uniqueID) { device in
                        Text(device.localizedName).tag(device.uniqueID)
                    }
                }
                HStack {
                    Button("Open Camera Window") { model.openCameraWindow() }
                    Button("Video Effects…") { camera.showVideoEffects() }
                    DoneButton(title: "Look for Cameras") { camera.refreshDevices() }
                }
            } header: {
                Text("Camera")
            } footer: {
                Note("Includes your iPhone through Continuity Camera and USB webcams. Video Effects opens macOS's Portrait, Studio Light, Center Stage and background controls.")
            }

            Section {
                HStack(spacing: 14) {
                    ForEach(MirrorShape.allCases) { shape in
                        Button { prefs.mirrorShape = shape } label: {
                            VStack(spacing: 6) {
                                shape.shape
                                    .fill(LinearGradient(colors: [accent.opacity(0.8), .purple.opacity(0.7)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 34 * shape.aspect, height: 34)
                                    .overlay(shape.shape.stroke(prefs.mirrorShape == shape ? Color.primary : .clear, lineWidth: 2))
                                Text(shape.title).font(.caption)
                                    .foregroundStyle(prefs.mirrorShape == shape ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            } header: {
                Text("Shape")
            }

            Section("Preview") {
                SliderRow(title: "Size in the notch", value: $prefs.mirrorSize, range: 130...400) { "\(Int($0)) pt" }
                SliderRow(title: "Zoom", value: $prefs.mirrorZoom, range: 1...2) { String(format: "%.1f×", $0) }
                SliderRow(title: "Brightness", value: $prefs.mirrorExposure, range: -1.5...1.5) { String(format: "%+.1f", $0) }
                Picker("Filter", selection: $prefs.mirrorFilter) {
                    ForEach(MirrorFilter.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Mirror the image", isOn: $prefs.mirrorFlip)
                Toggle("Grid", isOn: $prefs.mirrorGrid)
                Toggle("Accent border", isOn: $prefs.mirrorBorder)
                Toggle("Ring light", isOn: $prefs.mirrorRingLight)
                if prefs.mirrorRingLight {
                    SliderRow(title: "Ring brightness", value: $prefs.mirrorRingIntensity, range: 0.2...1) { "\(Int($0 * 100))%" }
                }
            }

            Section {
                Picker("Self-timer", selection: $prefs.cameraTimer) {
                    Text("Off").tag(0)
                    Text("3 seconds").tag(3)
                    Text("10 seconds").tag(10)
                }
                Toggle("Screen flash", isOn: $prefs.cameraFlash)
                Toggle("Shutter sounds", isOn: $prefs.cameraSound)
                Picker("Photo format", selection: $prefs.photoFormat) {
                    ForEach(PhotoFormat.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Copy each photo to the clipboard", isOn: $prefs.photoCopyToClipboard)
                folderRow("Save photos to", url: prefs.photoFolderURL) { prefs.photoFolder = $0 }
            } header: {
                Text("Photos")
            } footer: {
                Note("Photos are saved with your filter, zoom, brightness and mirroring applied.")
            }

            Section {
                Toggle("Record sound from the microphone", isOn: $prefs.recordAudio)
                Picker("Quality", selection: $prefs.cameraQuality) {
                    ForEach(CameraQuality.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: prefs.cameraQuality) { _, _ in camera.applyQuality() }
                folderRow("Save videos to", url: prefs.videoFolderURL) { prefs.videoFolder = $0 }
            } header: {
                Text("Video")
            } footer: {
                Note("Recording keeps going if the island closes; the notch shows a red timer. Click it to come back and stop. Filters apply to the preview and photos; videos are saved unfiltered.")
            }

            Section {
                EmptyView()
            } footer: {
                Note("The camera only runs while the Camera tab or camera window is open, or while recording, and turns off the moment nothing needs it.")
            }
        }
    }

    private func folderRow(_ title: String, url: URL, set: @escaping (String) -> Void) -> some View {
        LabeledContent(title) {
            HStack {
                Text(url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    panel.canCreateDirectories = true
                    panel.directoryURL = url
                    if panel.isAnswered(), let chosen = panel.url { set(chosen.path) }
                }
                Button("Show") {
                    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                    Front.open(url)
                }
            }
        }
    }
}

// MARK: - Tabs

struct TabsPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var shelf: ShelfStore

    var body: some View {
        Form {
            Section {
                let order = prefs.orderedTabs
                ForEach(Array(order.enumerated()), id: \.element) { index, tab in
                    HStack {
                        Toggle(isOn: prefs.binding(for: tab)) {
                            Label(tab.title, systemImage: tab.symbol).labelStyle(ListLabel())
                        }
                        .disabled(tab == .home)
                        Spacer()
                        Button { prefs.moveTabs(from: IndexSet(integer: index), to: index - 1) } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(index == 0)
                        .hint("Move \(tab.title) up")
                        Button { prefs.moveTabs(from: IndexSet(integer: index), to: index + 2) } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(index == order.count - 1)
                        .hint("Move \(tab.title) down")
                        Button { model.openModuleWindow(tab) } label: { Image(systemName: "macwindow") }
                            .hint("Open \(tab.title) in its own window")
                    }
                    .buttonStyle(.borderless)
                }
                .onMove { prefs.moveTabs(from: $0, to: $1) }
            } header: {
                Text("Modules")
            } footer: {
                Note("Turn modules on or off and use the arrows (or drag) to reorder them; the top bar follows this order. Turning a module off also stops what it does in the background. Right-click a module's icon in the island to hide it, choose which ones show, or open it in its own window.")
            }

            Section {
                Picker("When the island opens", selection: $prefs.rememberTab) {
                    Text("Return to the last tab").tag(true)
                    Text("Always show one tab").tag(false)
                }
                if !prefs.rememberTab {
                    Picker("Open to", selection: $prefs.defaultTab) {
                        ForEach(prefs.enabledTabs) { Text($0.title).tag($0) }
                    }
                }
            } footer: {
                Note(prefs.rememberTab ? "NotchIsland remembers the tab you were on, even after a restart." : "")
            }

            if prefs.isEnabled(.shelf) {
                Section("File Shelf") {
                    Toggle("Open the shelf when dragging files to the notch", isOn: $prefs.shelfOpenOnDrag)
                    Toggle("Show recent files on the shelf", isOn: $prefs.shelfRecents)
                    Toggle("Shake while dragging files to summon a floating basket", isOn: $prefs.basketEnabled)
                    Toggle("Big preview when you rest the pointer on a file", isOn: $prefs.hoverPeek)
                    Toggle("Shrink idle baskets to a small bubble", isOn: $prefs.basketAutoCollapse)
                    if prefs.basketEnabled {
                        Picker("Shake needed", selection: $prefs.basketSensitivity) {
                            Text("Firm").tag(0)
                            Text("Normal").tag(1)
                            Text("Light").tag(2)
                        }
                    }
                    LabeledContent("Watch a folder") {
                        HStack {
                            Text(prefs.shelfWatchFolder.isEmpty ? "Off" : (prefs.shelfWatchFolder as NSString).abbreviatingWithTildeInPath)
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Button("Choose…") {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = true
                                panel.canChooseFiles = false
                                panel.prompt = "Watch"
                                if panel.isAnswered(), let url = panel.url { prefs.shelfWatchFolder = url.path }
                            }
                            if !prefs.shelfWatchFolder.isEmpty {
                                Button("Stop") { prefs.shelfWatchFolder = "" }
                            }
                        }
                    }
                    .help("New files that appear there (screenshots, downloads…) land on the shelf automatically.")
                    LabeledContent("Items on shelf", value: "\(shelf.items.count)")
                    Button("Clear Shelf", role: .destructive) { shelf.clear() }
                        .disabled(shelf.items.isEmpty)
                }
            }
        }
    }
}

// MARK: - Live Activities & HUDs

struct ActivitiesPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                let list = model.activityPriorityList
                ForEach(Array(list.enumerated()), id: \.element.key) { index, activity in
                    HStack {
                        Text("\(index + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 18)
                        Label(activity.title, systemImage: activity.symbol).labelStyle(ListLabel())
                        Spacer()
                        Button { model.moveActivity(index, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0)
                            .hint("Move \(activity.title) up")
                        Button { model.moveActivity(index, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == list.count - 1)
                            .hint("Move \(activity.title) down")
                    }
                    .buttonStyle(.borderless)
                }
                Button("Reset Order") { prefs.activityPriority = [] }
            } header: {
                Text("Priority when several are running")
            } footer: {
                Note("The highest one running leads beside the notch and the next sits in the bubble. Click the bubble to step through them all, swipe sideways on the notch, or right-click the notch → Show Activity to pick one.")
            }

            Section {
                Toggle("Volume", isOn: $prefs.hudVolume)
                Toggle("Caps Lock", isOn: $prefs.hudCapsLock)
                Toggle("Brightness", isOn: $prefs.hudBrightness)
                Toggle("Audio device connected (AirPods, speakers…)", isOn: $prefs.hudDevices)
                Toggle("Replace the macOS volume & brightness popup", isOn: $prefs.replaceSystemHUD)
                if prefs.replaceSystemHUD { PermissionNote(permission: .accessibility) }
            } header: {
                Text("HUDs")
            } footer: {
                Note("Shows a sleek slider in the notch when you change volume or brightness with the keys. Automatic brightness changes from the light sensor are ignored. With “Replace” on, the island handles the keys itself so the big macOS popup no longer appears (⌥⇧ + key for fine steps; ⌥ + key still opens Sound/Displays settings).")
            }

            Section {
                Toggle("Show alerts as cards that drop down from the notch", isOn: $prefs.alertCards)
                    .help("New songs, AirPods, charging, notifications, events, timers and downloads get a card with the full text and a button. Hold the pointer on a card to keep it open.")
                Toggle("Show the next activity as a bubble beside the island", isOn: $prefs.activityBubble)
                    .help("When several things are happening (music, a timer, a download…), the next one sits in a small bubble. Click it, or swipe sideways on the notch, to switch.")
                Toggle("Now playing", isOn: $prefs.mediaActivity)
                if prefs.mediaActivity {
                    Toggle("Keep showing when paused", isOn: $prefs.showPausedMedia)
                    Toggle("Show the new song when the track changes", isOn: $prefs.trackChangeAlert)
                }
                Toggle("Timer and Focus countdown", isOn: $prefs.timerActivity)
                Toggle("File shelf badge", isOn: $prefs.shelfBadge)
            } header: {
                Text("Beside the notch")
            }

            Section {
                Toggle("Mouse, keyboard or trackpad battery is low", isOn: $prefs.accessoryAlerts)
                Toggle("Internet connection lost or back", isOn: $prefs.networkAlerts)
                Toggle("A drive or memory card is connected", isOn: $prefs.driveAlerts)
                Toggle("A disk image has an app to install", isOn: $prefs.installOffers)
                    .help("Open one, and the notch offers to put the app in Applications: it replaces an older version, ejects the image and can throw that away.")
                Toggle("Which desktop you’ve switched to", isOn: $prefs.desktopAlerts)
                Toggle("Rain in the next 45 minutes", isOn: $prefs.rainAlerts)
                Toggle("Good morning: weather and today’s first event", isOn: $prefs.morningBrief)
            } header: {
                Text("Good to know")
            } footer: {
                Note("Rain and the morning card use the weather, so they need it switched on under Time & Weather.")
            }

            Section("Battery") {
                Toggle("Charging alert", isOn: $prefs.chargingAlert)
                Toggle("Low battery alert", isOn: $prefs.lowBatteryAlert)
                if prefs.lowBatteryAlert {
                    Stepper("Alert at \(prefs.lowBatteryThreshold)%", value: $prefs.lowBatteryThreshold, in: 5...50, step: 5)
                }
                Picker("Tell me when it’s charged", selection: $prefs.chargeAlert) {
                    Text("Never").tag(0)
                    ForEach([80, 85, 90, 95, 100], id: \.self) { Text($0 == 100 ? "When it’s full" : "At \($0)%").tag($0) }
                }
            }

            Section("Calendar") {
                Toggle("Upcoming event alert", isOn: $prefs.calendarAlerts)
                if prefs.calendarAlerts {
                    Stepper("Alert \(prefs.calendarAlertMinutes) min before", value: $prefs.calendarAlertMinutes, in: 1...30)
                }
            }
        }
    }
}

// MARK: - Widgets & Timer

struct WidgetsPane: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var calendar: CalendarService

    var body: some View {
        Form {
            Section("Calendar & Reminders") {
                LabeledContent("Calendar access") {
                    PermissionButton(permission: .calendars)
                }
                Toggle("Show reminders in Agenda", isOn: $prefs.showReminders)
                if prefs.showReminders {
                    LabeledContent("Reminders access") {
                        PermissionButton(permission: .reminders)
                    }
                }
            }

            Section("Timer presets") {
                Stepper("First: \(prefs.timerPreset1) min", value: $prefs.timerPreset1, in: 1...180)
                Stepper("Second: \(prefs.timerPreset2) min", value: $prefs.timerPreset2, in: 1...180)
                Stepper("Third: \(prefs.timerPreset3) min", value: $prefs.timerPreset3, in: 1...180)
                Picker("Sound", selection: $prefs.timerSound) {
                    ForEach(Preferences.timerSounds, id: \.self) { Text($0).tag($0) }
                }
                .onChange(of: prefs.timerSound) { _, sound in
                    NSSound(named: sound)?.play()
                }
            }

            Section {
                Stepper("Focus: \(prefs.pomodoroFocus) min", value: $prefs.pomodoroFocus, in: 5...120, step: 5)
                Stepper("Short break: \(prefs.pomodoroShortBreak) min", value: $prefs.pomodoroShortBreak, in: 1...30)
                Stepper("Long break: \(prefs.pomodoroLongBreak) min", value: $prefs.pomodoroLongBreak, in: 5...60, step: 5)
                Stepper("Rounds before long break: \(prefs.pomodoroRounds)", value: $prefs.pomodoroRounds, in: 2...8)
            } header: {
                Text("Focus (Pomodoro)")
            } footer: {
                Note("Press Start Focus in the Timer tab. NotchIsland alternates focus and breaks and chimes at each switch.")
            }

            Section {
                Toggle("Hide distracting apps while a focus session runs", isOn: $prefs.focusShield)
                if prefs.focusShield { AppPickerList(apps: $prefs.focusBlocked) }
            } header: {
                Text("Staying focused")
            } footer: {
                Note("Hidden apps keep running; they’re only put out of sight if you open them during a focus round. Eye breaks have a page of their own under Paper & Breaks.")
            }
        }
    }
}

// MARK: - Media

struct MediaPane: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Form {
            Section {
                Picker("Player", selection: $prefs.preferredPlayer) {
                    ForEach(PreferredPlayer.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Any app (Safari, Chrome, Podcasts, TV, VLC…)", isOn: $prefs.systemMedia)
                Toggle("Pause when headphones disconnect", isOn: $prefs.pauseOnUnplug)
            } footer: {
                Note(SystemNowPlaying.isBundled
                     ? "Automatic shows whatever is playing. “Any app” reads the system’s Now Playing through MediaRemote, so websites and other players show up with artwork and controls."
                     : "Automatic shows whichever of Music or Spotify is playing. (This build doesn't include the system-wide Now Playing helper.)")
            }

            Section("Now Playing") {
                Toggle("Progress bar with scrubbing", isOn: $prefs.showProgress)
                Toggle("Album art glow", isOn: $prefs.artworkGlow)
            }

            Section {
                Toggle("Live lyrics under the notch while music plays", isOn: $prefs.closedLyrics)
                Toggle("Title and artist under the notch while music plays", isOn: $prefs.closedTitle)
                Toggle("Show lyrics in Now Playing", isOn: $prefs.showLyrics)
                if prefs.showLyrics {
                    Picker("Layout", selection: $prefs.lyricsStyle) {
                        ForEach(LyricsStyle.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Glow on the current line", isOn: $prefs.lyricsGlow)
                    Toggle("Fill each line as it’s sung", isOn: $prefs.lyricsSweep)
                }
            } header: {
                Text("Lyrics")
            } footer: {
                Note("Synced lyrics come from LRCLIB (lrclib.net), a free community lyrics database. Only the song's title, artist, album and length are sent, when a song starts, while the Now Playing tab is open or live lyrics are on.")
            }

            if ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)) {
                Section {
                    LabeledContent("Seeing two?") {
                        Button("Open Menu Bar Settings") { SystemSettingsLink.openPane("com.apple.ControlCenter-Settings.extension") }
                    }
                } footer: {
                    Note("This version of macOS shows its own Live Activities for Music and Clock in the menu bar. Turn them off there if you only want the island’s.")
                }
            }

            Section {
                LabeledContent("Control Music and Spotify") { PermissionButton(permission: .automation) }
            } footer: {
                Note("NotchIsland asks Music and Spotify for the current track, and reads other apps through the system’s Now Playing. If Music or Spotify don’t show up, allow them under Permissions.")
            }
        }
    }
}

// MARK: - Clipboard

struct ClipboardPane: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var store: ClipboardStore
    @State private var newSnippet = ""
    @State private var newTag = ""

    private func addTag() {
        let tag = newTag.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        guard !tag.isEmpty, !prefs.clipboardTags.contains(tag) else { return }
        prefs.clipboardTags.append(tag)
        newTag = ""
    }

    var body: some View {
        Form {
            Section {
                Toggle("Clipboard tab", isOn: prefs.binding(for: .clipboard))
                Stepper("Keep \(prefs.clipboardLimit) items", value: $prefs.clipboardLimit, in: 10...200, step: 10)
                Toggle("Ignore passwords and secrets", isOn: $prefs.clipboardIgnoreConcealed)
                Toggle("Keep copied images too", isOn: $prefs.clipboardImages)
                Toggle("Take trackers out of copied links", isOn: $prefs.clipboardCleanLinks)
                    .help("Removes what only tells others where you got a link: utm_source, fbclid, si…")
                Toggle("Incognito (pause history)", isOn: $prefs.incognito)
                Toggle("Remember history after quitting", isOn: $prefs.clipboardPersist)
                    .onChange(of: prefs.clipboardPersist) { _, on in
                        if on { store.save() } else { store.deleteSavedHistory() }
                    }
            } header: {
                Text("History")
            } footer: {
                Note("History stays on this Mac. Items copied from password managers are skipped.")
            }

            Section {
                ForEach(prefs.clipboardTags, id: \.self) { tag in
                    HStack {
                        Text("#" + tag)
                        Spacer()
                        RemoveButton(label: "Remove #\(tag)") { prefs.clipboardTags.removeAll { $0 == tag } }
                    }
                }
                HStack {
                    TextField("New tag", text: $newTag)
                        .onSubmit(addTag)
                    Button("Add", action: addTag).disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Tags")
            } footer: {
                Note("Right-click any clipboard item to tag it, star it as a favourite or pin it. Filter by tag, type or app above the list; ⌃⌥V opens a searchable clipboard window.")
            }

            Section {
                Toggle("Paste directly into the app you're using", isOn: $prefs.clipboardPasteDirectly)
                if prefs.clipboardPasteDirectly { PermissionNote(permission: .accessibility) }
            } footer: {
                Note("Otherwise clicking an item just copies it, ready for ⌘V.")
            }

            Section("Snippets") {
                ForEach(Array(prefs.snippets.enumerated()), id: \.offset) { index, snippet in
                    HStack {
                        Text(snippet).lineLimit(2)
                        Spacer()
                        RemoveButton { if prefs.snippets.indices.contains(index) { prefs.snippets.remove(at: index) } }
                    }
                }
                HStack {
                    TextField("New snippet", text: $newSnippet)
                        .onSubmit(addSnippet)
                    Button("Add", action: addSnippet)
                        .disabled(newSnippet.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section {
                Button("Clear History", role: .destructive) { store.clear() }.disabled(store.items.allSatisfy { $0.pinned || $0.isFlagged })
            }
        }
    }

    private func addSnippet() {
        let text = newSnippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        prefs.snippets.append(text)
        newSnippet = ""
    }
}

// MARK: - Shortcuts & Dictation

struct ActionsPane: View {
    let search: SearchPanel
    @ObservedObject var prefs: Preferences
    @ObservedObject var shortcuts: ShortcutsService
    @State private var intelligence: String? = "Checking…"

    var body: some View {
        Form {
            Section {
                Picker("Open Search with", selection: $prefs.searchKey) {
                    ForEach(SearchKey.allCases.filter { $0 == prefs.searchKey || !sameKeys($0.combo, prefs.hotKey.combo) }) { Text($0.title).tag($0) }
                }
                ShortcutNote(combo: prefs.searchKey.combo)
                Toggle("Find files, too", isOn: $prefs.searchFiles)
                Toggle("Find open windows, browser tabs and menu commands, too", isOn: $prefs.searchApps)
                if prefs.searchApps { PermissionNote(permission: .accessibility) }
                LabeledContent("What it has learned") { Button("Forget It All") { search.index.forgetAll() } }
            } header: {
                Text("Search")
            } footer: {
                Note("Finds apps, files, settings, emoji and what you’ve copied, and does things: “tea 4 min timer”, “lunch with Sam tomorrow 1pm”, “18% of 250”, “100 usd in eur”, “define ennui”. ⌘1 to ⌘6 choose where to look; the last lists every command of the app you’re in, with its shortcut. ⌘↩ shows a file in Finder. It learns what you mean by what you choose; that stays on this Mac.")
            }

            Section {
                Toggle("Speak to the island", isOn: $prefs.assistantEnabled)
                if prefs.assistantEnabled {
                    Toggle("Press and hold the notch to speak", isOn: $prefs.holdToSpeak)
                    LabeledContent("Apple Intelligence") {
                        if let problem = intelligence {
                            Text(problem).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                        } else {
                            Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .task { intelligence = await Task.detached { Intelligence.problem }.value }
                    Fold(title: "What you can say") {
                        ForEach(["“Timer ten minutes for the pasta” · “Start a focus session”", "“Remind me to call mum at six” · “Schedule lunch tomorrow at one”",
                                 "“Add milk to my to-dos” · “Take a note…”", "“Next song” · “Volume to 40” · “Stop the music in half an hour”",
                                 "“Open Safari” · “Quit Mail” · “Put this window on the left”", "“Turn on dark mode” · “Turn Wi-Fi off” · “Keep the Mac awake”",
                                 "“Take a screenshot” · “Record the screen” · “Pick a colour”", "“What’s 18% of 240?” · “5 miles in km” · “What time is it in Tokyo?”",
                                 "“Summarise what I copied” · or ask anything"], id: \.self) { Text($0).font(.callout).foregroundStyle(.secondary) }
                    }
                }
            } header: {
                Text("Voice")
            } footer: {
                Note("Hold the notch, or press the waveform in Search, and talk; it stops listening when you do. Your voice is recognised on this Mac when possible. Questions go to Apple’s on-device model, so they need Apple Intelligence.")
            }

            Section {
                if shortcuts.isLoading {
                    ProgressView()
                } else if shortcuts.all.isEmpty {
                    Text("No shortcuts found. Create some in the Shortcuts app.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(shortcuts.all, id: \.self) { name in
                        Toggle(name, isOn: Binding(
                            get: { prefs.pinnedShortcuts.contains(name) },
                            set: { on in
                                prefs.pinnedShortcuts.removeAll { $0 == name }
                                if on { prefs.pinnedShortcuts.append(name) }
                            }
                        ))
                    }
                }
                HStack {
                    DoneButton(title: "Read Them Again") { shortcuts.reload() }
                    Button("Open Shortcuts") { shortcuts.openApp() }
                }
            } header: {
                Text("Pinned shortcuts")
            } footer: {
                Note("Pinned shortcuts appear as buttons in the Shortcuts & Dictation tab. If none are pinned, the first few are shown.")
            }

            Section {
                ForEach([("notchisland://timer?minutes=10&name=Tea", "Start a timer"), ("notchisland://focus", "Start a focus session"),
                         ("notchisland://open?tab=agenda", "Open a tab"), ("notchisland://show?text=Hello", "Show a message"),
                         ("notchisland://playpause", "Play or pause"), ("notchisland://markup", "Mark up the last screenshot")], id: \.0) { link, what in
                    LabeledContent(what) {
                        HStack {
                            Text(link).font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(link, forType: .string)
                            } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless)
                            .hint("Copy")
                        }
                    }
                }
            } header: {
                Text("Control the island from the Shortcuts app")
            } footer: {
                Note("Add an “Open URLs” action with one of these links to any shortcut or automation.")
            }

            Section {
                Picker("Turn Focus on with", selection: $prefs.focusOnShortcut) {
                    Text("Not set").tag("")
                    ForEach(shortcuts.all, id: \.self) { Text($0).tag($0) }
                }
                Picker("Turn Focus off with", selection: $prefs.focusOffShortcut) {
                    Text("Not set").tag("")
                    ForEach(shortcuts.all, id: \.self) { Text($0).tag($0) }
                }
            } header: {
                Text("Focus")
            } footer: {
                Note("macOS only lets apps switch Focus through Shortcuts. In the Shortcuts app, make two shortcuts with the “Set Focus” action (one turning it on, one off), then choose them here. The moon button in Controls runs them.")
            }

            Section {
                Toggle("Copy the text when I stop", isOn: $prefs.dictationAutoCopy)
                Toggle("Process speech on this Mac when possible", isOn: $prefs.dictationOnDevice)
                LabeledContent("Microphone") { PermissionButton(permission: .microphone) }
                LabeledContent("Speech recognition") { PermissionButton(permission: .speech) }
            } header: {
                Text("Dictation")
            }
        }
        .onAppear { shortcuts.loadIfNeeded() }
    }
}

/// A list of apps with a button to add more.
struct AppPickerList: View {
    @Binding var apps: [String]

    var body: some View {
        ForEach(apps, id: \.self) { id in
            HStack {
                AppIcon(bundleID: id).frame(width: 18, height: 18)
                Text(SystemNowPlaying.appName(for: id))
                Spacer()
                RemoveButton { apps.removeAll { $0 == id } }
            }
        }
        Button("Add App…") {
            let panel = NSOpenPanel()
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
            panel.allowsMultipleSelection = true
            guard panel.isAnswered() else { return }
            for url in panel.urls {
                if let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id), id != Bundle.main.bundleIdentifier { apps.append(id) }
            }
        }
    }
}

// MARK: - Battery & Performance

struct PerformancePane: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var power: PowerManager

    var body: some View {
        Form {
            Section {
                Picker("Animate the music visualizer", selection: $prefs.visualizerAnimation) {
                    ForEach(VisualizerAnimation.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Reduce effects in Low Power Mode", isOn: $prefs.lowPowerReduce)
                LabeledContent("Low Power Mode", value: power.isLowPowerMode ? "On" : "Off")
            } header: {
                Text("Animations")
            } footer: {
                Note("NotchIsland is idle whenever nothing on it changes. The visualizer, rainbow glow and spinning art are what keep moving, so these settings have the biggest effect on battery.")
            }

            Section("System stats") {
                SliderRow(title: "Update every", value: $prefs.statsInterval, range: 1...5) { String(format: "%.0fs", $0) }
            }

            Section("How NotchIsland saves power") {
                Group {
                    Label("Reacts to mouse movement instead of constantly checking the cursor", systemImage: "cursorarrow.motionlines")
                    Label("Music and Spotify tell NotchIsland when songs change; nothing is polled", systemImage: "music.note")
                    Label("Volume, output device and battery changes come straight from macOS", systemImage: "bolt.horizontal")
                    Label("Camera, system stats and Shortcuts run only while their tab is open", systemImage: "eye")
                    Label("Background checks pause while the screen is asleep or locked", systemImage: "moon.zzz")
                    Label("Timers use tolerance so macOS can group wake-ups", systemImage: "timer")
                }
                .labelStyle(ListLabel())
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - About

struct AboutPane: View {
    @ObservedObject var updater: Updater
    @ObservedObject var prefs: Preferences
    @State private var updateSource = Updater.repository
    @State private var isWrong = false

    private func saveSource() {
        let pasted = updateSource.trimmingCharacters(in: .whitespacesAndNewlines)
        isWrong = !pasted.isEmpty && UpdateRules.source(from: pasted) == nil
        guard !isWrong else { return }
        Updater.repository = pasted
        updateSource = Updater.repository
        if !updateSource.isEmpty { updater.check(userInitiated: true) }
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    AppIcon(path: Bundle.main.bundlePath, points: 128).frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("NotchIsland").font(.system(size: 22, weight: .bold, design: .rounded))
                        Text(Updater.shown).foregroundStyle(.secondary).textSelection(.enabled)
                        HStack(spacing: 14) {
                            if let page = URL(string: "https://github.com/" + Updater.repository), !Updater.repository.isEmpty { Link("Releases", destination: page) }
                            Button("Licences") { if let file = Bundle.main.url(forResource: "Licences", withExtension: "txt") { Front.open(file) } }.buttonStyle(.link)
                        }
                        .font(.callout)
                    }
                }
                .padding(.vertical, 6)
            }

            Section {
                Toggle("Check for updates automatically", isOn: $prefs.autoCheckUpdates)
                LabeledContent("Status") {
                    HStack {
                        Text(statusText).foregroundStyle(.secondary)
                        if updater.status == .downloading || updater.status == .installing {
                            UpdateBar(progress: updater.progress)
                        } else if case .available = updater.status {
                            Button("Install & Relaunch") { updater.install() }
                                .buttonStyle(.borderedProminent)
                        } else {
                            Button("Check Now") { updater.check(userInitiated: true) }
                                .disabled(updater.status.isBusy)
                        }
                    }
                }
                if case .available = updater.status, !updater.latestNotes.isEmpty {
                    Text(Self.highlights(updater.latestNotes)).font(.callout).foregroundStyle(.secondary).lineLimit(14)
                }
            } header: {
                Text("Updates")
            } footer: {
                Note("Installing takes a few seconds: NotchIsland starts again by itself, and your settings and permissions stay.")
            }

            Section {
                Fold(title: "Update source") {
                    TextField("Download link", text: $updateSource, prompt: Text("github.com/…")).onSubmit(saveSource)
                    Button("Save", action: saveSource).disabled(updateSource == Updater.repository)
                    Text(isWrong ? "That isn’t a link to GitHub." : "The link you downloaded NotchIsland from. Check Now finds it by itself while the disk image is still in Downloads. Empty, NotchIsland doesn’t look for updates. (A private repository needs a token: see Code & AI.)")
                        .font(.callout).foregroundStyle(isWrong ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                }
            }

            Section("Tips") {
                Group {
                    Label("Point at the notch to open the island; hold it and speak to ask for something.", systemImage: "cursorarrow.motionlines")
                    Label("Swipe with two fingers to change tabs; drag files onto the notch to shelve them.", systemImage: "hand.draw")
                    Label("Hold ⌘ to reach menu bar items underneath the island.", systemImage: "command")
                }
                .labelStyle(ListLabel())
                .foregroundStyle(.secondary)
            }
        }
        // (It may just have found out where to look.)
        .onReceive(updater.$status.dropFirst()) { _ in if updateSource.isEmpty { updateSource = Updater.repository } }
    }

    /// What's new, without the installation steps that come first on the download page.
    private static func highlights(_ notes: String) -> AttributedString {
        let start = notes.range(of: "## New in")?.lowerBound ?? notes.startIndex
        let text = notes[start...].replacingOccurrences(of: "## ", with: "").replacingOccurrences(of: "\n- ", with: "\n• ")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    private var statusText: String {
        switch updater.status {
        case .idle: return "Not checked yet"
        case .checking: return "Checking…"
        case .upToDate: return "You're up to date"
        case .available(let version): return "Version \(version) is available"
        case .downloading: return "Downloading…"
        case .installing: return "Installing…"
        case .failed(let message): return message
        }
    }
}

/// How far an update is.
private struct UpdateBar: View {
    @ObservedObject var progress: Installer.Progress
    var body: some View { ProgressView(value: progress.part).frame(width: 120) }
}

/// Takes a row out of a list. The same in every list, and quiet until you go to it.
struct RemoveButton: View {
    var label = "Remove"
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle.fill").foregroundStyle(hovering && isEnabled ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
        .hint(label)
    }
}

/// A button for something you can't watch happen: it says so for a moment when it's done.
struct DoneButton: View {
    let title: String
    var done = "Done"
    /// Whether it went well.
    var worked: () -> Bool = { true }
    let action: () -> Void
    @State private var isDone = false

    var body: some View {
        Button {
            action()
            guard worked() else { return }
            isDone = true
            Task { try? await Task.sleep(for: .seconds(1.6)); isDone = false }
        } label: {
            ZStack {
                Text(title).opacity(isDone ? 0 : 1)
                Label(done, systemImage: "checkmark").opacity(isDone ? 1 : 0)
            }
            .animation(.easeOut(duration: 0.15), value: isDone)
        }
        .accessibilityLabel(isDone ? done : title)
    }
}

/// A line in a form that opens to show more. All of it can be clicked, not only the arrow.
struct Fold<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    @State private var isOpen = false

    var body: some View {
        Button { withAnimation(.easeOut(duration: 0.2)) { isOpen.toggle() } } label: {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? "Open" : "Closed")
        if isOpen { content() }
    }
}

/// What stands under a group of settings. (Before macOS 26, forms push it to the right, ragged lines and all.)
/// Says so when something else listens for the same shortcut. Nothing at all when it's fine.
struct ShortcutNote: View {
    let combo: (key: UInt32, modifiers: UInt32)?
    @ObservedObject private var troubles = HotKeyManager.Troubles.shared

    var body: some View {
        if let note = troubles.note(combo) {
            Label { Text(note).foregroundStyle(.secondary) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

func sameKeys(_ a: (key: UInt32, modifiers: UInt32)?, _ b: (key: UInt32, modifiers: UInt32)?) -> Bool {
    guard let a, let b else { return false }
    return a.key == b.key && a.modifiers == b.modifiers
}

struct Note: View {
    private let text: Text

    init(_ words: LocalizedStringKey) { text = Text(words) }
    @_disfavoredOverload init(_ words: String) { text = Text(words) }

    var body: some View { text.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
}
