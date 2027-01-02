import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// Started by hand instead of as a SwiftUI app: that has to have a scene, and macOS sometimes showed the empty
/// Settings window that stood in for one.
@main
enum NotchIslandApp {
    private static let delegate = AppDelegate()

    static func main() {
        // "NotchIsland convert jpg photo.heic": no island, only the work.
        if ConvertCommand.runs(CommandLine.arguments) { return }
        let app = NSApplication.shared
        app.delegate = delegate
        app.mainMenu = menu(app)
        app.run()
    }

    /// Seen while Settings or a window is open; it's also what makes copying, pasting and closing work there.
    private static func menu(_ app: NSApplication) -> NSMenu {
        let bar = NSMenu()
        @discardableResult func add(_ title: String, to menu: NSMenu? = nil, _ items: [NSMenuItem]) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""), own = NSMenu(title: title)
            items.forEach(own.addItem)
            item.submenu = own
            (menu ?? bar).addItem(item)
            return own
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", _ target: AnyObject? = nil, with keys: NSEvent.ModifierFlags = []) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            item.keyEquivalentModifierMask = keys.union(.command)
            return item
        }
        let own = add("NotchIsland", [item("About NotchIsland", #selector(AppDelegate.openAbout), "", delegate), .separator(), item("Settings…", #selector(AppDelegate.openSettings), ",", delegate), .separator()])
        app.servicesMenu = add("Services", to: own, [])
        for item in [
            .separator(), item("Hide NotchIsland", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", with: .option), item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(), item("Quit NotchIsland", #selector(NSApplication.terminate(_:)), "q")
        ] { own.addItem(item) }
        add("Edit", [
            item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "z", with: .shift), .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"), item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", with: [.option, .shift]),
            item("Delete", #selector(NSText.delete(_:))), item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(), item("Search Settings", #selector(AppDelegate.searchSettings), "f", delegate)
        ])
        // (macOS adds what it can do with windows, and those that are open.)
        app.windowsMenu = add("Window", [
            item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(), item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
        ])
        app.helpMenu = add("Help", [item("Welcome Guide", #selector(AppDelegate.openWelcome), "", delegate), item("What’s New", #selector(AppDelegate.openWhatsNew), "", delegate)])
        return bar
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    private lazy var model = IslandModel()
    private var controller: IslandWindowController?
    private var lockScreen: LockScreenController?
    private(set) var desk: DeskController?
    private var deskCancellables = Set<AnyCancellable>()
    private var finderServices: FinderServices?
    private var scenes: SceneKeeper?
    private var notchMask: NotchMask?
    private var warmer: TabWarmer?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var editorWindow: NSWindow?
    private var cameraWindow: NSWindow?
    private var notesWindow: NSWindow?
    private var moduleWindows: [IslandTab: NSWindow] = [:]
    private let hotKeys = HotKeyManager()
    private var islandMenuItem: NSMenuItem?
    private var lastHotKeyConfig = ""
    private var cancellables = Set<AnyCancellable>()

    private var stopSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        EditorWindow.othersOpen = { [weak self] in self?.isWindowOpen ?? false }
        // An app that's busy must never hold up the island for long. (macOS waits six seconds by default.)
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        PermissionRepair.afterUpdate()
        Watchdog.shared.start()
        // Told to stop from outside (the Terminal, an update): it still tidies up, so Caps Lock is Caps Lock again.
        signal(SIGTERM, SIG_IGN)
        let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
        stop.setEventHandler {
            DispatchQueue.main.async { NSApp.terminate(nil) }
            // (Whatever holds it up, a question on the screen for example: not for ever.)
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { exit(0) }
        }
        stop.resume()
        stopSignal = stop
        Front.watch()

        model.openSettingsHandler = { [weak self] in self?.openSettings() }
        model.openTeleprompterEditorHandler = { [weak self] in self?.openTeleprompterEditor() }
        model.openCameraWindowHandler = { [weak self] in self?.openCameraWindow() }
        model.openNotesHandler = { [weak self] in self?.openNotesWindow() }
        model.openModuleWindowHandler = { [weak self] tab in self?.openModuleWindow(tab) }
        let controller = IslandWindowController(model: model)
        controller.show()
        self.controller = controller
        lockScreen = LockScreenController(model: model)
        let desk = DeskController(model: model)
        self.desk = desk
        model.openDesk = { [weak desk] in desk?.show(tips: true) }
        DeskStore.shared.$s.map(\.hotKey).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.registerDeskKeys(on) }.store(in: &deskCancellables)
        PaperScreen.shared.start(battery: model.battery, weather: model.weather)
        PaperScreen.shared.$s.map(\.hotKeys).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.registerPaperKeys(on) }.store(in: &deskCancellables)
        scenes = SceneKeeper(model: model)
        // So the Controls tab knows how things are the first time it opens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.model.switches.refresh()
            _ = LaunchAtLogin.shared
        }
        finderServices = FinderServices(model: model)
        Toolbox.shared.begin(model)
        Toolbox.shared.settings.$v.map(\.writingKey).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.registerWritingKey(on) }.store(in: &cancellables)
        notchMask = NotchMask()
        let warmer = TabWarmer(model: model)
        warmer.start()
        self.warmer = warmer

        Preferences.shared.$showMenuBarIcon
            .sink { [weak self] show in DispatchQueue.main.async { self?.setStatusItemVisible(show) } }
            .store(in: &cancellables)

        // Keyboard shortcuts, StandBy and updates follow their settings.
        applySystemSettings()
        Preferences.shared.objectWillChange
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.applySystemSettings() }
            .store(in: &cancellables)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        // After sleep, or switching Spaces/full-screen apps, make sure the island is back in place and on top.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screensChanged), name: name, object: nil)
        }

        if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            UserDefaults.standard.set(WhatsNewView.version, forKey: "whatsNewSeen")
            openWelcome()
        } else if UserDefaults.standard.string(forKey: "whatsNewSeen") != WhatsNewView.version {
            // Once after an update.
            UserDefaults.standard.set(WhatsNewView.version, forKey: "whatsNewSeen")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openWhatsNew() }
        }
    }

    /// notchisland://… links, for the Shortcuts app and other automations. Any website can try one too, so
    /// they only do harmless things: nothing here listens, records, reads or deletes.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme?.lowercased() == "notchisland" { follow(url) }
        // The island needs no more than the screen, and gives the keyboard back at once. (Search does when it closes.)
        Front.called(staysOpen: model.search.state.isShown || urls.contains { $0.host?.lowercased() == "search" })
    }

    private func follow(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { String((items.first { $0.name.lowercased() == name }?.value ?? "").prefix(80)) }
        switch (url.host ?? "").lowercased() {
        case "open":
            let wanted = value("tab").lowercased()
            let tab = wanted.isEmpty ? nil : IslandTab.allCases.first { $0.rawValue.lowercased() == wanted || $0.title.lowercased() == wanted }
            model.open(tab: tab)
            // Stays until the pointer has been on it, or a click elsewhere.
            if !model.keyboardHold { model.keyboardHold = true }
        case "close": model.close()
        case "settings":
            let wanted = value("page").lowercased()
            SettingsDoor.shared.pane = SettingsPane.allCases.first { $0.rawValue.lowercased() == wanted || $0.title.lowercased() == wanted }
            openSettings()
        case "convert":
            // Only opens the ring: nothing is ever made of a file because a link says so.
            let file = URL(fileURLWithPath: items.first { $0.name.lowercased() == "file" }?.value ?? "")
            if FileManager.default.fileExists(atPath: file.path), file.path != "/" { model.pickFormat(for: [file]) } else { model.open(tab: .convert) }
        case "markup":
            // (The same: it opens the editor and nothing more. Without a file, with the last screenshot.)
            let file = URL(fileURLWithPath: items.first { $0.name.lowercased() == "file" }?.value ?? "")
            if FileKind(file) == .photo, FileManager.default.fileExists(atPath: file.path) { PhotoEditor.open(file, .marks) } else { model.markUpLast() }
        case "search":
            // (Only shows what there is: nothing is ever opened because a link says so.)
            model.search.show(in: SearchIndex.Scope.allCases.first { $0.title.lowercased() == value("in").lowercased() } ?? .all)
        case "modules": model.open(); model.showsAllModules = true; model.keyboardHold = true
        case "desk": desk?.toggle()
        case "paper": PaperScreen.shared.toggle()
        case "break": model.breaks.start(trial: true)
        case "timer":
            guard let minutes = Double(value("minutes")), minutes > 0, minutes <= 24 * 60 else { return }
            model.timer.start(minutes: minutes, name: value("name"))
        case "focus": model.startFocus()
        case "stopwatch": model.stopwatch.toggle()
        case "show":
            guard !value("text").isEmpty else { return }
            model.showPeek(.info(symbol: "text.bubble.fill", text: value("text")), for: 4)
        case "playpause": model.media.playPause()
        case "next": model.media.nextTrack()
        case "previous": model.media.previousTrack()
        default: break
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.notes.saveNow()
        DeskStore.shared.saveNow()
        PaperScreen.shared.saveNow()
        model.clipboard.saveNow()
        Toolbox.shared.end()
    }

    /// Opening the app again (e.g. from Finder or Spotlight) shows settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    /// Displays changed (plugged in, resolution, lid, waking up): the notch's size can settle a moment
    /// later, so measure again shortly after.
    @objc private func screensChanged() {
        controller?.reposition()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.controller?.reposition() }
    }

    // MARK: - Menu bar item

    private var pauseItem: NSMenuItem?
    private var sceneMenu: NSMenu?
    @objc private func showDesk() { desk?.show() }
    @objc private func pauseDesk() { desk?.pause(desk?.pausedUntil == nil) }
    @objc private func breakNow() { model.breaks.start() }
    @objc private func pickScene(_ item: NSMenuItem) {
        let prefs = Preferences.shared
        switch item.tag {
        case 10: prefs.desktopBackground = false
        case 11: prefs.snow.toggle()
        default:
            prefs.recordScene = RecordScene.allCases[item.tag]
            prefs.sceneFollows = false
            prefs.lockBackground = .vinyl
            prefs.desktopBackground = true
        }
    }

    private var paperMenu: NSMenu?
    @objc private func pickPaper(_ item: NSMenuItem) {
        let paper = PaperScreen.shared
        switch item.tag {
        case 100: paper.toggle()
        case 201...: paper.snooze(minutes: item.tag - 200)
        case 200: paper.snooze(minutes: nil)
        default: paper.choose(PaperKind.allCases[item.tag]); paper.s.on = true
        }
    }

    /// Made afresh each time: the starred papers change.
    private func fillPaperMenu() {
        guard let menu = paperMenu else { return }
        let paper = PaperScreen.shared
        menu.removeAllItems()
        func add(_ title: String, _ tag: Int, on: Bool = false) { let item = NSMenuItem(title: title, action: #selector(pickPaper(_:)), keyEquivalent: ""); (item.target, item.tag, item.state) = (self, tag, on ? .on : .off); menu.addItem(item) }
        add(paper.s.on && paper.snoozedUntil == nil ? "Put It Away" : "Lay It Over the Screen", 100)
        menu.addItem(.separator())
        for kind in paper.s.favourites { add(kind.title, PaperKind.allCases.firstIndex(of: kind) ?? 0, on: paper.showing == kind) }
        if paper.s.on {
            menu.addItem(.separator())
            if paper.snoozedUntil != nil { add("Bring It Back Now", 200) } else { for minutes in [1, 5, 10, 15] { add("Snooze for \(minutes) Minute\(minutes == 1 ? "" : "s")", 200 + minutes) } }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        fillPaperMenu()
        let prefs = Preferences.shared, on = prefs.desktopBackground && prefs.lockBackground == .vinyl
        pauseItem?.title = desk?.pausedUntil == nil ? "Pause It for an Hour" : "Resume (\(desk?.plan ?? ""))"
        for item in sceneMenu?.items ?? [] { item.state = item.tag == 10 && !item.isSeparatorItem ? (on ? .off : .on) : (item.tag == 11 ? (prefs.snow ? .on : .off) : (on && !item.isSeparatorItem && item.tag < RecordScene.allCases.count && RecordScene.allCases[item.tag] == prefs.recordScene ? .on : .off)) }
    }

    private func setStatusItemVisible(_ visible: Bool) {
        if visible, statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "NotchIsland")

            let menu = NSMenu()
            let showIsland = NSMenuItem(title: "Show Island", action: #selector(toggleIsland), keyEquivalent: "")
            showIsland.target = self
            showIsland.state = Preferences.shared.islandEnabled ? .on : .off
            menu.addItem(showIsland)
            menu.addItem(.separator())
            islandMenuItem = showIsland
            func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem { let item = NSMenuItem(title: title, action: action, keyEquivalent: key); item.target = self; menu.addItem(item); return item }
            _ = add("Search…", #selector(typeToIsland))
            _ = add("Show Desk Display", #selector(showDesk))
            pauseItem = add("Pause It for an Hour", #selector(pauseDesk))
            _ = add("Eye Break Now", #selector(breakNow))
            let record = NSMenuItem(title: "Record on the Desktop", action: nil, keyEquivalent: ""), scenes = NSMenu()
            for (i, scene) in RecordScene.allCases.enumerated() { let item = NSMenuItem(title: scene.title, action: #selector(pickScene(_:)), keyEquivalent: ""); (item.target, item.tag) = (self, i); scenes.addItem(item) }
            scenes.addItem(.separator())
            for (title, tag) in [("Off", 10), ("Snow", 11)] { let item = NSMenuItem(title: title, action: #selector(pickScene(_:)), keyEquivalent: ""); (item.target, item.tag) = (self, tag); scenes.addItem(item) }
            record.submenu = scenes
            menu.addItem(record)
            let paper = NSMenuItem(title: "Paper Screen", action: nil, keyEquivalent: ""), papers = NSMenu()
            paper.submenu = papers
            menu.addItem(paper)
            paperMenu = papers
            sceneMenu = scenes
            menu.delegate = self
            menu.addItem(.separator())
            let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
            settings.target = self
            let editor = NSMenuItem(title: "Teleprompter…", action: #selector(openTeleprompterEditor), keyEquivalent: "t")
            editor.target = self
            menu.addItem(editor)
            let cameraItem = NSMenuItem(title: "Camera…", action: #selector(openCameraWindow), keyEquivalent: "k")
            cameraItem.target = self
            menu.addItem(cameraItem)
            let notesItem = NSMenuItem(title: "Notes…", action: #selector(openNotesWindow), keyEquivalent: "n")
            notesItem.target = self
            menu.addItem(notesItem)
            menu.addItem(settings)
            let welcome = NSMenuItem(title: "Welcome Guide…", action: #selector(openWelcome), keyEquivalent: "")
            welcome.target = self
            menu.addItem(welcome)
            let news = NSMenuItem(title: "What’s New…", action: #selector(openWhatsNew), keyEquivalent: "")
            news.target = self
            menu.addItem(news)
            menu.addItem(.separator())
            let quit = NSMenuItem(title: "Quit NotchIsland", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            menu.addItem(quit)
            item.menu = menu
            statusItem = item
        } else if !visible, let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    // MARK: - Settings window

    @objc func openSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model, prefs: Preferences.shared))
            hosting.sceneBridgingOptions = [.toolbars]
            let window = SettingsWindow(contentViewController: hosting)
            window.title = "NotchIsland Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            // Each page says what it is in its own header.
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            // High enough for the whole list of pages, if the screen is.
            let high = min(800, (NSScreen.main?.visibleFrame.height ?? 900) - 24)
            window.setContentSize(NSSize(width: 960, height: high))
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setFrameAutosaveName("Settings")
            if !window.setFrameUsingName("Settings") { window.center() }
            // (740 is what it was before 12.1, and that hid the last page. Any other height is your own.)
            if let inside = window.contentView?.frame.height, abs(inside - 740) < 1, high > inside {
                window.setFrame(window.frame.insetBy(dx: 0, dy: (inside - high) / 2), display: false)
            }
            settingsWindow = window
        }
        // Show a Dock icon while settings are open so the window behaves like a normal app.
        Front.show(settingsWindow) { [weak self] in
            // Opens on the settings themselves, not with the cursor in the search field.
            DispatchQueue.main.async { self?.settingsWindow?.makeFirstResponder(nil) }
        }
    }

    @objc func openAbout() { model.openSettings(at: .about) }

    /// ⌘F, as in System Settings.
    @objc func searchSettings() {
        func field(in view: NSView?) -> NSSearchField? {
            guard let view, !view.isHidden else { return nil }
            return view as? NSSearchField ?? view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        // (From the window's outermost view: on some versions of macOS the field sits in the title bar.)
        if let window = settingsWindow, let field = field(in: window.contentView?.superview) { window.makeFirstResponder(field) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(searchSettings) || settingsWindow?.isKeyWindow == true
    }

    // MARK: - Welcome guide

    private var welcomeWindow: NSWindow?

    @objc func openWelcome() {
        if welcomeWindow == nil {
            let view = WelcomeView(model: model, prefs: Preferences.shared) { [weak self] in self?.welcomeWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(WelcomeView.size)
            window.center()
            welcomeWindow = window
        }
        Front.show(welcomeWindow)
    }

    // MARK: - What's New

    private var newsWindow: NSWindow?

    @objc func openWhatsNew() {
        if newsWindow == nil {
            let view = WhatsNewView(updater: model.updater, onNoSource: { [weak self] in self?.model.openSettings(at: .about) }) { [weak self] in self?.newsWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "What’s New"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(WhatsNewView.size)
            window.center()
            newsWindow = window
        }
        Front.show(newsWindow)
    }

    // MARK: - Teleprompter editor window

    @objc func openTeleprompterEditor() {
        if editorWindow == nil {
            let hosting = NSHostingController(rootView: TeleprompterEditorView(model: model, prefs: Preferences.shared))
            hosting.sceneBridgingOptions = [.title, .toolbars]
            let window = NSWindow(contentViewController: hosting)
            window.title = "Teleprompter"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 820, height: 560))
            window.contentMinSize = NSSize(width: 640, height: 420)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setFrameAutosaveName("TeleprompterEditor")
            if !window.setFrameUsingName("TeleprompterEditor") { window.center() }
            editorWindow = window
        }
        Front.show(editorWindow)
    }

    @objc private func toggleIsland() {
        Preferences.shared.islandEnabled.toggle()
    }

    // MARK: - Keyboard shortcuts, StandBy, updates

    private func applySystemSettings() {
        let prefs = Preferences.shared
        islandMenuItem?.state = prefs.islandEnabled ? .on : .off
        model.updater.startAutomaticChecks(prefs.autoCheckUpdates)
        let hotKeyConfig = "\(prefs.hotKey.rawValue)|\(prefs.tabHotKeys)|\(prefs.muteHotKey)|\(prefs.enabledTabsRaw)|\(prefs.captureHotKeys)|\(prefs.droppyHotKeys)|\(prefs.windowKeys)|\(prefs.searchKey.rawValue)"
        if hotKeyConfig != lastHotKeyConfig {
            lastHotKeyConfig = hotKeyConfig
            registerHotKeys()
        }
    }

    @objc private func typeToIsland() { model.search.show() }

    /// ⌃⌥⌘D shows the desk display; ⌃⌥⌘↩ gives the keyboard to a break's notice.
    private func registerDeskKeys(_ on: Bool) {
        hotKeys.unregister(group: "desk")
        let all: UInt32 = 0x1000 | 0x0800 | 0x0100
        if on { hotKeys.register(keyCode: 2, modifiers: all, group: "desk") { [weak self] in self?.desk?.toggle() } }
        hotKeys.register(keyCode: 36, modifiers: all, group: "desk") { [weak self] in self?.desk?.focusNotice() }
    }

    /// ⌃⌥P lays the paper over the screen or puts it away; ⌃⌥⇧P turns to the next favourite.
    private func registerPaperKeys(_ on: Bool) {
        hotKeys.unregister(group: "paper")
        guard on else { return }
        let paper = PaperScreen.shared, controlOption: UInt32 = 0x1000 | 0x0800
        func say(_ kind: PaperKind?) { model.showPeek(.info(symbol: "doc.plaintext.fill", text: kind.map { "\($0.title)" } ?? "Paper off"), for: 1.6) }
        hotKeys.register(keyCode: 35, modifiers: controlOption, group: "paper") { paper.toggle(); say(paper.showing) }
        hotKeys.register(keyCode: 35, modifiers: controlOption | 0x0200, group: "paper") { paper.choose(paper.s.following(paper.current)); paper.s.on = true; say(paper.current) }
    }

    /// ⌃⌥W rewrites what's selected.
    private func registerWritingKey(_ on: Bool) {
        hotKeys.unregister(group: "writing")
        guard on else { return }
        hotKeys.register(keyCode: 13, modifiers: 0x1800, group: "writing") { [weak self] in
            let wasOpen = self?.model.isOpen == true
            self?.model.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.35 : 0)) { WritingDesk.shared.begin() }
        }
    }

    private func registerHotKeys() {
        let prefs = Preferences.shared
        hotKeys.unregister(group: "main")
        if let combo = prefs.hotKey.combo {
            hotKeys.register(keyCode: combo.key, modifiers: combo.modifiers, tells: true) { [weak self] in
                self?.model.toggleFromKeyboard()
            }
        }
        let controlOption: UInt32 = 0x1000 | 0x0800
        if prefs.tabHotKeys {
            for (index, tab) in prefs.enabledTabs.prefix(9).enumerated() {
                hotKeys.register(keyCode: HotKeyManager.numberKeys[index], modifiers: controlOption) { [weak self] in
                    self?.model.toggleFromKeyboard(tab: tab)
                }
            }
        }
        if prefs.captureHotKeys {
            // ⌃⌥S screenshot of an area, ⌃⌥⇧S pin an area, ⌃⌥R start/stop recording, ⌃⌥T copy text, ⌃⌥C colour picker.
            let actions: [(UInt32, UInt32, (ScreenCaptureService) -> Void)] = [
                (HotKeyManager.sKey, 0, { $0.screenshot(.selection) }),
                (HotKeyManager.sKey, 0x0200, { $0.pinArea() }),
                (HotKeyManager.rKey, 0, { $0.toggleRecording() }),
                (HotKeyManager.tKey, 0, { $0.copyTextFromScreen() }),
                (HotKeyManager.cKey, 0, { $0.pickColor() })
            ]
            for (key, shift, action) in actions {
                hotKeys.register(keyCode: key, modifiers: controlOption | shift) { [weak self] in
                    guard let self else { return }
                    let wasOpen = self.model.isOpen
                    self.model.close()
                    let capture = self.model.screenCapture
                    DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.35 : 0)) { action(capture) }
                }
            }
        }
        if prefs.windowKeys, WindowSnapper.otherManager == nil {
            for (key, arrow) in [(123, WindowSnapper.Arrow.left), (124, .right), (126, .up), (125, .down)] {
                hotKeys.register(keyCode: UInt32(key), modifiers: controlOption) { [weak self] in
                    guard let self else { return }
                    guard WindowSnapper.hasPermission else {
                        self.model.showPeek(.info(symbol: "macwindow", text: "Allow moving windows"), for: 4)
                        return PermissionCenter.shared.ask(.accessibility)
                    }
                    if let said = self.model.snapper.press(arrow) { self.model.showPeek(.info(symbol: said.symbol, text: said.text), for: 1.2) }
                }
            }
        }
        if let combo = prefs.searchKey.combo {
            hotKeys.register(keyCode: combo.key, modifiers: combo.modifiers, tells: true) { [weak self] in self?.model.search.toggle() }
        }
        if prefs.droppyHotKeys {
            // ⌃⌥V clipboard history (window, so you can search), ⌃⌥B baskets, ⌃⌥F file shelf.
            hotKeys.register(keyCode: HotKeyManager.vKey, modifiers: controlOption) { [weak self] in
                self?.model.openModuleWindow(.clipboard)
            }
            hotKeys.register(keyCode: HotKeyManager.bKey, modifiers: controlOption) { [weak self] in
                self?.model.basket.toggleAll()
            }
            hotKeys.register(keyCode: HotKeyManager.fKey, modifiers: controlOption) { [weak self] in
                self?.model.toggleFromKeyboard(tab: .shelf)
            }
        }
        if prefs.muteHotKey {
            hotKeys.register(keyCode: HotKeyManager.mKey, modifiers: controlOption) { [weak self] in
                guard let self else { return }
                self.model.mic.toggleMute()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    let muted = self.model.mic.isMuted
                    self.model.showPeek(.shortcut(name: muted ? "Mic muted" : "Mic on", ok: !muted), for: 1.8)
                }
            }
        }
    }

    // MARK: - Module windows

    /// Any module in its own floating window (MacNotch-style "module windows").
    func openModuleWindow(_ tab: IslandTab) {
        if let existing = moduleWindows[tab] {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let root = ModuleWindowView(model: model, prefs: Preferences.shared, tab: tab)
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        window.title = tab.title
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        // The view paints its own background (glass or black), including behind the title bar.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.setContentSize(NSSize(width: 680, height: 248))
        window.contentMinSize = NSSize(width: 460, height: 198)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setFrameAutosaveName("Module-\(tab.rawValue)")
        if !window.setFrameUsingName("Module-\(tab.rawValue)") { window.center() }
        moduleWindows[tab] = window
        model.moduleWindows.insert(tab)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: - Notes window

    @objc func openNotesWindow() {
        if notesWindow == nil {
            let hosting = NSHostingController(rootView: NotesEditorView(notes: model.notes))
            hosting.sceneBridgingOptions = [.title, .toolbars]
            let window = NSWindow(contentViewController: hosting)
            window.title = "Notes"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 720, height: 460))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setFrameAutosaveName("NotesWindow")
            if !window.setFrameUsingName("NotesWindow") { window.center() }
            notesWindow = window
        }
        Front.show(notesWindow)
    }

    // MARK: - Floating camera window

    @objc func openCameraWindow() {
        if cameraWindow == nil {
            let hosting = NSHostingController(rootView: CameraWindowView(model: model, prefs: Preferences.shared))
            hosting.sizingOptions = []
            let window = NSWindow(contentViewController: hosting)
            window.title = "Camera"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = .black
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.setContentSize(NSSize(width: 560, height: 420))
            window.contentMinSize = NSSize(width: 260, height: 200)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setFrameAutosaveName("CameraWindow")
            if !window.setFrameUsingName("CameraWindow") { window.center() }
            cameraWindow = window
        }
        model.camera.setDemand("window", true)
        model.captures.reload(photoFolder: Preferences.shared.photoFolderURL, videoFolder: Preferences.shared.videoFolderURL)
        NSApp.activate(ignoringOtherApps: true)
        cameraWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === cameraWindow {
            model.camera.setDemand("window", false)
            return
        }
        if let tab = moduleWindows.first(where: { $0.value === closing })?.key {
            moduleWindows[tab] = nil
            model.moduleWindows.remove(tab)
            return
        }
        guard [settingsWindow, editorWindow, notesWindow, welcomeWindow, newsWindow].contains(where: { $0 != nil && $0 === closing }) else { return }
        // Now macOS may ask about the player that's running.
        if closing === welcomeWindow || closing === newsWindow { model.media.isGuiding = false }
        Front.rest()
        // Out of sight it would still follow every change, and keep its pictures in memory. The next time it's made anew.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, closing?.isVisible == false, closing?.isMiniaturized == false else { return }
            // (A window can outlive its last use by a long time. What was in it doesn't have to. Its size is remembered as it was.)
            closing?.setFrameAutosaveName("")
            closing?.contentViewController = nil
            for window in [\AppDelegate.settingsWindow, \.editorWindow, \.notesWindow, \.welcomeWindow, \.newsWindow] where self[keyPath: window] === closing { self[keyPath: window] = nil }
            Self.giveMemoryBack()
        }
    }

    /// What has been freed goes back to macOS now, and not only when it runs short.
    static func giveMemoryBack() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { malloc_zone_pressure_relief(nil, 0) }
    }

    private var isWindowOpen: Bool {
        [settingsWindow, editorWindow, notesWindow, welcomeWindow, newsWindow].contains { $0?.isVisible == true || $0?.isMiniaturized == true }
    }
}

/// Wraps SMAppService so SwiftUI can bind a toggle to it.
/// (macOS takes up to a third of a second to say whether it's on. So that's asked in the background, and not every time a page
/// with the switch is drawn.)
final class LaunchAtLogin: ObservableObject {
    static let shared = LaunchAtLogin()
    @Published private var isOn = false
    private let queue = DispatchQueue(label: "notchisland.login", qos: .userInitiated)

    private init() { refresh() }

    /// It can be changed in System Settings, too.
    func refresh() {
        queue.async { [weak self] in
            let now = SMAppService.mainApp.status == .enabled
            DispatchQueue.main.async { if let self, self.isOn != now { self.isOn = now } }
        }
    }

    var isEnabled: Bool {
        get { isOn }
        set {
            isOn = newValue
            queue.async { [weak self] in
                do {
                    if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    NSLog("NotchIsland: launch-at-login change failed: \(error)")
                }
                // (What has come of it.)
                self?.refresh()
            }
        }
    }
}
