import Foundation

/// Watches one folder; files that newly appear in it are handed to `onNewFiles` (e.g. to put new
/// screenshots or downloads straight onto the shelf). Uses a kernel vnode event, not polling.
///
/// It works on a queue of its own: a folder on another computer can take its time to answer, and before the Desktop or Downloads are read
/// macOS may want to ask you first.
final class FolderWatcher {
    /// Called on the main queue.
    var onNewFiles: (([URL]) -> Void)?

    private let queue = DispatchQueue(label: "notchisland.folder", qos: .utility)
    // (These only in that queue.)
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var folder: URL?
    private var pending: DispatchWorkItem?

    func watch(_ path: String) {
        let url = path.isEmpty ? nil : URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        queue.async { [weak self] in
            guard let self, url != folder else { return }
            source?.cancel()
            pending?.cancel()
            (source, folder, known) = (nil, nil, [])
            guard let url else { return }
            let descriptor = open(url.path, O_EVTONLY)
            guard descriptor >= 0 else { return }
            folder = url
            known = list(url)
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename], queue: queue)
            source.setEventHandler { [weak self] in self?.changed() }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            self.source = source
        }
    }

    /// Files are often written in several steps (e.g. a download's temporary name), so wait a moment.
    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let folder else { return }
            let now = list(folder), added = now.subtracting(known)
            known = now
            let urls = added.sorted().map { folder.appendingPathComponent($0) }
                .filter { !["crdownload", "download", "part", "tmp"].contains($0.pathExtension.lowercased()) }
            if !urls.isEmpty { DispatchQueue.main.async { self.onNewFiles?(urls) } }
        }
        pending = work
        queue.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func list(_ url: URL) -> Set<String> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { !$0.hasPrefix(".") })
    }
}
