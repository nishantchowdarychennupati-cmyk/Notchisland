import Foundation

/// Watches one folder; files that newly appear in it are handed to `onNewFiles` (e.g. to put new
/// screenshots or downloads straight onto the shelf). Uses a kernel vnode event, not polling.
final class FolderWatcher {
    var onNewFiles: (([URL]) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var descriptor: Int32 = -1
    private var known: Set<String> = []
    private var folder: URL?
    private var pending: DispatchWorkItem?

    func watch(_ path: String) {
        let url = path.isEmpty ? nil : URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        guard url != folder else { return }
        stop()
        guard let url else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }
        folder = url
        descriptor = fd
        known = Set(list(url))
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { [weak self] in self?.changed() }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
        descriptor = -1
        folder = nil
        known = []
    }

    /// Files are often written in several steps (e.g. a download's temporary name), so wait a moment.
    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let folder = self.folder else { return }
            let now = Set(self.list(folder))
            let added = now.subtracting(self.known)
            self.known = now
            let urls = added.sorted().map { folder.appendingPathComponent($0) }
                .filter { !["crdownload", "download", "part", "tmp"].contains($0.pathExtension.lowercased()) }
            if !urls.isEmpty { self.onNewFiles?(urls) }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func list(_ url: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { !$0.hasPrefix(".") }
    }
}
