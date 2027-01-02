import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Keys on their way to the other apps, on the thread for that. What NotchIsland types itself isn't passed on to anyone here.
final class KeyTap {
    enum Answer { case pass, take }
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let handle: (CGEventType, CGEvent) -> Answer
    private let listensOnly: Bool
    private let kinds: [CGEventType]
    static let mark: Int64 = 0x4E49_3133

    init(_ kinds: [CGEventType], listensOnly: Bool = false, _ handle: @escaping (CGEventType, CGEvent) -> Answer) {
        (self.kinds, self.listensOnly, self.handle) = (kinds, listensOnly, handle)
    }

    @discardableResult func start() -> Bool {
        guard tap == nil else { return true }
        guard OtherApps.areAllowed else { return false }
        let mask = kinds.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<KeyTap>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { if let tap = me.tap { CGEvent.tapEnable(tap: tap, enable: true) } }
                return Unmanaged.passUnretained(event)
            }
            guard event.getIntegerValueField(.eventSourceUserData) != KeyTap.mark else { return Unmanaged.passUnretained(event) }
            return me.handle(type, event) == .take ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: listensOnly ? .listenOnly : .defaultTap, eventsOfInterest: mask, callback: callback,
                                          userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        TapThread.shared.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { TapThread.shared.remove(source) }
        (tap, source) = (nil, nil)
    }

    static func letters(_ event: CGEvent) -> String {
        var letters = [UniChar](repeating: 0, count: 8), count = 0
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &count, unicodeString: &letters)
        return String(utf16CodeUnits: letters, count: min(count, 8))
    }

    /// Presses a key, for whichever app is in front.
    static func press(_ key: Int, _ flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .privateState)
        for isDown in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: isDown)
            event?.flags = flags
            event?.setIntegerValueField(.eventSourceUserData, value: mark)
            event?.post(tap: .cgSessionEventTap)
        }
    }

    static func type(_ text: String) {
        let source = CGEventSource(stateID: .privateState), letters = Array(text.utf16)
        for start in stride(from: 0, to: letters.count, by: 18) {
            let part = Array(letters[start..<min(start + 18, letters.count)])
            for isDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: isDown)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: part.count, unicodeString: part)
                event?.setIntegerValueField(.eventSourceUserData, value: mark)
                event?.post(tap: .cgSessionEventTap)
            }
        }
    }
}

