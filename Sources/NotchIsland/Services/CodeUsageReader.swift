import Foundation

/// Today's Claude Code usage, added up from the logs it keeps in ~/.claude/projects. Only what's new since the
/// last look is read, in the background, and only while the Code tab is on screen.
final class CodeUsageReader: ObservableObject {
    struct Model: Identifiable, Equatable {
        let name: String
        var tokens: Int
        var dollars: Double
        var id: String { name }
    }

    @Published private(set) var models: [Model] = []
    @Published private(set) var replies = 0
    /// Some usage came from a model whose price isn't known, so the total is a little low.
    @Published private(set) var incomplete = false

    var tokens: Int { models.reduce(0) { $0 + $1.tokens } }
    var dollars: Double { models.reduce(0) { $0 + $1.dollars } }

    private let queue = DispatchQueue(label: "notchisland.codeusage", qos: .utility)
    private var offsets: [String: UInt64] = [:]
    private var seen: [String: CodeCost.Entry] = [:]
    private var day = Date.distantPast
    private var readAt = Date.distantPast

    func refresh() {
        guard Date().timeIntervalSince(readAt) > 20 else { return }
        readAt = Date()
        queue.async { [weak self] in self?.read() }
    }

    private func read() {
        let today = Calendar.current.startOfDay(for: Date())
        if today != day {
            day = today
            offsets.removeAll()
            seen.removeAll()
        }
        let root = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/projects")
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let values = try? file.resourceValues(forKeys: Set(keys)), let changed = values.contentModificationDate, changed >= today else { continue }
            let size = UInt64(values.fileSize ?? 0), from = offsets[file.path] ?? 0
            guard size > from else { continue }
            offsets[file.path] = readLines(of: file, from: from)
        }
        var totals: [String: Model] = [:]
        var unknown = false
        for entry in seen.values {
            let name = CodeCost.name(entry.model), cost = CodeCost.dollars(entry)
            if cost == nil { unknown = true }
            totals[name, default: Model(name: name, tokens: 0, dollars: 0)].tokens += entry.tokens
            totals[name]?.dollars += cost ?? 0
        }
        let list = totals.values.sorted { $0.dollars > $1.dollars }, count = seen.count
        DispatchQueue.main.async {
            if self.models != list { self.models = list }
            if self.replies != count { self.replies = count }
            if self.incomplete != unknown { self.incomplete = unknown }
        }
    }

    /// Reads whole lines from an offset, a chunk at a time, so a log of hundreds of megabytes doesn't fill the memory.
    /// Returns where to carry on next time.
    private func readLines(of file: URL, from start: UInt64) -> UInt64 {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return start }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: start)) != nil else { return start }
        var done = start, rest = Data()
        let marker = Data("\"usage\"".utf8)
        while true {
            let more = autoreleasepool { () -> Bool in
                guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                rest.append(chunk)
                var position = rest.startIndex
                while let end = rest[position...].firstIndex(of: 0x0A) {
                    let line = rest[position..<end]
                    if line.range(of: marker) != nil, let entry = CodeCost.entry(from: Data(line)), entry.time >= day { seen[entry.id] = entry }
                    done += UInt64(line.count + 1)
                    position = rest.index(after: end)
                }
                rest = Data(rest[position...])
                return true
            }
            if !more { break }
        }
        return done
    }
}
