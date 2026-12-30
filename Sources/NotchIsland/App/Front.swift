import AppKit

/// Which app you were in before NotchIsland had to step forward.
///
/// A link, a question or a window of its own makes NotchIsland the active app, and macOS doesn't go back by itself once
/// that's over: the next keys would go nowhere. So whoever stepped forward calls `giveBack()` when it's done.
enum Front {
    /// Where you were, the latest first: apps, and NotchIsland too if it had a window open. (Not only the latest: it may have
    /// quit since.)
    private static var places: [(app: NSRunningApplication, since: Date)] = []
    private static var observers: [NSObjectProtocol] = []
    /// When NotchIsland came to the front, and whether a link brought it there and not you.
    private static var since = Date.distantPast, wasCalled = false
    /// It came, and no app with a Dock icon has come since.
    private static var isHere = false
    /// NotchIsland has sent you to System Settings, and where you were before that, the latest first.
    private static var isAway = false, before: [NSRunningApplication] = []
    private static let settings = "com.apple.systempreferences"
    /// A player that's only started so that macOS can ask about it, and quits again afterwards. Once you go to it yourself it's yours.
    static var guest: String?

    static func watch() {
        guard observers.isEmpty else { return }
        remember(NSWorkspace.shared.frontmostApplication)
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                remember($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
            },
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                guard isAway, ($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == settings else { return }
                let closed = Date()
                // (By then macOS has decided who comes next.)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { comeBack(closed) }
            },
            // Every window of its own: settings, editors, modules, the camera.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) {
                guard ($0.object as? NSWindow)?.styleMask.contains(.titled) == true else { return }
                giveBack()
            }
        ]
    }

    /// (Only apps with a Dock icon: the others come and go by themselves.)
    private static func remember(_ app: NSRunningApplication?) {
        guard let app else { return }
        if app == .current { (since, isHere) = (Date(), true); return }
        if app.bundleIdentifier == guest { guest = nil }
        wasCalled = false
        guard app.activationPolicy == .regular else { return }
        if isHere, isThere(.current) { enter(.current) }
        isHere = false
        if app.bundleIdentifier == settings { before = places.map(\.app).filter { $0 != app } }
        enter(app)
    }

    /// There's something of it to go back to.
    private static func isThere(_ app: NSRunningApplication) -> Bool {
        guard app != .current else { return NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) && $0.level == .normal } }
        return !app.isTerminated && !app.isHidden
    }

    private static func enter(_ app: NSRunningApplication) {
        places.removeAll { $0.app == app || $0.app.isTerminated }
        places.insert((app, Date()), at: 0)
        if places.count > 6 { places.removeLast() }
    }

    /// One of its own windows comes forward, with a Dock icon and its own menus at the top, as with any other app.
    static func show(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        takeMenus(looks: 2)
    }

    /// When NotchIsland was the active app before it had a Dock icon (after a link, or with Search open), macOS leaves the menus of
    /// the app before it up there until it has been away once. So for a blink it's the Dock's turn: that has no windows and no menus.
    private static func takeMenus(looks: Int) {
        guard looks > 0, visit == nil, NSApp.activationPolicy() == .regular else { return }
        guard NSApp.isActive, NSWorkspace.shared.menuBarOwningApplication != .current,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            // (It may only be about to become the active one.)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { takeMenus(looks: looks - 1) }
            return
        }
        func back() {
            guard let visit else { return }
            NotificationCenter.default.removeObserver(visit)
            self.visit = nil
            NSApp.activate(ignoringOtherApps: true)
            // (It can only ask for that. If the Dock has kept the keys, once more.)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if NSWorkspace.shared.frontmostApplication == dock { NSRunningApplication.current.activate(options: .activateAllWindows) }
            }
        }
        visit = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { _ in back() }
        hand(to: dock)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: back)
    }
    private static var visit: NSObjectProtocol?

    /// One of its own windows has closed. Once none is left it does without a Dock icon again, and without menus. (A moment later:
    /// ⌘W lights "Window" up in the menu bar, and if the menus went just then, macOS would bring them back that way the next time.)
    static func rest() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            if !EditorWindow.isAnyOpen { NSApp.setActivationPolicy(.accessory) }
        }
    }

    /// NotchIsland opens System Settings, or has macOS ask you something, which can lead there.
    static func leave() { isAway = true }

    /// You've answered macOS's question: on where you were. Mostly macOS sees to that itself, but not when the player it was about
    /// quits at that very moment.
    static func answered() {
        giveBack()
        let now = Date()
        // (In one of its own windows, or in the app you were in, or have gone to while it asked.)
        guard let app = isHere && isThere(.current) ? .current : places.first(where: { $0.app != .current && isThere($0.app) })?.app else { return }
        func look(_ left: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                // (The question is still closing, or macOS hasn't decided yet who comes next.)
                let front = holder
                if left > 0, front != .current, front?.activationPolicy != .regular { return look(left - (front == nil ? 3 : 1)) }
                goBack(to: app, since: now)
            }
        }
        look(20)
    }

    /// System Settings has closed again. Mostly macOS goes back by itself to where you were, but when you came by way of
    /// NotchIsland it's now and then another app's turn, or nobody's.
    private static func comeBack(_ closed: Date) {
        // (It may only have closed to open again. And if you'd left it before, you're where you want to be.)
        guard NSRunningApplication.runningApplications(withBundleIdentifier: settings).isEmpty else { return }
        isAway = false
        guard let app = before.first(where: isThere) else { return }
        goBack(to: app, since: closed)
    }

    /// Only from an app that macOS has chosen since then, not from one you have. (A click has chosen, too.)
    private static func goBack(to app: NSRunningApplication, since closed: Date) {
        func hasClicked() -> Bool { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown) < Date().timeIntervalSince(closed) }
        guard isThere(app), isElsewhere(than: app), !hasClicked() else { return }
        // (You've been there all along. One that isn't on the list yet has come this very moment.)
        if let latest = places.first, latest.app == holder, latest.since < closed.addingTimeInterval(-0.5) { return }
        if app == .current { NSApp.activate(ignoringOtherApps: true) } else if NSApp.isActive { hand(to: app) } else { app.activate() }
        // (Whoever isn't in front can only ask for that, and macOS doesn't always do it.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard isElsewhere(than: app), !hasClicked() else { return }
            if app == .current { NSApp.activate(ignoringOtherApps: true) } else { bring(app) }
        }
    }

    /// Who has the keyboard. Nobody, now and then, once an app has closed: macOS 15 then names what draws its login window.
    private static var holder: NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.bundleIdentifier == "com.apple.loginwindow" else { return front }
        return (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true ? front : nil
    }

    /// The keyboard is with another app, or with nobody. (A question from macOS keeps it.)
    private static func isElsewhere(than app: NSRunningApplication) -> Bool {
        guard let front = holder else { return true }
        return front != app && (front == .current || front.isTerminated || front.activationPolicy == .regular)
    }

    private static func hand(to app: NSRunningApplication) {
        NSApp.yieldActivation(to: app)
        app.activate(from: .current)
    }

    /// A link has just been followed. macOS makes the app it's for the active one, now or in a moment.
    static func called(staysOpen: Bool) {
        if !NSApp.isActive || Date().timeIntervalSince(since) < 1.5 { wasCalled = true }
        guard !staysOpen else { return }
        giveBack()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { giveBack() }
    }

    /// Back to the app you were in, unless there's still something open here.
    static func giveBack() {
        // (A moment later: a window that's closing is still there, and the next one may be about to open.)
        DispatchQueue.main.async {
            // (Modules in windows of their own float over everything: they only keep it here if you were in one of them. Search
            // and the desk display have no title bar, but take the keys for as long as they're up.)
            let isOpen = NSApp.windows.contains { $0.isVisible && ($0.styleMask.contains(.titled) ? !wasCalled || $0.level == .normal : $0.isKeyWindow) }
            guard NSApp.isActive || NSWorkspace.shared.frontmostApplication == .current, NSApp.modalWindow == nil, !isOpen,
                  let app = places.first(where: { $0.app != .current && !$0.app.isTerminated && !$0.app.isHidden })?.app else { return }
            hand(to: app)
        }
    }

    /// Brings an app forward as a click on its Dock icon does: with a window, even if it has none open just now.
    static func bring(_ app: NSRunningApplication) {
        guard let url = app.bundleURL, url.pathExtension == "app" else { app.activate(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Opens a file or a link. (`NSWorkspace.open(_:)` waits until the app it belongs to is there, and the island would stand still
    /// in the middle of closing.)
    static func open(_ url: URL) { NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration()) }
}