/// Puts text where you're writing in another app, and takes what's selected there.
enum OtherText {
    private static let passing = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private static func keep() -> [NSPasteboardItem] {
        (NSPasteboard.general.pasteboardItems ?? []).map { old in
            let new = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { new.setData(data, forType: type) } }
            return new
        }
    }
    private static func giveBack(_ items: [NSPasteboardItem], if count: Int) {
        // (Something has been copied since: that's the newer wish.)
        guard NSPasteboard.general.changeCount == count else { return }
        NSPasteboard.general.clearContents()
        guard !items.isEmpty else { return }
        for item in items { item.setString("", forType: passing) }
        NSPasteboard.general.writeObjects(items)
    }

    /// Short words are typed, anything longer is pasted, and the clipboard is as it was afterwards.
    static func put(_ text: String, back: Int = 0) {
        if text.count <= 60, !text.contains("\n"), !text.contains("\t") {
            KeyTap.type(text)
            for _ in 0..<min(back, 400) { KeyTap.press(kVK_LeftArrow) }
            return
        }
        let before = keep(), board = NSPasteboard.general, item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setString("", forType: passing)
        board.clearContents()
        board.writeObjects([item])
        let count = board.changeCount
        KeyTap.press(kVK_ANSI_V, .maskCommand)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { for _ in 0..<min(back, 400) { KeyTap.press(kVK_LeftArrow) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { giveBack(before, if: count) }
    }

    /// What's selected in the app in front: asked for directly, and where an app doesn't say, copied for a moment.
    static func selection(_ done: @escaping (String?) -> Void) {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else { return done(nil) }
        DispatchQueue.global(qos: .userInitiated).async {
            let element = AX.app(app.processIdentifier, patience: 0.4)
            if let field = AX.element(element, kAXFocusedUIElementAttribute), let text = AX.text(field, kAXSelectedTextAttribute), !text.isEmpty { return DispatchQueue.main.async { done(text) } }
            DispatchQueue.main.async {
                let before = keep(), count = NSPasteboard.general.changeCount
                KeyTap.press(kVK_ANSI_C, .maskCommand)
                wait(0) { tries in
                    guard NSPasteboard.general.changeCount != count else { if tries >= 12 { done(nil); return true }; return false }
                    let text = NSPasteboard.general.string(forType: .string)
                    giveBack(before, if: NSPasteboard.general.changeCount)
                    done(text)
                    return true
                }
            }
        }
    }
    private static func wait(_ tries: Int, _ ready: @escaping (Int) -> Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { if !ready(tries) { wait(tries + 1, ready) } }
    }
}

// MARK: - Short words for long ones

/// You type ";hi" and it becomes what you've written down for it. Looks at the last letters only, and keeps none of them.
final class Expander {
    private let snippets = Locked([Snippet]())
    /// (Only on the taps' own thread.)
    private var tail = TypedTail()
    private lazy var tap = KeyTap([.keyDown, .leftMouseDown, .rightMouseDown], listensOnly: true) { [weak self] in self?.hear($0, $1) ?? .pass }

    func setOn(_ on: Bool, _ list: [Snippet]) {
        snippets.with { $0 = list.filter { !$0.trigger.isEmpty && !$0.text.isEmpty } }
        if on { tap.start() } else { tap.stop() }
    }

    private func hear(_ type: CGEventType, _ event: CGEvent) -> KeyTap.Answer {
        guard type == .keyDown, event.flags.isDisjoint(with: [.maskCommand, .maskControl]) else { tail.forget(); return .pass }
        switch Int(event.getIntegerValueField(.keyboardEventKeycode)) {
        case kVK_Delete: tail.delete(); return .pass
        case kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Escape, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_ForwardDelete, kVK_Return, kVK_Tab: tail.forget(); return .pass
        default: break
        }
        tail.type(KeyTap.letters(event))
        guard let found = snippets.with({ SnippetBook.match(tail.text, in: $0) }) else { return .pass }
        tail.forget()
        // Once the last letter has arrived in the app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            guard !IsSecureEventInputEnabled() else { return }
            let made = SnippetBook.fill(found.text, clipboard: NSPasteboard.general.string(forType: .string) ?? "")
            for _ in found.trigger { KeyTap.press(kVK_Delete) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { OtherText.put(made.text, back: made.back) }
        }
        return .pass
    }
}

// MARK: - One key for all four

/// Caps Lock, held, counts as ⌃⌥⇧⌘ together: a whole keyboard of shortcuts nobody else uses. Tapped alone it's Escape.
/// macOS turns Caps Lock into F18 meanwhile, and NotchIsland does the rest.
final class HyperKey {
    private static let caps = 0x7_0000_0039, f18 = 0x7_0000_006D
    private static let all: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]
    private var isOn = false
    private let escape = Locked(true)
    // (Only on the taps' own thread.)
    private var isHeld = false, wasUsed = false, since = Date.distantPast
    private lazy var tap = KeyTap([.keyDown, .keyUp]) { [weak self] in self?.hear($0, $1) ?? .pass }
    private let queue = DispatchQueue(label: "notchisland.hyper")

    func setOn(_ on: Bool, escape: Bool) {
        self.escape.with { $0 = escape }
        let on = on && OtherApps.areAllowed
        // (Left over from a time when the app didn't get to put it back.)
        if !on, !isOn, UserDefaults.standard.bool(forKey: "hyperMapped") { return map(false) }
        guard on != isOn else { return }
        if on { guard tap.start() else { return } } else { tap.stop() }
        isOn = on
        map(on)
    }

    private func map(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "hyperMapped")
        let work = {
            // Keys you've swapped yourself stay swapped.
            let old = Toolbox.run("/usr/bin/hidutil", ["property", "--get", "UserKeyMapping"]).text
            var pairs: [(Int, Int)] = []
            let source = #"HIDKeyboardModifierMappingSrc\s*=\s*"?(\d+)"#, goal = #"HIDKeyboardModifierMappingDst\s*=\s*"?(\d+)"#
            for block in old.components(separatedBy: "}") {
                guard let a = Self.number(source, block), let b = Self.number(goal, block), a != Self.caps else { continue }
                pairs.append((a, b))
            }
            if on { pairs.append((Self.caps, Self.f18)) }
            let list = pairs.map { "{\"HIDKeyboardModifierMappingSrc\":\($0.0),\"HIDKeyboardModifierMappingDst\":\($0.1)}" }.joined(separator: ",")
            Toolbox.run("/usr/bin/hidutil", ["property", "--set", "{\"UserKeyMapping\":[\(list)]}"])
        }
        // (When the app quits, this is the last chance.)
        if on { queue.async(execute: work) } else { queue.sync(execute: work) }
    }

    private static func number(_ pattern: String, _ text: String) -> Int? {
        guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[range])
    }

    private func hear(_ type: CGEventType, _ event: CGEvent) -> KeyTap.Answer {
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if key == kVK_F18 {
            if type == .keyDown { if !isHeld { (isHeld, wasUsed, since) = (true, false, Date()) } }
            else {
                isHeld = false
                if !wasUsed, escape.with({ $0 }), Date().timeIntervalSince(since) < 0.4 { KeyTap.press(kVK_Escape) }
            }
            return .take
        }
        guard isHeld else { return .pass }
        wasUsed = true
        event.flags = event.flags.union(Self.all)
        return .pass
    }
}

