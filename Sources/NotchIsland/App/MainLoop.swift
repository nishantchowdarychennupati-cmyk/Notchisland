import Foundation

/// The main thread, but outside its queue. For whatever waits for you: a menu, a question, a file dialog.
///
/// Opened from inside `DispatchQueue.main.async`, those hold up everything else on the queue until you've answered, and
/// the island stands still behind them.
enum MainLoop {
    static func perform(after seconds: TimeInterval = 0, _ work: @escaping () -> Void) {
        guard seconds <= 0 else {
            return RunLoop.main.add(Timer(timeInterval: seconds, repeats: false) { _ in work() }, forMode: .common)
        }
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue, work)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    /// Asks from another thread, which waits for the answer.
    static func ask<Answer>(_ question: @escaping () -> Answer) -> Answer {
        let answered = DispatchSemaphore(value: 0)
        var answer: Answer?
        perform {
            answer = question()
            answered.signal()
        }
        answered.wait()
        return answer!
    }
}
