import Foundation

/// What a conversion has to know while it's running, and how it tells how far it is.
final class Work {
    /// How big and how good pictures become, and the words some of it needs. Your choices are in Settings → Convert.
    struct Options {
        var quality = 0.9
        var longSide: Int?
        /// For a watermark.
        var words = ""
        /// To translate into ("de").
        var language = Locale.current.language.languageCode?.identifier ?? "en"
        /// Asks for a password (`true`: the last one was wrong); nil when you'd rather not.
        var password: (_ again: Bool) -> String? = { _ in nil }
    }

    let options: Options
    private let lock = NSLock()
    private var cancelled = false
    private var parts: [Double]
    private var taken: Set<String> = []
    private let isPart: (Work, Int)?
    /// Called often, on whatever queue the work is on.
    var onStep: ((Double) -> Void)?

    init(options: Options = Options(), count: Int = 1) { (self.options, parts, isPart) = (options, Array(repeating: 0, count: max(count, 1)), nil) }
    private init(_ whole: Work, _ index: Int) { (options, parts, isPart) = (whole.options, [0], (whole, index)) }

    /// The share of one of several files.
    func part(_ index: Int) -> Work { Work(self, index) }

    var isCancelled: Bool {
        if let isPart { return isPart.0.isCancelled }
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() { lock.lock(); cancelled = true; lock.unlock() }

    func check() throws { if isCancelled { throw CancellationError() } }

    /// How far this part is, from 0 to 1.
    func step(_ fraction: Double) {
        let fraction = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        if let (whole, index) = isPart { return whole.set(index, fraction) }
        set(0, fraction)
    }

    private func set(_ index: Int, _ fraction: Double) {
        lock.lock()
        parts[index] = max(parts[index], fraction)
        let all = parts.reduce(0, +) / Double(parts.count)
        lock.unlock()
        onStep?(all)
    }

    /// Where a result goes: beside the original, under a name nothing has yet.
    func place(for source: URL, name: String? = nil, ending: String) -> URL {
        if let isPart { return isPart.0.place(for: source, name: name, ending: ending) }
        lock.lock()
        defer { lock.unlock() }
        let folder = DropAction.outputFolder(for: source), base = name ?? source.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let file = folder.appendingPathComponent(n == 1 ? base : "\(base) \(n)"), full = ending.isEmpty ? file : file.appendingPathExtension(ending)
            // (Several files at once mustn't pick the same name.)
            if !taken.contains(full.path.lowercased()), !FileManager.default.fileExists(atPath: full.path) { taken.insert(full.path.lowercased()); return full }
            n += 1
        }
    }
}
