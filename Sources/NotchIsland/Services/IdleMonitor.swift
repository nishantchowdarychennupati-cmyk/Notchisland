import CoreGraphics
import Foundation
import IOKit.pwr_mgt

/// Decides when to show StandBy (a full-screen clock) after you've been away for a while.
/// Checks every 30 seconds with generous tolerance, and never while a video is playing.
final class IdleMonitor {
    var onIdle: (() -> Void)?

    private var timer: Timer?

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.check() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    var threshold: TimeInterval = 300

    static var secondsIdle: TimeInterval {
        let kinds: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel, .leftMouseDragged]
        return kinds.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }

    /// True while an app (a video player, a presentation) asks macOS to keep the display awake.
    static var somethingKeepsDisplayAwake: Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&unmanaged) == kIOReturnSuccess,
              let status = unmanaged?.takeRetainedValue() as? [String: Int] else { return false }
        return (status["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }

    private func check() {
        guard Self.secondsIdle >= threshold, !Self.somethingKeepsDisplayAwake else { return }
        onIdle?()
    }
}
