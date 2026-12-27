import AppKit

/// Several copied things, pasted one after the other: every ⌘V gives the next.
final class PasteQueue: ObservableObject {
    @Published private(set) var items: [ClipItem] = []
    /// The one that's on the clipboard now.
    @Published private(set) var index = 0

    private let put: (ClipItem) -> Void
    private var monitors: [Any] = []
    /// The clipboard as the queue left it: once you copy something else, that's what you want to paste.
    private var changeCount = 0
    private var next: DispatchWorkItem?
    private var patience: DispatchWorkItem?

    init(put: @escaping (ClipItem) -> Void) { self.put = put }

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
        if !items.isEmpty { items = [] }
        index = 0
    }

    private func offer() {
        guard let current else { return stop() }
        put(current)
        changeCount = NSPasteboard.general.changeCount
        // Forgotten after ten minutes, so that it never surprises you.
        patience?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        patience = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 600, execute: work)
    }

    private func pasted() {
        guard isActive else { return }
        guard NSPasteboard.general.changeCount == changeCount else { return stop() }
        // The app you're in has to read this one first.
        next?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            guard NSPasteboard.general.changeCount == self.changeCount, self.index + 1 < self.items.count else { return self.stop() }
            self.index += 1
            self.offer()
        }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }
}
