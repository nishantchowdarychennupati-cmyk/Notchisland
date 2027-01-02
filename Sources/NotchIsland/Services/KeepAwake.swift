import AppKit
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

    /// Until that app is quit.
    private var token: NSObjectProtocol?
    private(set) var app: String?
    func start(while running: NSRunningApplication?) {
        guard let running, running.bundleIdentifier != Bundle.main.bundleIdentifier else { return start() }
        start()
        app = running.localizedName
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            if (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier == running.processIdentifier { self?.stop() }
        }
        Toolbox.shared.say("cup.and.saucer.fill", "Awake while \(app ?? "it") is open")
    }

    func stop() {
        if let token { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        (token, app) = (nil, nil)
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
