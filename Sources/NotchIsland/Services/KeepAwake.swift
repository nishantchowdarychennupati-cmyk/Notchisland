import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac and its display awake (like `caffeinate`), indefinitely or for a while.
final class KeepAwake: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var until: Date?

    private var assertion: IOPMAssertionID = 0
    private var stopWork: DispatchWorkItem?

    /// `minutes` nil = until turned off.
    func start(minutes: Int? = nil) {
        stop()
        let reason = "NotchIsland: Keep Awake" as CFString
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &assertion) == kIOReturnSuccess
        else { return }
        isOn = true
        if let minutes {
            until = Date().addingTimeInterval(TimeInterval(minutes * 60))
            let work = DispatchWorkItem { [weak self] in self?.stop() }
            stopWork = work
            DispatchQueue.main.asyncAfter(wallDeadline: .now() + TimeInterval(minutes * 60), execute: work)
        }
    }

    func stop() {
        stopWork?.cancel()
        stopWork = nil
        if assertion != 0 {
            IOPMAssertionRelease(assertion)
            assertion = 0
        }
        if isOn { isOn = false }
        if until != nil { until = nil }
    }

    func toggle() {
        isOn ? stop() : start()
    }

    deinit { stop() }
}
