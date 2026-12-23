import Foundation

/// The files you've opened or saved lately, from Spotlight. The search runs only while they're on screen.
final class RecentFiles: ObservableObject {
    @Published private(set) var files: [URL] = []

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard query == nil else { return }
        let query = NSMetadataQuery()
        let since = Date().addingTimeInterval(-14 * 86_400) as NSDate
        query.predicate = NSPredicate(format: "(kMDItemLastUsedDate >= %@ || kMDItemFSContentChangeDate >= %@) && kMDItemContentTypeTree == 'public.data' && kMDItemContentType != 'com.apple.application-bundle'", since, since)
        query.sortDescriptors = [NSSortDescriptor(key: "kMDItemLastUsedDate", ascending: false)]
        // The folders people keep their own files in, not caches and libraries.
        let home = FileManager.default.homeDirectoryForCurrentUser
        query.searchScopes = ["Desktop", "Documents", "Downloads", "Movies", "Pictures", "Music"].map { home.appendingPathComponent($0) }
        query.notificationBatchingInterval = 1
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in self?.collect() })
        }
        query.start()
        self.query = query
    }

    func stop() {
        query?.stop()
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    private func collect() {
        guard let query else { return }
        query.disableUpdates()
        defer { query.enableUpdates() }
        var found: [(url: URL, date: Date)] = []
        for i in 0..<min(query.resultCount, 60) {
            guard let item = query.result(at: i) as? NSMetadataItem, let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  !path.contains("/."), !path.contains(".photoslibrary"), !path.contains("/node_modules/"), !path.contains(".musiclibrary") else { continue }
            let used = item.value(forAttribute: "kMDItemLastUsedDate") as? Date, changed = item.value(forAttribute: "kMDItemFSContentChangeDate") as? Date
            found.append((URL(fileURLWithPath: path), max(used ?? .distantPast, changed ?? .distantPast)))
        }
        let list = found.sorted { $0.date > $1.date }.prefix(14).map(\.url)
        if files != list { files = list }
    }
}
