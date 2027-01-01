import SwiftUI
import UniformTypeIdentifiers

/// Your apps, one click away: favourites that swell under the pointer like the Dock, all of them by name, and the menu bar
/// icons the notch has no room for. Drop a file on an app to open it there.
struct AppsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject private var shelf: AppShelf
    @ObservedObject private var remover: Uninstaller
    @ObservedObject private var bar: MenuBarReader
    @ObservedObject private var permissions = PermissionCenter.shared
    @Environment(\.isRehearsal) private var isRehearsal

    enum Page: String { case favourites, all, open, menuBar }

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        shelf = model.apps
        remover = model.apps.remover
        bar = model.apps.bar
    }

    var body: some View {
        ZStack {
            if let target = remover.target { UninstallView(remover: remover, target: target).transition(.blurReplace) } else { pages.transition(.blurReplace) }
        }
        .onAppear {
            guard !isRehearsal else { return }
            remover.expire()
            shelf.refresh()
        }
    }

    private var pages: some View {
        HStack(alignment: .top, spacing: 14) {
            SideMenu(entries: [.init(item: Page.favourites, name: "Favourites", symbol: "star.fill"), .init(item: .all, name: "All Apps", symbol: "square.grid.3x3.fill"),
                               .init(item: .open, name: "Open", symbol: "macwindow.on.rectangle"), .init(item: .menuBar, name: "Menu Bar", symbol: "menubar.rectangle")], selection: $shelf.page)
                .staggerIn(0)
            Group {
                switch shelf.page {
                case .favourites: favourites
                case .all: everything
                case .open: OpenAppsPage(shelf: shelf) { app in shelf.activate(app); leave() }
                case .menuBar: menuBar
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            .staggerIn(1)
        }
    }

    private var favourites: some View {
        GeometryReader { geo in
            let apps = shelf.favourites, rows = apps.count > 9 ? 2 : 1
            let perRow = max(rows == 2 ? Int((Double(apps.count) / 2).rounded(.up)) : apps.count, 1)
            let side = max(min(rows == 1 ? 74 : 52, (geo.size.width - 24) / CGFloat(perRow) - 12, (geo.size.height - 20) / CGFloat(rows) - (rows == 1 ? 34 : 12)), 8)
            // A few of them move apart as far as there's room, so their names can be read in full.
            let step = rows == 1 ? max(min((geo.size.width - 24) / CGFloat(perRow), side + 46), side + 12) : side + 12
            let isHigh = rows == 1 && apps.contains { AppName.lines($0.name, in: step - 4) != $0.name }
            VStack(spacing: rows == 1 ? 0 : 4) {
                ForEach(0..<rows, id: \.self) { row in
                    MagnifyingRow(apps: Array(apps.dropFirst(row * perRow).prefix(perRow)), side: side, step: step, showsNames: rows == 1, isHigh: isHigh, shelf: shelf) { launch($0) } onFiles: { open($1, with: $0) }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            // (Let go of beside an icon, it stays where it has moved to.)
            .onDrop(of: shelf.carried == nil ? [] : [.fileURL], delegate: AppLanding(shelf: shelf))
        }
        .islandCard()
    }

    private var everything: some View {
        grid { column in
            ForEach(shelf.all) { app in
                AppCell(app: app, side: 38, isRunning: shelf.running.contains(app.path), shelf: shelf) { launch(app) } onFiles: { open($0, with: app) }
                    .frame(width: column)
            }
        }
        .overlay { if shelf.all.isEmpty { ProgressView().controlSize(.small) } }
    }

    /// Down, then right: it moves sideways like everything else in here. In as many whole columns as fit, so no app is cut off
    /// at the end of the first page, and in two lines, or more where the island is high enough.
    private func grid<Cells: View>(@ViewBuilder _ cells: @escaping (_ column: CGFloat) -> Cells) -> some View {
        GeometryReader { geo in
            let room = max(geo.size.width - 12, 60)
            let lines = min(max(Int((geo.size.height - 4) / 68), 2), 4)
            SideScroller(spacing: 0) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(64), spacing: 4), count: lines), spacing: 0) {
                    cells(room / max((room / 92).rounded(), 1))
                }
                .padding(.horizontal, 6)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .islandCard()
    }

    @ViewBuilder private var menuBar: some View {
        if permissions.state(.accessibility) != .allowed {
            PermissionPrompt(symbol: "menubar.rectangle", title: "Icons the notch hides", message: "Not every icon in the menu bar fits beside the notch.\nWith your permission they’re all here.",
                             buttonTitle: "Allow…", isWaiting: permissions.waiting.contains(.accessibility)) { permissions.ask(.accessibility) }
        } else if bar.items.isEmpty {
            EmptyHint(symbol: "menubar.rectangle", text: bar.isRead ? "No other app has an icon in the menu bar" : "Looking…").islandCard()
        } else {
            grid { column in
                ForEach(bar.items) { item in
                    Button {
                        // The menu opens where the icon is (or would be), so the island gets out of its way first.
                        model.close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { bar.press(item) }
                    } label: {
                        VStack(spacing: 5) {
                            AppIcon(path: item.path).frame(width: 34, height: 34)
                                .overlay(alignment: .topTrailing) {
                                    if item.isHidden { Image(systemName: "eye.slash.fill").font(.system(size: 8, weight: .bold)).padding(3).background(Circle().fill(Color.orange)).offset(x: 5, y: -4) }
                                }
                            AppName(name: item.title.isEmpty ? item.app : item.title).padding(.horizontal, 4)
                        }
                        .frame(width: column, height: 62)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TileStyle())
                    .help(item.title.isEmpty ? item.app : "\(item.app): \(item.title)" + (item.isFolded ? " (behind « in the menu bar)" : item.isHidden ? " (hidden by the notch)" : ""))
                    .accessibilityLabel(item.title.isEmpty ? item.app : "\(item.app), \(item.title)")
                }
            }
        }
    }

    private func open(_ files: [URL], with app: AppShelf.Entry) {
        shelf.open(files, with: app)
        leave()
    }

    private func launch(_ app: AppShelf.Entry) {
        shelf.launch(app)
        leave()
    }

    private func leave() {
        // (Pinned open: you'll want the next one, too.)
        if !model.isPinned { DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { model.close() } }
    }
}

/// What the Apps module knows: your favourites, everything that's installed, and what's running.
final class AppShelf: ObservableObject {
    struct Entry: Identifiable, Equatable {
        let name: String
        let path: String
        var id: String { path }
        var url: URL { URL(fileURLWithPath: path) }
    }

    @Published var page: AppsView.Page { didSet { UserDefaults.standard.set(page.rawValue, forKey: "appsPage"); if page == .menuBar { bar.read() } } }
    @Published private(set) var favourites: [Entry] = []
    @Published private(set) var all: [Entry] = []
    @Published private(set) var running = Set<String>()
    /// It hops once when you open it.
    @Published private(set) var launched: (path: String, count: Int) = ("", 0)
    /// The app you're dragging.
    @Published var carried: String?
    var onUninstall: ((URL) -> Void)?
    let bar = MenuBarReader()
    let remover = Uninstaller()

    /// An app that's open.
    struct Open: Identifiable, Equatable {
        let pid: pid_t
        let name: String
        let path: String
        let isHidden: Bool
        /// Finder is always there.
        let canQuit: Bool
        var id: pid_t { pid }
    }
    @Published private(set) var open: [Open] = []
    /// Asked to quit, and not gone yet.
    @Published private(set) var leaving = Set<pid_t>()
    private let prefs: Preferences
    private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
        page = UserDefaults.standard.string(forKey: "appsPage").flatMap { AppsView.Page(rawValue: $0) } ?? .favourites
        let centre = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observers.append(centre.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in if self?.isVisible == true { self?.lookRunning() } })
        }
    }

    var isVisible = false { didSet { if isVisible, !oldValue { refresh() } } }

    func refresh() {
        lookRunning()
        AppCatalogue.shared.all { [weak self] apps in
            guard let self else { return }
            let list = apps.map { Entry(name: $0.shown, path: $0.url.path) }
            if all != list { all = list }
            arrange()
        }
        if page == .menuBar { bar.read() }
    }

    private func lookRunning() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isTerminated }, now = Set(apps.compactMap { $0.bundleURL?.path })
        if running != now { running = now }
        let list = apps.filter { $0 != .current }.compactMap { app in
            app.bundleURL.map { Open(pid: app.processIdentifier, name: app.localizedName ?? $0.deletingPathExtension().lastPathComponent, path: $0.path, isHidden: app.isHidden, canQuit: app.bundleIdentifier != "com.apple.finder") }
        }
        if open != list { open = list }
        leaving.formIntersection(list.map(\.pid))
    }

    func activate(_ app: Open) {
        guard let one = NSRunningApplication(processIdentifier: app.pid) else { return }
        // (Opening it again brings a window back as well, if it has none: as a click in the Dock does.)
        if one.isHidden { one.unhide() }
        SearchIndex.launch(URL(fileURLWithPath: app.path))
    }

    func quit(_ app: Open, byForce: Bool = false) {
        guard let one = NSRunningApplication(processIdentifier: app.pid) else { return }
        leaving.insert(app.pid)
        if byForce { one.forceTerminate() } else { one.terminate() }
        // (Still there: it has a question for you, or didn't want to.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            leaving.remove(app.pid)
            lookRunning()
        }
    }

    func hideAll() { NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current }.forEach { $0.hide() } }

    /// It's gone: so it's no favourite any more, and no longer in the lists.
    func forget(_ url: URL) {
        if prefs.pinnedApps.contains(url.path) { prefs.pinnedApps.removeAll { $0 == url.path } }
        refresh()
    }

    /// Yours, or what's in the Dock until you've chosen.
    private func arrange() {
        let known = Dictionary(all.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        let paths = prefs.ownApps.isEmpty ? ["/System/Library/CoreServices/Finder.app"] + SearchIndex.dock() : prefs.ownApps
        let list = paths.filter { seen.insert($0).inserted }.compactMap { path in known[path] ?? (FileManager.default.fileExists(atPath: path) ? Entry(name: ((path as NSString).lastPathComponent as NSString).deletingPathExtension, path: path) : nil) }
        let few = Array(list.prefix(24))
        if favourites != few { favourites = few }
    }

    func isFavourite(_ app: Entry) -> Bool { favourites.contains(app) }

    func setFavourite(_ app: Entry, _ on: Bool) {
        var list = favourites.map(\.path)
        list.removeAll { $0 == app.path }
        if on { list.append(app.path) }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            prefs.pinnedApps = list
            arrange()
        }
    }

    /// Dragged to the place another one has: the rest close the gap and make room.
    func move(_ path: String, to other: String) {
        var list = favourites.map(\.path)
        guard path != other, let to = list.firstIndex(of: other) else { return }
        let from = list.firstIndex(of: path)
        if let from { list.remove(at: from) }
        list.insert(path, at: from.map { $0 < to ? min(to, list.count) : to } ?? to)
        guard list != favourites.map(\.path) else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            prefs.pinnedApps = list
            arrange()
        }
    }

    func launch(_ app: Entry) {
        launched = (app.path, launched.count + 1)
        SearchIndex.launch(app.url)
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now) }
    }

    func open(_ files: [URL], with app: Entry) {
        launched = (app.path, launched.count + 1)
        NSWorkspace.shared.open(files, withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration())
    }
}

