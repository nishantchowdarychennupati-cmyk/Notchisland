import SwiftUI
import UniformTypeIdentifiers

/// Your apps, one click away: favourites that swell under the pointer like the Dock, all of them by name, and the menu bar
/// icons the notch has no room for. Drop a file on an app to open it there.
struct AppsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject private var shelf: AppShelf
    @ObservedObject private var bar: MenuBarReader
    @ObservedObject private var permissions = PermissionCenter.shared
    @Environment(\.isRehearsal) private var isRehearsal

    enum Page: String { case favourites, all, menuBar }

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        shelf = model.apps
        bar = model.apps.bar
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SideMenu(entries: [.init(item: Page.favourites, name: "Favourites", symbol: "star.fill"), .init(item: .all, name: "All Apps", symbol: "square.grid.3x3.fill"),
                               .init(item: .menuBar, name: "Menu Bar", symbol: "menubar.rectangle")], selection: $shelf.page)
                .staggerIn(0)
            Group {
                switch shelf.page {
                case .favourites: favourites
                case .all: everything
                case .menuBar: menuBar
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            .staggerIn(1)
        }
        .onAppear { if !isRehearsal { shelf.refresh() } }
    }

    private var favourites: some View {
        GeometryReader { geo in
            let apps = shelf.favourites, rows = apps.count > 9 ? 2 : 1
            let perRow = max(rows == 2 ? Int((Double(apps.count) / 2).rounded(.up)) : apps.count, 1)
            let side = min(rows == 1 ? 74 : 52, (geo.size.width - 24) / CGFloat(perRow) - 12, (geo.size.height - 20) / CGFloat(rows) - (rows == 1 ? 34 : 12))
            VStack(spacing: rows == 1 ? 0 : 4) {
                ForEach(0..<rows, id: \.self) { row in
                    MagnifyingRow(apps: Array(apps.dropFirst(row * perRow).prefix(perRow)), side: side, showsNames: rows == 1, shelf: shelf) { launch($0) }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .islandCard()
    }

    private var everything: some View {
        // Down, then right, two lines at a time: it moves sideways like everything else in here.
        SideScroller(spacing: 0) {
            LazyHGrid(rows: Array(repeating: GridItem(.fixed(64), spacing: 4), count: 2), spacing: 0) {
                ForEach(shelf.all) { app in
                    AppCell(app: app, side: 38, isRunning: shelf.running.contains(app.path), shelf: shelf) { launch(app) }.frame(width: 80)
                }
            }
            .padding(.horizontal, 6)
        }
        .overlay { if shelf.all.isEmpty { ProgressView().controlSize(.small) } }
        .islandCard()
    }

    @ViewBuilder private var menuBar: some View {
        if permissions.state(.accessibility) != .allowed {
            PermissionPrompt(symbol: "menubar.rectangle", title: "Icons the notch hides", message: "macOS leaves out menu bar icons that don’t fit beside the notch. Allow Accessibility and they’re all here.",
                             buttonTitle: "Allow Access") { permissions.ask(.accessibility) }
        } else if bar.items.isEmpty {
            EmptyHint(symbol: "menubar.rectangle", text: bar.isRead ? "No other app has an icon in the menu bar" : "Looking…").islandCard()
        } else {
            SideScroller(spacing: 0) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(64), spacing: 4), count: 2), spacing: 0) {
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
                                Text(item.title.isEmpty ? item.app : item.title).font(.system(size: 11, weight: .medium)).lineLimit(1).foregroundStyle(.white.opacity(0.8))
                            }
                            .frame(width: 84, height: 62)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TileStyle())
                        .help(item.title.isEmpty ? item.app : "\(item.app): \(item.title)" + (item.isHidden ? " (hidden by the notch)" : ""))
                        .accessibilityLabel(item.title.isEmpty ? item.app : "\(item.app), \(item.title)")
                    }
                }
                .padding(.horizontal, 6)
            }
            .islandCard()
        }
    }

    private func launch(_ app: AppShelf.Entry) {
        shelf.launch(app)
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
    let bar = MenuBarReader()
    private let prefs: Preferences
    private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
        page = UserDefaults.standard.string(forKey: "appsPage").flatMap { AppsView.Page(rawValue: $0) } ?? .favourites
        let centre = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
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
        let now = Set(NSWorkspace.shared.runningApplications.compactMap { $0.activationPolicy == .regular ? $0.bundleURL?.path : nil })
        if running != now { running = now }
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

    /// Dragged to another place in the row.
    func move(_ path: String, before other: String) {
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

    func open(_ files: [URL], with app: Entry) { NSWorkspace.shared.open(files, withApplicationAt: app.url, configuration: NSWorkspace.OpenConfiguration()) }
}

/// A row of icons that swell as the pointer comes near, like the Dock.
private struct MagnifyingRow: View {
    let apps: [AppShelf.Entry]
    let side: CGFloat
    let showsNames: Bool
    @ObservedObject var shelf: AppShelf
    let onLaunch: (AppShelf.Entry) -> Void
    @State private var pointer: CGFloat?

    var body: some View {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, step = side + 12
        HStack(spacing: 0) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { i, app in
                let distance = pointer.map { abs((CGFloat(i) + 0.5) * step - $0) / step } ?? 9
                // A bell: the one under the pointer most, its neighbours a little, the rest not at all.
                let swell = still ? 0 : exp(-distance * distance / 1.1) * 0.2
                AppCell(app: app, side: side, isRunning: shelf.running.contains(app.path), shelf: shelf, showsName: showsNames) { onLaunch(app) }
                    // (Only its size changes as the pointer passes, not what's in it.)
                    .equatable()
                    .scaleEffect(1 + swell, anchor: .bottom)
                    .zIndex(swell)
                    .frame(width: step)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let point) = phase {
                // It follows the pointer closely, but the first swelling and the last settling are soft.
                withAnimation(pointer == nil ? .spring(response: 0.26, dampingFraction: 0.86) : .interactiveSpring(response: 0.1, dampingFraction: 0.9)) { pointer = point.x }
            } else { withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { pointer = nil } }
        }
    }
}

