import AppKit
import Combine
import ServiceManagement
import SwiftUI

@main
struct NotchIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // No regular windows; the island lives in its own panel and settings open from the menu.
        Settings { EmptyView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private lazy var model = IslandModel()
    private var controller: IslandWindowController?
    private var lockScreen: LockScreenController?
    private var finderServices: FinderServices?
    private var notchMask: NotchMask?
    private var warmer: TabWarmer?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var editorWindow: NSWindow?
    private var cameraWindow: NSWindow?
    private var notesWindow: NSWindow?
    private var moduleWindows: [IslandTab: NSWindow] = [:]
    private var standbyWindow: NSWindow?
    private var standbyMonitors: [Any] = []
    private let hotKeys = HotKeyManager()
    private var islandMenuItem: NSMenuItem?
    private let idle = IdleMonitor()
    private var lastHotKeyConfig = ""
    private var lastStandbyConfig = ""
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        PermissionRepair.afterUpdate()

        model.openSettingsHandler = { [weak self] in self?.openSettings() }
        model.openTeleprompterEditorHandler = { [weak self] in self?.openTeleprompterEditor() }
        model.openCameraWindowHandler = { [weak self] in self?.openCameraWindow() }
        model.openNotesHandler = { [weak self] in self?.openNotesWindow() }
        model.openModuleWindowHandler = { [weak self] tab in self?.openModuleWindow(tab) }
        let controller = IslandWindowController(model: model)
        controller.show()
        self.controller = controller
        lockScreen = LockScreenController(model: model)
        finderServices = FinderServices(model: model)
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
        idle.onIdle = { [weak self] in self?.showStandBy() }
        model.updater.startAutomaticChecks(Preferences.shared.autoCheckUpdates)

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
    }

    private func follow(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { String((items.first { $0.name.lowercased() == name }?.value ?? "").prefix(80)) }
        switch (url.host ?? "").lowercased() {
        case "open":
            let wanted = value("tab").lowercased()
            let tab = wanted.isEmpty ? nil : IslandTab.allCases.first { $0.rawValue.lowercased() == wanted || $0.title.lowercased() == wanted }
            model.open(tab: tab)
        case "close": model.close()
        case "timer":
            guard let minutes = Double(value("minutes")), minutes > 0, minutes <= 24 * 60 else { return }
            model.timer.start(minutes: minutes, name: value("name"))
        case "focus": model.startFocus()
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
        model.clipboard.saveNow()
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
            let window = NSWindow(contentViewController: hosting)
            window.title = "NotchIsland Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            // Each page says what it is in its own header.
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.setContentSize(NSSize(width: 940, height: 680))
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        // Show a Dock icon while settings are open so the window behaves like a normal app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        // Opens on the settings themselves, not with the cursor in the search field.
        DispatchQueue.main.async { [weak self] in self?.settingsWindow?.makeFirstResponder(nil) }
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
            window.setContentSize(NSSize(width: 600, height: 460))
            window.center()
            welcomeWindow = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        welcomeWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: - What's New

    private var newsWindow: NSWindow?

    @objc func openWhatsNew() {
        if newsWindow == nil {
            let view = WhatsNewView { [weak self] in self?.newsWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "What’s New"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 480, height: WhatsNewView.height))
            window.center()
            newsWindow = window
        }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        newsWindow?.makeKeyAndOrderFront(nil)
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
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        editorWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleIsland() {
        Preferences.shared.islandEnabled.toggle()
    }

    // MARK: - Keyboard shortcuts, StandBy, updates

    private func applySystemSettings() {
        let prefs = Preferences.shared
        islandMenuItem?.state = prefs.islandEnabled ? .on : .off
        let hotKeyConfig = "\(prefs.hotKey.rawValue)|\(prefs.tabHotKeys)|\(prefs.muteHotKey)|\(prefs.enabledTabsRaw)|\(prefs.captureHotKeys)|\(prefs.droppyHotKeys)"
        if hotKeyConfig != lastHotKeyConfig {
            lastHotKeyConfig = hotKeyConfig
            registerHotKeys()
        }
        let standbyConfig = "\(prefs.standbyEnabled)|\(prefs.standbyMinutes)"
        if standbyConfig != lastStandbyConfig {
            lastStandbyConfig = standbyConfig
            idle.threshold = TimeInterval(max(prefs.standbyMinutes, 1) * 60)
            if prefs.standbyEnabled { idle.start() } else { idle.stop() }
        }
    }

    private func registerHotKeys() {
        let prefs = Preferences.shared
        hotKeys.unregister(group: "main")
        if let combo = prefs.hotKey.combo {
            hotKeys.register(keyCode: combo.key, modifiers: combo.modifiers) { [weak self] in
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
            // ⌃⌥S screenshot of an area, ⌃⌥R start/stop recording, ⌃⌥T copy text, ⌃⌥C colour picker.
            let actions: [(UInt32, (ScreenCaptureService) -> Void)] = [
                (HotKeyManager.sKey, { $0.screenshot(.selection) }),
                (HotKeyManager.rKey, { $0.toggleRecording() }),
                (HotKeyManager.tKey, { $0.copyTextFromScreen() }),
                (HotKeyManager.cKey, { $0.pickColor() })
            ]
            for (key, action) in actions {
                hotKeys.register(keyCode: key, modifiers: controlOption) { [weak self] in
                    guard let self else { return }
                    let wasOpen = self.model.isOpen
                    self.model.close()
                    let capture = self.model.screenCapture
                    DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.35 : 0)) { action(capture) }
                }
            }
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

    private func showStandBy() {
        let prefs = Preferences.shared
        guard standbyWindow == nil, prefs.standbyEnabled, !model.power.isScreenAsleep,
              !prefs.standbyOnlyCharging || model.battery.isPluggedIn || !model.battery.hasBattery,
              let screen = NSScreen.main else { return }
        let window = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: StandByView(model: model))
        window.level = .screenSaver
        window.backgroundColor = .black
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
        window.setFrame(screen.frame, display: true)
        window.alphaValue = 0
        window.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.8
            window.animator().alphaValue = 1
        }
        standbyWindow = window
        NSCursor.setHiddenUntilMouseMoves(true)

        // Any movement, click or key press brings the desktop back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.standbyWindow != nil else { return }
            let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]
            if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in self?.hideStandBy() }) {
                self.standbyMonitors.append(global)
            }
            if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
                self?.hideStandBy()
                return event
            }) {
                self.standbyMonitors.append(local)
            }
        }
    }

    private func hideStandBy() {
        standbyMonitors.forEach { NSEvent.removeMonitor($0) }
        standbyMonitors.removeAll()
        guard let window = standbyWindow else { return }
        standbyWindow = nil
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            window.animator().alphaValue = 0
        }, completionHandler: {
            window.orderOut(nil)
        })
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
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        notesWindow?.makeKeyAndOrderFront(nil)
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
        // Drop the Dock icon once no NotchIsland windows are left open.
        let othersOpen = [settingsWindow, editorWindow, notesWindow, welcomeWindow, newsWindow].contains { $0 != nil && $0 !== closing && $0?.isVisible == true }
        if !othersOpen { NSApp.setActivationPolicy(.accessory) }
    }
}

/// Wraps SMAppService so SwiftUI can bind a toggle to it.
final class LaunchAtLogin: ObservableObject {
    static let shared = LaunchAtLogin()

    var isEnabled: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("NotchIsland: launch-at-login change failed: \(error)")
            }
        }
    }
}