/// A row of icons that swell as the pointer comes near, like the Dock.
private struct MagnifyingRow: View {
    let apps: [AppShelf.Entry]
    let side: CGFloat
    /// From one icon to the next.
    let step: CGFloat
    let showsNames: Bool
    /// There's a name in two lines among them: then all are as high as that one.
    let isHigh: Bool
    @ObservedObject var shelf: AppShelf
    let onLaunch: (AppShelf.Entry) -> Void
    let onFiles: (AppShelf.Entry, [URL]) -> Void
    @State private var pointer: CGFloat?

    var body: some View {
        // (Nothing swells while one is being carried: they're making room for it.)
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || shelf.carried != nil
        // Two lines of a name need 28 points (with less, macOS writes them smaller), and 13 are above, between and below. They
        // swell up from under the first line, all alike.
        let high = side + 42, ground = isHigh ? UnitPoint(x: 0.5, y: (side + 26) / high) : .bottom
        HStack(spacing: 0) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                let distance = pointer.map { abs((CGFloat(i) + 0.5) * step - $0) / step } ?? 9
                // A bell: the one under the pointer most, its neighbours a little, the rest not at all.
                let swell = still ? 0 : exp(-distance * distance / 1.1) * 0.2
                AppCell(app: app, side: side, isRunning: shelf.running.contains(app.path), shelf: shelf, showsName: showsNames, nameWidth: step - 4, isCarried: shelf.carried == app.path) { onLaunch(app) } onFiles: { onFiles(app, $0) }
                    // (Only its size changes as the pointer passes, not what's in it.)
                    .equatable()
                    .frame(height: isHigh ? high : nil, alignment: .top)
                    .scaleEffect(1 + swell, anchor: ground)
                    .zIndex(swell)
                    .frame(width: step)
            }
        }
        // (What swells needs its room above.)
        .padding(.top, isHigh ? 7 : 0)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let point) = phase {
                // It follows the pointer closely, but the first swelling and the last settling are soft.
                withAnimation(pointer == nil ? .spring(response: 0.26, dampingFraction: 0.86) : .interactiveSpring(response: 0.1, dampingFraction: 0.9)) { pointer = point.x }
            } else { withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { pointer = nil } }
        }
    }
}

