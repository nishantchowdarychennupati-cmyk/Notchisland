import AppKit

/// Several copied things, pasted one after the other: every ⌘V gives the next.
final class PasteQueue: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    /// The one that's on the clipboard now.
    @Published private(set) var index = 0

    private let put: (ClipItem) -> Void
    /// The clipboard has changed, and it was us.
    private let settled: () -> Void
    private var monitors: [Any] = []
    /// The clipboard as the queue left it: once you copy something else, that's what you want to paste.
    private var changeCount = 0
    private var next: DispatchWorkItem?
    private var patience: DispatchWorkItem?
    private var handover: Handover?
    private var isPressed = false, takenAt: TimeInterval?

    init(put: @escaping (ClipItem) -> Void, settled: @escaping () -> Void) { (self.put, self.settled) = (put, settled) }

    var isActive: Bool { !items.isEmpty }
    var current: ClipItem? { items.indices.contains(index) ? items[index] : nil }

    /// Hearing ⌘V in other apps takes the Accessibility permission.
    func start(_ list: [ClipItem]) {
        stop()
        guard list.count > 1 else { list.first.map(put); return }
        items = list
        offer()
        let heard: (NSEvent) -> Void = { [weak self] event in if event.keyCode == 9, event.modifierFlags.contains(.command), !event.isARepeat { self?.pasted() } }
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: heard) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { heard($0); return $0 }) { monitors.append(monitor) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        next?.cancel()
        patience?.cancel()
        isPressed = false
        if !items.isEmpty { items = [] }
        index = 0
    }

    private func offer() {
        guard let current else { return stop() }
        put(current)
        (isPressed, takenAt) = (false, nil)
        let handover = Handover { [weak self] in self?.taken() }
        self.handover = handover
        handover.takeOver(.general)
        changeCount = NSPasteboard.general.changeCount
        settled()
        // Forgotten after ten minutes, so that it never surprises you.
        patience?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        patience = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: work)
    }

    private func pasted() {
        guard isActive else { return }
        guard NSPasteboard.general.changeCount == changeCount else { return stop() }
        isPressed = true
        // Usually the app asks for it a moment after the key. It may also have been quicker than the news of the key.
        // And if another clipboard app took it long before, nobody will ask again, and all that's left is to wait a little.
        if let takenAt { advance(after: ProcessInfo.processInfo.systemUptime - takenAt < 0.5 ? breath : 0.45) }
    }

    /// Some app has asked for what's on the clipboard.
    private func taken() {
        takenAt = takenAt ?? ProcessInfo.processInfo.systemUptime
        if isPressed { advance(after: breath) }
    }

    /// An app may ask for the same thing in several forms. With only one there's nothing to wait for, and the next ⌘V may come soon.
    private var breath: TimeInterval { handover?.hasForms == true ? 0.12 : 0.03 }

    /// Puts the next one there.
    private func advance(after seconds: TimeInterval) {
        next?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            guard NSPasteboard.general.changeCount == self.changeCount, self.index + 1 < self.items.count else { return self.stop() }
            self.index += 1
            self.offer()
        }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }
}

/// Holds what was put on the clipboard and only gives it out when an app asks. That's how the queue knows that it was pasted, however slow the app is.
private final class Handover: NSObject, NSPasteboardItemDataProvider {
    private var stock: [NSPasteboardItem: [NSPasteboard.PasteboardType: Data]] = [:]
    private let asked: () -> Void
    var hasForms: Bool { stock.values.contains { $0.count > 1 } }

    init(asked: @escaping () -> Void) { self.asked = asked }

    func takeOver(_ board: NSPasteboard) {
        let copies = (board.pasteboardItems ?? []).map { item in Dictionary(item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }, uniquingKeysWith: { first, _ in first }) }
        guard copies.contains(where: { !$0.isEmpty }) else { return }
        board.clearContents()
        board.writeObjects(copies.map { copy in
            let item = NSPasteboardItem()
            item.setDataProvider(self, forTypes: Array(copy.keys))
            // Other clipboard apps know by this that it's only passing through, and leave it alone.
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            stock[item] = copy
            return item
        })
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if let data = stock[item]?[type] ?? stock.values.lazy.compactMap({ $0[type] }).first { item.setData(data, forType: type) }
        asked()
    }
}