// MARK: - Push to talk

/// The microphone is off until you hold a key.
final class PushToTalk {
    private var isOn = false, isTalking = false
    private let key = Locked(61)
    private lazy var tap = KeyTap([.flagsChanged], listensOnly: true) { [weak self] in self?.hear($1) ?? .pass }
    static let keys: [(Int, String)] = [(61, "Right ⌥"), (54, "Right ⌘"), (62, "Right ⌃"), (63, "fn")]

    func setOn(_ on: Bool, key new: Int) {
        key.with { $0 = new }
        let on = on && OtherApps.areAllowed
        guard on != isOn else { return }
        if on { guard tap.start() else { return } } else { tap.stop() }
        isOn = on
        isTalking = false
        Toolbox.shared.model?.mic.setMuted(on)
    }

    private func hear(_ event: CGEvent) -> KeyTap.Answer {
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
        guard code == key.with({ $0 }) else { return .pass }
        let bit: UInt64 = [61: 0x40, 54: 0x10, 62: 0x2000, 63: CGEventFlags.maskSecondaryFn.rawValue][code] ?? 0, isDown = event.flags.rawValue & bit != 0
        DispatchQueue.main.async { [weak self] in self?.talk(isDown) }
        return .pass
    }

    private func talk(_ on: Bool) {
        guard isOn, on != isTalking else { return }
        isTalking = on
        if on {
            Toolbox.shared.model?.mic.setMuted(false)
            Toolbox.shared.say("mic.fill", "You’re on air", for: 60)
        } else {
            // (The end of the last word still gets through.)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, self.isOn, !self.isTalking else { return }
                Toolbox.shared.model?.mic.setMuted(true)
                Toolbox.shared.say("mic.slash.fill", "Microphone off", for: 1)
            }
        }
    }
}

// MARK: - Keys and clicks for all to see

/// Shows the keys you press at the bottom of the screen, and a ring where you click: for films, lessons and demonstrations.
final class KeyCaster {
    private var monitors: [Any] = []
    private var showsAll = false
    private var panel: OverlayPanel?
    private let words = HelpLabel("")
    private var hide: DispatchWorkItem?
    private var typed = ""
    private var lastAt = Date.distantPast