/// The name under an app's icon. Nearly every one can be read in full: a long one takes two lines where there's room for
/// them, and elsewhere it's written a little smaller.
struct AppName: View {
    let name: String
    /// How wide it may be, where there's room for a second line.
    var width: CGFloat?

    var body: some View {
        let words = width.map { Self.lines(name, in: $0) } ?? name
        Text(words).font(.system(size: 11, weight: .medium)).lineLimit(words == name ? 1 : 2).multilineTextAlignment(.center)
            .minimumScaleFactor(0.75).allowsTightening(true).foregroundStyle(.white.opacity(0.82))
    }

    /// (With a little room to its neighbours, or two names side by side read like one.)
    static func lines(_ name: String, in width: CGFloat) -> String {
        let font = NSFont.systemFont(ofSize: 11, weight: .medium), wide = { (words: String) in (words as NSString).size(withAttributes: [.font: font]).width }
        return wide(name) <= width - 4 ? name : NameLines.split(name, width: wide)
    }
}

private struct AppCell: View, Equatable {
    static func == (a: AppCell, b: AppCell) -> Bool { a.app == b.app && a.side == b.side && a.isRunning == b.isRunning && a.showsName == b.showsName && a.nameWidth == b.nameWidth && a.isCarried == b.isCarried }

    let app: AppShelf.Entry
    let side: CGFloat
    let isRunning: Bool
    @ObservedObject var shelf: AppShelf
    var showsName = true
    /// (See AppName.)
    var nameWidth: CGFloat?
    var isCarried = false
    let action: () -> Void
    let onFiles: ([URL]) -> Void
    @State private var isTarget = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                AppIcon(path: app.path)
                    .frame(width: side, height: side)
                    .keyframeAnimator(initialValue: CGFloat(0), trigger: shelf.launched.path == app.path ? shelf.launched.count : 0) { icon, lift in icon.offset(y: lift) } keyframes: { _ in
                        SpringKeyframe(-side * 0.2, duration: 0.16, spring: .snappy)
                        SpringKeyframe(0, duration: 0.3, spring: .smooth)
                    }
                    .overlay(alignment: .bottom) { if isRunning { Circle().fill(.white.opacity(0.9)).frame(width: 3.5, height: 3.5).offset(y: 5).transition(.scale) } }
                if showsName { AppName(name: app.name, width: nameWidth) }
            }
            // (Names need the room between them.)
            .padding(.horizontal, 2).padding(.vertical, 4)
            .background { if isTarget { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.5)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(app.name)
        .opacity(isCarried ? 0.3 : 1)
        .onDrag {
            FileDrag.outgoing = true
            withAnimation(Motion.quick) { shelf.carried = app.path }
            return NSItemProvider(object: app.url as NSURL)
        }
        .onDrop(of: [.fileURL], delegate: AppDrop(app: app, shelf: shelf, isTarget: $isTarget, onFiles: onFiles))
        .contextMenu {
            Button("Open", action: action)
            Button(shelf.isFavourite(app) ? "Remove from Favourites" : "Add to Favourites") { shelf.setFavourite(app, !shelf.isFavourite(app)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            if !app.path.hasPrefix("/System/") { Button("Uninstall…") { shelf.onUninstall?(app.url) } }
            if isRunning {
                Divider()
                Button("Hide") { NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == app.path }.forEach { $0.hide() } }
                Button("Quit") { SearchIndex.quit(app.url) }
            }
        }
        .accessibilityLabel(app.name + (isRunning ? ", open" : ""))
        .animation(.easeOut(duration: 0.15), value: isTarget)
        .animation(.easeOut(duration: 0.2), value: isCarried)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isRunning)
    }
}

