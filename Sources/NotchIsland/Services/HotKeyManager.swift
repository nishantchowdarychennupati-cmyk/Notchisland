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

    func unregister(group: String) {
        for entry in refs.removeValue(forKey: group) ?? [] {
            UnregisterEventHotKey(entry.ref)
            handlers[entry.id] = nil
        }
    }

    /// Why a shortcut might not do what you expect, for Settings to show. By key and modifiers.
    final class Troubles: ObservableObject {
        static let shared = Troubles()
        @Published fileprivate(set) var notes: [String: String] = [:]
        func note(_ combo: (key: UInt32, modifiers: UInt32)?) -> String? { combo.flatMap { notes["\($0.key)|\($0.modifiers)"] } }
    }

    /// Is somebody else listening for the same keys? (Ask before registering: this takes the shortcut for a moment.)
    private func trouble(_ keyCode: UInt32, _ modifiers: UInt32) -> String? {
        var found: Unmanaged<CFArray>?
        if CopySymbolicHotKeys(&found) == noErr, let system = found?.takeRetainedValue() as? [[String: Any]] {
            func number(_ entry: [String: Any], _ key: String) -> Int? { (entry[key] as? NSNumber)?.intValue }
            if system.contains(where: { number($0, "kHISymbolicHotKeyCode") == Int(keyCode) && number($0, "kHISymbolicHotKeyModifiers") == Int(modifiers) && number($0, "kHISymbolicHotKeyEnabled") == 1 }) {
                return "macOS uses this shortcut itself, so it may not get here. Change it in System Settings → Keyboard → Keyboard Shortcuts, or choose another."
            }
        }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: OSType(0x4E49_5350), id: 1), GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status == OSStatus(eventHotKeyExistsErr) ? "Another app listens for this shortcut, too, so both may answer. Choose another here or there." : nil
    }

    /// `keyCode` is a virtual key code; `modifiers` is a Carbon mask (cmdKey, optionKey, ...). With `tells`, Settings says when
    /// something else has it.
    func register(keyCode: UInt32, modifiers: UInt32, group: String = "main", tells: Bool = false, handler: @escaping () -> Void) {
        if tells {
            let note = trouble(keyCode, modifiers), name = "\(keyCode)|\(modifiers)"
            if Troubles.shared.notes[name] != note { Troubles.shared.notes[name] = note }
        }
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
    static let mKey: UInt32 = 46
    static let sKey: UInt32 = 1
    static let rKey: UInt32 = 15
    static let tKey: UInt32 = 17
    static let cKey: UInt32 = 8
    static let vKey: UInt32 = 9
    static let bKey: UInt32 = 11
    static let fKey: UInt32 = 3
}