    func setOn(_ on: Bool, all: Bool, clicks: Bool) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        showsAll = all
        guard on else { hide?.cancel(); panel?.fadeOut(); panel = nil; return }
        let keys: (NSEvent) -> Void = { [weak self] in self?.key($0) }, click: (NSEvent) -> Void = { [weak self] _ in self?.click() }
        monitors += [NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: keys), NSEvent.addLocalMonitorForEvents(matching: .keyDown) { keys($0); return $0 }].compactMap { $0 }
        if clicks { monitors += [NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: click)].compactMap { $0 } }
    }

    private func key(_ event: NSEvent) {
        guard !IsSecureEventInputEnabled() else { return }
        let held = event.modifierFlags.intersection([.command, .option, .control, .shift]), letter = event.charactersIgnoringModifiers ?? ""
        let isShortcut = !held.subtracting(.shift).isEmpty, now = Date()
        let special = MenuKeys.text(letter: nil, glyph: nil, code: Int(event.keyCode), modifiers: 8 | (held.contains(.shift) ? 1 : 0))
        guard isShortcut || showsAll || !special.isEmpty else { return }
        if isShortcut {
            let bits = (held.contains(.shift) ? 1 : 0) | (held.contains(.option) ? 2 : 0) | (held.contains(.control) ? 4 : 0) | (held.contains(.command) ? 0 : 8)
            typed = MenuKeys.text(letter: letter, glyph: nil, code: Int(event.keyCode), modifiers: bits)
        } else {
            if now.timeIntervalSince(lastAt) > 1.2 || typed.first.map({ "⌃⌥⌘⇧".contains($0) }) == true { typed = "" }
            typed += special.isEmpty ? (event.characters ?? "") : (special == "Space" ? " " : special)
            if typed.count > 28 { typed = String(typed.suffix(28)) }
        }
        lastAt = now
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        show()
    }

    private func show() {
        guard let screen = NSScreen.underPointer else { return }
        words.big()
        words.text = typed
        let size = words.frame.size, frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.visibleFrame.minY + 60, width: size.width, height: size.height)
        if panel == nil {
            let panel = OverlayPanel(frame)
            panel.contentView = NSView(frame: NSRect(origin: .zero, size: size))
            panel.contentView?.addSubview(words)
            self.panel = panel
            panel.fade(in: 0.08)
        }
        panel?.setFrame(frame, display: true)
        words.setFrameOrigin(.zero)
        panel?.alphaValue = 1
        hide?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.panel?.fadeOut(0.3); self?.panel = nil }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    private func click() {
        let at = NSEvent.mouseLocation, side: CGFloat = 64, panel = OverlayPanel(NSRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side))
        let view = NSView(frame: NSRect(x: 0, y: 0, width: side, height: side)), ring = CAShapeLayer()
        view.wantsLayer = true
        ring.frame = view.bounds
        ring.path = CGPath(ellipseIn: view.bounds.insetBy(dx: 6, dy: 6), transform: nil)
        ring.fillColor = NSColor.systemYellow.withAlphaComponent(0.25).cgColor
        ring.strokeColor = NSColor.systemYellow.cgColor
        ring.lineWidth = 2.5
        view.layer?.addSublayer(ring)
        panel.contentView = view
        panel.orderFrontRegardless()
        let grow = CABasicAnimation(keyPath: "transform.scale"), fade = CABasicAnimation(keyPath: "opacity"), both = CAAnimationGroup()
        (grow.fromValue, grow.toValue, fade.fromValue, fade.toValue) = (0.35, 1, 1, 0)
        both.animations = [grow, fade]
        both.duration = 0.45
        both.timingFunction = CAMediaTimingFunction(name: .easeOut)
        both.fillMode = .forwards
        both.isRemovedOnCompletion = false
        ring.add(both, forKey: "click")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { panel.orderOut(nil) }
    }
}

// MARK: - Every shortcut of an app

/// Hold ⌘ for a moment: all shortcuts of the app in front, by menu.
final class CheatSheet {
    private var monitors: [Any] = []
    private let reach = AppReach()
    private var panel: OverlayPanel?
    private var wait: DispatchWorkItem?
    private var isHeld = false