private struct AppCell: View, Equatable {
    static func == (a: AppCell, b: AppCell) -> Bool { a.app == b.app && a.side == b.side && a.isRunning == b.isRunning && a.showsName == b.showsName }

    let app: AppShelf.Entry
    let side: CGFloat
    let isRunning: Bool
    @ObservedObject var shelf: AppShelf
    var showsName = true
    let action: () -> Void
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
                if showsName { Text(app.name).font(.system(size: 11, weight: .medium)).lineLimit(1).foregroundStyle(.white.opacity(0.82)).frame(maxWidth: side + 24) }
            }
            .padding(4)
            .background { if isTarget { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.5)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .help(showsName ? "" : app.name)
        .onDrag { FileDrag.outgoing = true; return NSItemProvider(contentsOf: app.url) ?? NSItemProvider() }
        // A file opens in it; an app takes the place in front of it.
        .onDrop(of: [.fileURL], isTargeted: $isTarget) { providers in
            Task { @MainActor in
                var files: [URL] = []
                for provider in providers { if let url = await Self.file(provider) { files.append(url) } }
                if files.count == 1, files[0].pathExtension == "app" { shelf.move(files[0].path, before: app.path) } else if !files.isEmpty { shelf.open(files, with: app) }
            }
            return true
        }
        .contextMenu {
            Button("Open", action: action)
            Button(shelf.isFavourite(app) ? "Remove from Favourites" : "Add to Favourites") { shelf.setFavourite(app, !shelf.isFavourite(app)) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            if isRunning {
                Divider()
                Button("Hide") { NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == app.path }.forEach { $0.hide() } }
                Button("Quit") { SearchIndex.quit(app.url) }
            }
        }
        .accessibilityLabel(app.name + (isRunning ? ", open" : ""))
        .animation(.easeOut(duration: 0.15), value: isTarget)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isRunning)
    }

    private static func file(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
        }
    }
}
