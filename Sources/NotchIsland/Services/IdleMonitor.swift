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
    /// Tools whose whole job is keeping the Mac awake don't count, and neither does NotchIsland's own Keep Awake:
    /// they say nothing about whether you're watching.
    static var somethingKeepsDisplayAwake: Bool {
        var unmanaged: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess, let all = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        let own = ProcessInfo.processInfo.processIdentifier
        for (pid, list) in all where pid.int32Value != own {
            for item in list {
                guard let kind = item[kIOPMAssertionTypeKey] as? String, kind == "PreventUserIdleDisplaySleep" || kind == "NoDisplaySleepAssertion",
                      (item[kIOPMAssertionLevelKey] as? NSNumber)?.intValue != 0 else { continue }
                let name = (item["Process Name"] as? String ?? "").lowercased()
                if !keepers.contains(where: { name.contains($0) }) { return true }
            }
        }
        return false
    }
    private static let keepers = ["caffeinate", "amphetamine", "keepingyouawake", "caffeine", "lungo", "theine", "jolt", "addonsd"]

    private func check() {
        guard Self.secondsIdle >= threshold, !Self.somethingKeepsDisplayAwake else { return }
        onIdle?()
    }
}
