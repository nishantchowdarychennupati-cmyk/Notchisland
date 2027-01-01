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
    static func list(_ folders: [URL]) -> [CaptureItem] {
        Set(folders).flatMap { folder in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? [] }.compactMap { url in
            let ext = url.pathExtension.lowercased()
            guard photoTypes.contains(ext) || videoTypes.contains(ext) else { return nil }
            return CaptureItem(url: url, isVideo: videoTypes.contains(ext), date: (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
    }

    /// The newest screenshot, whoever took it: this app, or macOS with its own keys (⇧⌘3, ⇧⌘4, ⇧⌘5). `own`: where this one keeps them.
    /// (Not on the main queue: macOS may first want to know from you whether the Desktop can be read.)
    static func lastScreenshot(_ own: URL) -> URL? {
        let chosen = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
        let apples = chosen.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) } ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        return list([own, apples].compactMap { $0 }).first { FileKind($0.url) == .photo && isScreenshot($0.url) }?.url
    }

    /// (The camera's photos lie in the same folder, and anything at all on the Desktop. macOS marks what it has taken, in every language.)
    private static func isScreenshot(_ file: URL) -> Bool {
        file.lastPathComponent.hasPrefix("Screenshot") || getxattr(file.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    func reload(photoFolder: URL, videoFolder: URL) {
        DispatchQueue.global(qos: .utility).async {
            let recent = Array(Self.list([photoFolder, videoFolder]).prefix(12))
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
