import Carbon.HIToolbox
import Foundation

/// System-wide keyboard shortcuts via Carbon's RegisterEventHotKey, which needs no special permission.
final class HotKeyManager {
    /// Registered keys by group, so one group can come and go without touching the others.
    private var refs: [String: [(ref: EventHotKeyRef, id: UInt32)]] = [:]
    private var handlers: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var eventHandler: EventHandlerRef?

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { manager.handlers[hotKeyID.id]?() }
            return noErr
        }, 1, &spec, context, &eventHandler)
    }

    func unregisterAll() {
        for group in Array(refs.keys) { unregister(group: group) }
    }

    func unregister(group: String) {
        for entry in refs.removeValue(forKey: group) ?? [] {
            UnregisterEventHotKey(entry.ref)
            handlers[entry.id] = nil
        }
    }

    /// `keyCode` is a virtual key code; `modifiers` is a Carbon mask (cmdKey, optionKey, ...).
    func register(keyCode: UInt32, modifiers: UInt32, group: String = "main", handler: @escaping () -> Void) {
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4E49_534C), id: id) // "NISL"
        if RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
            refs[group, default: []].append((ref, id))
            handlers[id] = handler
        }
    }

    /// Virtual key codes for the number row 1–9.
    static let numberKeys: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    static let leftArrow: UInt32 = 123
    static let rightArrow: UInt32 = 124
    static let space: UInt32 = 49
    static let escape: UInt32 = 53
    static let mKey: UInt32 = 46
    static let sKey: UInt32 = 1
    static let rKey: UInt32 = 15
    static let tKey: UInt32 = 17
    static let cKey: UInt32 = 8
    static let vKey: UInt32 = 9
    static let bKey: UInt32 = 11
    static let fKey: UInt32 = 3
}
