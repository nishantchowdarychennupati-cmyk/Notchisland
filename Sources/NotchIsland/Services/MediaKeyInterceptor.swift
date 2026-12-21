import AppKit
import ApplicationServices

/// Replaces the macOS volume and brightness popups with the island's own HUD.
///
/// The media keys arrive as "system defined" events (type 14). An event tap at the head of the session
/// sees them before the system does. A handled key is consumed (the tap returns nil), so macOS never
/// draws its OSD, and the island changes the level itself. Needs Accessibility permission; without it
/// the tap can't be created and everything behaves as before.
final class MediaKeyInterceptor {
    enum Key { case volumeUp, volumeDown, mute, brightnessUp, brightnessDown }

    /// Return true if the key was handled (the event is then swallowed).
    /// `fine` is true when ⌥⇧ is held (quarter steps, like macOS).
    var handler: ((Key, _ fine: Bool) -> Bool)?
    var wantsVolume = true
    var wantsBrightness = true

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private(set) var isRunning = false

    static var hasPermission: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.hasPermission else { return false }
        let mask = CGEventMask(1) << 14
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<MediaKeyInterceptor>.fromOpaque(refcon).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        isRunning = true
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        isRunning = false
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS disables a tap that is slow or when input is secure; turn it straight back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let code = Int((ns.data1 & 0xFFFF0000) >> 16)
        let state = (ns.data1 & 0x0000FF00) >> 8   // 0x0A down, 0x0B up
        let key: Key
        switch code {
        case 0 where wantsVolume: key = .volumeUp
        case 1 where wantsVolume: key = .volumeDown
        case 7 where wantsVolume: key = .mute
        case 2 where wantsBrightness: key = .brightnessUp
        case 3 where wantsBrightness: key = .brightnessDown
        default: return Unmanaged.passUnretained(event)
        }
        let flags = ns.modifierFlags
        // ⌥ alone opens the Sound/Displays settings in macOS; leave that behaviour alone.
        if flags.contains(.option) && !flags.contains(.shift) { return Unmanaged.passUnretained(event) }
        if state != 0x0A {
            // Key up: swallow it only if we'd handle the down (keeps the pair consistent).
            return handler == nil ? Unmanaged.passUnretained(event) : nil
        }
        if key == .mute, (ns.data1 & 0x1) != 0 { return nil }   // ignore auto-repeat on mute
        let fine = flags.contains(.option) && flags.contains(.shift)
        return handler?(key, fine) == true ? nil : Unmanaged.passUnretained(event)
    }
}
