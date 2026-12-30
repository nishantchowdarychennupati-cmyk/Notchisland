import AppKit
import Combine

/// "Hide Notch": a black bar across the top of the built-in screen, the height of the menu bar, so the
/// notch disappears into one clean strip. It sits under the island and doesn't take any clicks.
final class NotchMask {
    private var window: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    init() {
        Preferences.shared.$hideNotch
            .receive(on: DispatchQueue.main)
            .sink { [weak self] on in DispatchQueue.main.async { self?.update(on) } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update(Preferences.shared.hideNotch) }
            .store(in: &cancellables)
    }

    private func update(_ on: Bool) {
        guard on, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) else {
            window?.orderOut(nil)
            return
        }
        let height = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height)
        let w = window ?? make()
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
    }

    private func make() -> NSWindow {
        let w = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        w.backgroundColor = .black
        w.isOpaque = true
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.stays()
        // Just below the menu bar: its see-through background shows black while its text and icons
        // stay on top (and the island stays above everything).
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        w.isReleasedWhenClosed = false
        window = w
        return w
    }
}
