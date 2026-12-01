import Foundation

/// Download progress for Safari, Chrome and other browsers, using the same progress reports
/// Finder shows on files in Downloads. Event-driven: nothing runs while nothing is downloading.
final class DownloadMonitor: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: ObjectIdentifier
        var name: String
        var fraction: Double
    }

    @Published private(set) var items: [Item] = []

    /// Called with the finished file.
    var onFinished: ((URL) -> Void)?

    private var subscriber: Any?
    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var urls: [ObjectIdentifier: URL] = [:]

    var overallFraction: Double? {
        items.isEmpty ? nil : items.map(\.fraction).reduce(0, +) / Double(items.count)
    }

    func start() {
        guard subscriber == nil,
              let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        else { return }
        subscriber = Progress.addSubscriber(forFileURL: downloads) { [weak self] progress in
            self?.track(progress)
            return { [weak self] in self?.untrack(progress) }
        }
    }

    func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        observations.removeAll()
        urls.removeAll()
        DispatchQueue.main.async { self.items.removeAll() }
    }

    private func track(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        let url = progress.fileURL ?? (progress.userInfo[.fileURLKey] as? URL)
        let observation = progress.observe(\.fractionCompleted, options: [.initial, .new]) { [weak self] p, _ in
            let fraction = p.fractionCompleted
            DispatchQueue.main.async { self?.update(id, url: url, fraction: fraction) }
        }
        DispatchQueue.main.async {
            self.observations[id] = observation
            if let url { self.urls[id] = url }
        }
    }

    private func untrack(_ progress: Progress) {
        let id = ObjectIdentifier(progress)
        let finished = progress.fractionCompleted >= 0.999 || progress.isFinished
        DispatchQueue.main.async {
            self.observations[id] = nil
            let url = self.urls.removeValue(forKey: id)
            self.items.removeAll { $0.id == id }
            if finished, let url { self.reportFinished(url) }
        }
    }

    private func update(_ id: ObjectIdentifier, url: URL?, fraction: Double) {
        let name = Self.cleanName(url)
        if let index = items.firstIndex(where: { $0.id == id }) {
            // Only publish visible changes (whole percent) to keep redraws rare.
            if Int(items[index].fraction * 100) != Int(fraction * 100) { items[index].fraction = fraction }
        } else {
            items.append(Item(id: id, name: name, fraction: fraction))
        }
    }

    private func reportFinished(_ url: URL) {
        // Browsers rename "file.crdownload" / "file.download" once finished.
        var final = url
        for ext in ["crdownload", "download", "part"] where url.pathExtension == ext {
            final = url.deletingPathExtension()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if FileManager.default.fileExists(atPath: final.path) { self.onFinished?(final) }
        }
    }

    private static func cleanName(_ url: URL?) -> String {
        guard var url else { return "Download" }
        if ["crdownload", "download", "part"].contains(url.pathExtension) { url = url.deletingPathExtension() }
        return url.lastPathComponent
    }
}
