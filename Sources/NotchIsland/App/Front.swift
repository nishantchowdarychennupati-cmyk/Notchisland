import AppKit

/// Which app you were in before NotchIsland had to step forward.
///
/// A link, a question or a window of its own makes NotchIsland the active app, and macOS doesn't go back by itself once
/// that's over: the next keys would go nowhere. So whoever stepped forward calls `giveBack()` when it's done.
enum Front {
    private static var last: NSRunningApplication?
    private static var observers: [NSObjectProtocol] = []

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
        guard let app, app != .current, app.activationPolicy == .regular else { return }
        last = app
    }

    /// Back to the app you were in, unless there's still something open here.
    static func giveBack() {
        // (A moment later: a window that's closing is still there, and the next one may be about to open.)
        DispatchQueue.main.async {
            guard NSApp.isActive || NSWorkspace.shared.frontmostApplication == .current, NSApp.modalWindow == nil,
                  !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }),
                  let last, !last.isTerminated, !last.isHidden else { return }
            NSApp.yieldActivation(to: last)
            last.activate(from: .current)
        }
    }
}