/// A file dropped on an app opens in it. An app that's carried over another takes its place there and then, as in the Dock.
private struct AppDrop: DropDelegate {
    let app: AppShelf.Entry
    let shelf: AppShelf
    @Binding var isTarget: Bool
    let onFiles: ([URL]) -> Void

    func dropEntered(info: DropInfo) {
        guard let carried = shelf.carried else { isTarget = true; return }
        if shelf.page == .favourites { shelf.move(carried, to: app.path) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: shelf.carried == nil ? .copy : .move) }
    func dropExited(info: DropInfo) { isTarget = false }

    func performDrop(info: DropInfo) -> Bool {
        isTarget = false
        guard shelf.carried == nil else { shelf.carried = nil; return true }
        let providers = info.itemProviders(for: [.fileURL])
        Task { @MainActor in
            var files: [URL] = []
            for provider in providers { if let url = await Self.file(provider) { files.append(url) } }
            // An app from somewhere else becomes a favourite here.
            if files.count == 1, files[0].pathExtension == "app" { if shelf.page == .favourites { shelf.move(files[0].path, to: app.path) } } else if !files.isEmpty { onFiles(files) }
        }
        return true
    }

    private static func file(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
        }
    }
}

private struct AppLanding: DropDelegate {
    let shelf: AppShelf
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { shelf.carried = nil; return true }
}