    func setOn(_ on: Bool) {
        let on = on && OtherApps.areAllowed
        guard on == monitors.isEmpty else { return }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        guard on else { return close() }
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] in self?.held($0) },
                    NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] _ in self?.close() }].compactMap { $0 }
    }

    private func held(_ event: NSEvent) {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.keyCode == kVK_Command else { return close() }
        isHeld = true
        let work = DispatchWorkItem { [weak self] in self?.open() }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    /// From a button or Search: stays until a click or a key.
    func showNow() {
        guard Toolbox.shared.mayReachApps() else { return }
        isHeld = true
        open()
        if monitors.isEmpty {
            let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close(); self?.once.map(NSEvent.removeMonitor); self?.once = nil }
            once = monitor
        }
    }
    private var once: Any?

    private func open() {
        guard isHeld else { return }
        reach.onRead = { [weak self] in
            guard let self, self.isHeld, self.reach.isRead else { return }
            self.show(self.reach.front?.localizedName ?? "", self.reach.commands.map(\.find).filter { !$0.keys.isEmpty })
        }
        reach.start(always: true)
    }

    private func show(_ app: String, _ all: [Find]) {
        guard panel == nil, !all.isEmpty, let screen = NSScreen.underPointer else { return }
        var groups: [(name: String, rows: [Find])] = []
        for find in all {
            let menu = find.detail.components(separatedBy: " › ").first?.replacingOccurrences(of: " ✓", with: "") ?? ""
            if let i = groups.firstIndex(where: { $0.name == menu }) { groups[i].rows.append(find) } else { groups.append((menu, [find])) }
        }
        let room = screen.visibleFrame.insetBy(dx: 40, dy: 40), view = CheatSheetView(app: app, icon: reach.front?.icon, groups: groups.map { .init(name: $0.name, rows: $0.rows.map { ($0.title, $0.keys) }) }, width: min(room.width, 1180), height: min(room.height, 720))
        let hosting = NSHostingView(rootView: view), size = hosting.fittingSize
        let panel = OverlayPanel(NSRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height))
        panel.contentView = hosting
        self.panel = panel
        panel.fade(in: 0.14)
    }

    private func close() {
        // (Every key you type comes by here.)
        guard isHeld || panel != nil || wait != nil else { return }
        isHeld = false
        wait?.cancel()
        wait = nil
        reach.onRead = nil
        reach.stop()
        panel?.fadeOut(0.12)
        panel = nil
    }
}

private struct CheatSheetView: View {
    struct Group: Identifiable { let name: String; let rows: [(String, String)]; var id: String { name } }
    let app: String, icon: NSImage?, groups: [Group], width: CGFloat, height: CGFloat

    /// Spread over columns of about the same height. A menu that's too long goes on in the next.
    private var columns: [[Group]] {
        let count = max(Int(width / 270), 1), most = max(Int((height - 96) / 22), 8)
        var pieces: [Group] = []
        for group in groups {
            for start in stride(from: 0, to: group.rows.count, by: most - 2) { pieces.append(Group(name: start == 0 ? group.name : group.name + " (more)", rows: Array(group.rows[start..<min(start + most - 2, group.rows.count)]))) }
        }
        var out: [[Group]] = [[]], full = 0
        for piece in pieces {
            let high = piece.rows.count + 2
            if full + high > most, !out[out.count - 1].isEmpty { if out.count == count { break }; out.append([]); full = 0 }
            out[out.count - 1].append(piece)
            full += high
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                if let icon { Image(nsImage: icon).resizable().frame(width: 28, height: 28) }
                Text(app).font(.system(size: 19, weight: .bold))
            }
            HStack(alignment: .top, spacing: 30) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(column) { group in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(group.name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                                ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in
                                    HStack(spacing: 10) {
                                        Text(row.0).font(.system(size: 12.5)).lineLimit(1)
                                        Spacer(minLength: 6)
                                        Text(row.1).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(0.75)).fixedSize()
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 240)
                }
            }
        }
        .padding(28)
        .foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(white: 0.08).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .environment(\.colorScheme, .dark)
    }
}
