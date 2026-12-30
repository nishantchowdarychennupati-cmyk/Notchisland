import AppKit

/// Which app you were in before NotchIsland had to step forward.
///
/// A link, a question or a window of its own makes NotchIsland the active app, and macOS doesn't go back by itself once
/// that's over: the next keys would go nowhere. So whoever stepped forward calls `giveBack()` when it's done.
enum Front {
    private static var last: NSRunningApplication?
    private static var observers: [NSObjectProtocol] = []
    /// When NotchIsland came to the front, and whether a link brought it there and not you.
    private static var since = Date.distantPast, wasCalled = false
    /// A player that's only started so that macOS can ask about it. It isn't one you were in.
    static var guest: NSRunningApplication?

    static func watch() {
        guard observers.isEmpty else { return }
        remember(NSWorkspace.shared.frontmostApplication)
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                remember($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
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
        guard let app, app != guest else { return }
        if app == .current { since = Date(); return }
        wasCalled = false
        if app.activationPolicy == .regular { last = app }
    }

    /// A link has just been followed. macOS makes the app it's for the active one, now or in a moment.
    static func called(staysOpen: Bool) {
        if !NSApp.isActive || Date().timeIntervalSince(since) < 1.5 { wasCalled = true }
        guard !staysOpen else { return }
        giveBack()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { giveBack() }
    }

    /// Back to the app you were in, unless there's still something open here. (Which can come forward again if something else has
    /// pushed itself in front of it.)
    static func giveBack(orComeBack comesBack: Bool = false) {
        // (A moment later: a window that's closing is still there, and the next one may be about to open.)
        DispatchQueue.main.async {
            // (Modules in windows of their own float over everything: they only keep it here if you were in one of them. Search
            // and the desk display have no title bar, but take the keys for as long as they're up.)
            let isOpen = NSApp.windows.contains { $0.isVisible && ($0.styleMask.contains(.titled) ? !wasCalled || $0.level == .normal : $0.isKeyWindow) }
            if isOpen, comesBack, !NSApp.isActive { return NSApp.activate(ignoringOtherApps: true) }
            guard NSApp.isActive || NSWorkspace.shared.frontmostApplication == .current, NSApp.modalWindow == nil, !isOpen,
                  let last, !last.isTerminated, !last.isHidden else { return }
            NSApp.yieldActivation(to: last)
            last.activate(from: .current)
        }
    }

    /// Brings an app forward as a click on its Dock icon does: with a window, even if it has none open just now.
    static func bring(_ app: NSRunningApplication) {
        guard let url = app.bundleURL, url.pathExtension == "app" else { app.activate(); return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
