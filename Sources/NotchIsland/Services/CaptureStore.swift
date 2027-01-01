import AppKit
import QuickLookThumbnailing

struct CaptureItem: Identifiable, Equatable {
    let url: URL
    let isVideo: Bool
    let date: Date
    var id: URL { url }
}

/// Recent photos and videos taken with NotchIsland, with thumbnails.
final class CaptureStore: ObservableObject {
    @Published private(set) var items: [CaptureItem] = []
    @Published private(set) var thumbnails: [URL: NSImage] = [:]

    private static let photoTypes: Set<String> = ["jpg", "jpeg", "heic", "png", "tiff", "pdf"]
    private static let videoTypes: Set<String> = ["mov", "mp4", "m4v"]

    /// What's been taken, newest first.
    static func list(_ folders: URL...) -> [CaptureItem] {
        Set(folders).flatMap { folder in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? [] }.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard photoTypes.contains(ext) || videoTypes.contains(ext) else { return nil }
            return CaptureItem(url: url, isVideo: videoTypes.contains(ext), date: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    func reload(photoFolder: URL, videoFolder: URL) {
        DispatchQueue.global(qos: .utility).async {
            let recent = Array(Self.list(photoFolder, videoFolder).prefix(12))
            DispatchQueue.main.async {
                self.items = recent
                recent.forEach { self.makeThumbnail($0.url) }
            }
        }
    }

    func add(_ url: URL, isVideo: Bool) {
        items.removeAll { $0.url == url }
        items.insert(CaptureItem(url: url, isVideo: isVideo, date: Date()), at: 0)
        if items.count > 12 { items.removeLast(items.count - 12) }
        makeThumbnail(url)
    }

    func moveToTrash(_ item: CaptureItem) {
        NSWorkspace.shared.recycle([item.url]) { _, _ in }
        items.removeAll { $0 == item }
        thumbnails[item.url] = nil
    }

    private func makeThumbnail(_ url: URL) {
        guard thumbnails[url] == nil else { return }
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 96, height: 96),
                                                   scale: 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, _ in
            guard let image = representation?.nsImage else { return }
            DispatchQueue.main.async { self?.thumbnails[url] = image }
        }
    }
}
