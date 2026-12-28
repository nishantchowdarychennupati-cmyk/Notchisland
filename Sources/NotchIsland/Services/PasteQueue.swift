import AppKit

/// Several copied things, pasted one after the other: every ⌘V gives the next.
///
/// The next one is put on the clipboard just before ⌘V reaches the app. (Changing it after a paste was a guess: a
/// slow app got the wrong one, and nobody says when it has finished reading.)
final class PasteQueue: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    /// The one the next ⌘V gives.
    @Published private(set) var index = 0

    private let put: (ClipItem) -> Void
    private var order = PasteOrder(count: 0)
    private var tap: CFMachPort?, source: CFRunLoopSource?
    /// The clipboard as the queue left it: once you copy something else, that's what you want to paste.
    private var changeCount = 0
    private var pause: DispatchWorkItem?
    private var patience: DispatchWorkItem?

    init(put: @escaping (ClipItem) -> Void) { self.put = put }

    var isActive: Bool { !items.isEmpty }

    /// Hearing ⌘V before other apps do takes the Accessibility permission. False without it.
    @discardableResult
    func start(_ list: [ClipItem]) -> Bool {
        stop()
        guard list.count > 1 else { list.first.map(put); return true }
        guard listen() else { return false }
        items = list
        order = PasteOrder(count: list.count)
        place(0)
        return true
    }

    func stop() {
        pause?.cancel()
        patience?.cancel()
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { TapThread.shared.remove(source) }
        (tap, source) = (nil, nil)
        if !items.isEmpty { items = [] }
        if index != 0 { index = 0 }
    }

    private func place(_ i: Int) {
        guard items.indices.contains(i) else { return }
        put(items[i])
        changeCount = NSPasteboard.general.changeCount
        // Forgotten after ten minutes, so that it never surprises you.
        patience?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        patience = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: work)
    }

    /// ⌘V is on its way to the app you're in.
    private func pasting() {
        guard isActive else { return }
        guard NSPasteboard.general.changeCount == changeCount else { return end() }
        if let i = order.press() { place(i) }
        if index != order.next { index = order.next }
        pause?.cancel()
        guard !order.isDone else { return end() }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            guard NSPasteboard.general.changeCount == self.changeCount else { return self.stop() }
            if let i = self.order.rest() { self.place(i) }
        }
        pause = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// (Once the key has been let through.)
    private func end() { DispatchQueue.main.async { [weak self] in self?.stop() } }

    // MARK: The key

    private func listen() -> Bool {
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon { Unmanaged<PasteQueue>.fromOpaque(refcon).takeUnretainedValue().heard(type, event) }
            return Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
                                          callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        TapThread.shared.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        (self.tap, self.source) = (tap, source)
        return true
    }

    private func heard(_ type: CGEventType, _ event: CGEvent) {
        // macOS switches a tap off when it has been slow once. Straight back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak self] in if let tap = self?.tap { CGEvent.tapEnable(tap: tap, enable: true) } }
        } else if type == .keyDown, event.flags.contains(.maskCommand) {
            // The key waits until the next thing is on the clipboard. (What letter it is can only be asked on the main thread.)
            _ = TapThread.ask(within: 0.4) { [weak self] in
                if Self.isPaste(event) { self?.pasting() }
                return true
            }
        }
    }

    /// By its letter, because V isn't in the same place on every keyboard. Without Latin letters it's the usual place.
    private static func isPaste(_ event: CGEvent) -> Bool {
        guard event.flags.contains(.maskCommand), !event.flags.contains(.maskControl), event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return false }
        let key = NSEvent(cgEvent: event), letters = [key?.characters, key?.charactersIgnoringModifiers].compactMap { $0?.lowercased() }
        if letters.contains("v") { return true }
        return event.getIntegerValueField(.keyboardEventKeycode) == 9 && !letters.contains { $0.unicodeScalars.contains { $0.isASCII && $0.properties.isAlphabetic } }
    }
}
