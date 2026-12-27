import Foundation

/// How fast the internet connection is, measured with macOS's own tool (`networkQuality`). Takes about 15 seconds.
enum SpeedTest {
    struct Result: Equatable {
        /// Megabits per second.
        var down: Double
        var up: Double

        var text: String { "↓ \(Self.words(down))   ↑ \(Self.words(up))" }

        static func words(_ megabits: Double) -> String {
            if megabits >= 1000 { return String(format: "%.1f Gbps", megabits / 1000) }
            return String(format: megabits < 10 ? "%.1f Mbps" : "%.0f Mbps", megabits)
        }

        /// The numbers, and on the next line what they mean.
        var report: String { text + "\n" + verdict }

        /// In words that mean something.
        var verdict: String {
            switch down {
            case ..<3: return "Slow: pages and music, with some waiting"
            case ..<15: return "Enough for calls and HD video"
            case ..<60: return "Good for 4K video"
            case ..<300: return "Fast, also for several people at once"
            default: return "Very fast"
            }
        }
    }

    struct Failure: LocalizedError {
        var errorDescription: String? { "Couldn’t measure the connection. Is this Mac online?" }
    }

    static func run() async throws -> Result {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                let tool = Process(), output = Pipe()
                tool.executableURL = URL(fileURLWithPath: "/usr/bin/networkQuality")
                tool.arguments = ["-c"]
                tool.standardOutput = output
                tool.standardError = FileHandle.nullDevice
                guard (try? tool.run()) != nil else { return done.resume(throwing: Failure()) }
                // Offline it can take very long to give up.
                let limit = DispatchWorkItem { if tool.isRunning { tool.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 45, execute: limit)
                let data = output.fileHandleForReading.readDataToEndOfFile()
                tool.waitUntilExit()
                limit.cancel()
                if let result = read(data) { done.resume(returning: result) } else { done.resume(throwing: Failure()) }
            }
        }
    }

    /// The tool's report, in bits per second.
    static func read(_ data: Data) -> Result? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let down = (json["dl_throughput"] as? NSNumber)?.doubleValue, down > 0 else { return nil }
        return Result(down: down / 1_000_000, up: ((json["ul_throughput"] as? NSNumber)?.doubleValue ?? 0) / 1_000_000)
    }
}
