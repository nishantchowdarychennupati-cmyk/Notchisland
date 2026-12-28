import AppKit

/// Event taps live here and not on the main thread. macOS holds back the whole Mac's keys until a tap has answered,
/// so one on the main thread makes every app wait whenever the island is busy.
final class TapThread {
    static let shared = TapThread()
    private var loop: CFRunLoop!

    private init() {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [unowned self] in
            self.loop = CFRunLoopGetCurrent()
            // (A run loop with nothing in it ends at once.)
            RunLoop.current.add(NSMachPort(), forMode: .common)
            ready.signal()
            while true { CFRunLoopRunInMode(.defaultMode, 1e9, false) }
        }
        thread.name = "NotchIsland keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
    }

    func add(_ source: CFRunLoopSource?) { CFRunLoopAddSource(loop, source, .commonModes); CFRunLoopWakeUp(loop) }
    func remove(_ source: CFRunLoopSource) { CFRunLoopRemoveSource(loop, source, .commonModes) }

    /// Asks the main thread, but not for longer than this. Nil: it was busy, and now won't do it any more.
    static func ask(within limit: TimeInterval, _ work: @escaping () -> Bool) -> Bool? {
        let question = Question()
        DispatchQueue.main.async {
            guard question.begin() else { return }
            question.answer = work()
            question.done.signal()
        }
        if question.done.wait(timeout: .now() + limit) == .success { return question.answer }
        // Already at it, only slow: then it counts as done.
        return question.giveUp() ? nil : true
    }

    private final class Question {
        let done = DispatchSemaphore(value: 0)
        var answer = false
        private let lock = NSLock()
        private var begun = false, dropped = false

        func begin() -> Bool { lock.withLock { if !dropped { begun = true }; return begun } }
        func giveUp() -> Bool { lock.withLock { if !begun { dropped = true }; return dropped } }
    }
}
