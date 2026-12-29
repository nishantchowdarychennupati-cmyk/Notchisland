import AppKit

/// Looks in on the main thread once a second. If it's stuck, what it was doing is written down (it stays on this Mac), and
/// if it doesn't come back the island starts afresh instead of sitting there frozen.
final class Watchdog {
    static let shared = Watchdog()
    static let report = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Logs/NotchIsland/frozen.txt")

    private let queue = DispatchQueue(label: "notchisland.watchdog", qos: .utility)
    private var timer: DispatchSourceTimer?
    /// (Only touched on `queue`.) Looks in a row without an answer: by count, so a Mac that slept isn't taken for a stuck island.
    private var missed = 0
    private var isWaiting = false

    func start() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 10, repeating: 1, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in self?.look() }
        timer.resume()
        self.timer = timer
        // For trying it out: defaults write local.notchisland.app pretendFreeze -bool YES
        if UserDefaults.standard.bool(forKey: "pretendFreeze") {
            UserDefaults.standard.removeObject(forKey: "pretendFreeze")
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { Thread.sleep(forTimeInterval: 90) }
        }
    }

    private func look() {
        guard isWaiting else {
            missed = 0
            isWaiting = true
            // (Not by way of the main queue: that waits as long as a menu or a question is open, which is no reason to worry.)
            MainLoop.perform { [weak self] in self?.queue.async { self?.isWaiting = false } }
            return
        }
        missed += 1
        if missed == 3 { writeDown() }
        if missed == 20 { startAfresh() }
    }

    private func writeDown() {
        try? FileManager.default.createDirectory(at: Self.report.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tool = Process()
        tool.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
        tool.arguments = ["\(ProcessInfo.processInfo.processIdentifier)", "1", "-mayDie", "-file", Self.report.path]
        tool.standardOutput = FileHandle.nullDevice
        tool.standardError = FileHandle.nullDevice
        try? tool.run()
    }

    private func startAfresh() {
        let now = Date().timeIntervalSince1970, key = "startedAfresh", last = UserDefaults.standard.double(forKey: key)
        UserDefaults.standard.set(now, forKey: key)
        // Stuck again straight away: then it only makes way.
        if now - last > 180 {
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
            try? shell.run()
        }
        UserDefaults.standard.synchronize()
        _exit(1)
    }
}
