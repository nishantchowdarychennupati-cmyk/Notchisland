import Foundation

/// Things that take a moment to draw come one after another, so that the page they're on is there at once and can be used
/// meanwhile.
@MainActor final class Turns {
    static let shared = Turns()

    private final class Ticket {
        var go: CheckedContinuation<Void, Never>?
    }

    private var line: [Ticket] = []
    private var isCalling = false

    /// Comes back when it's your turn, or at once when your task has been cancelled. (So look whether it has.)
    func next() async {
        let ticket = Ticket()
        await withTaskCancellationHandler {
            await withCheckedContinuation { go in
                ticket.go = go
                line.append(ticket)
                call(after: 0.01)
            }
        } onCancel: {
            Task { @MainActor in self.leave(ticket) }
        }
    }

    private func leave(_ ticket: Ticket) {
        guard let place = line.firstIndex(where: { $0 === ticket }) else { return }
        line.remove(at: place).go?.resume()
    }

    private func call(after seconds: TimeInterval) {
        guard !isCalling, !line.isEmpty else { return }
        isCalling = true
        let due = ProcessInfo.processInfo.systemUptime + seconds
        MainLoop.perform(after: seconds) { [self] in
            isCalling = false
            // The one before took its time: then there's as much for clicks and keys before the next one.
            let late = ProcessInfo.processInfo.systemUptime - due
            if late > 0.012, seconds < 0.011 { return call(after: min(late, 0.08)) }
            guard !line.isEmpty else { return }
            line.removeFirst().go?.resume()
            call(after: 0.01)
        }
    }
}
