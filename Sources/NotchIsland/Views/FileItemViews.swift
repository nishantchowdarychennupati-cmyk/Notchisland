import AppKit
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// Icons that are ready to draw.
///
/// What macOS hands over isn't a picture yet. It's made the first time it's drawn, which can take a quarter of a second for
/// each since macOS 26, and whoever draws it waits. So that happens here, in the background, and only the finished picture
/// is ever put on the screen.
enum ReadyIcon {
    /// A few at a time, those you're looking at before those you may look at later.
    private static let makers: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "notchisland.icons"
        queue.maxConcurrentOperationCount = 3
        return queue
    }()

    static func make(_ work: @escaping () -> NSImage?) async -> NSImage? {
        await withCheckedContinuation { done in
            let step = BlockOperation { done.resume(returning: autoreleasepool(invoking: work)) }
            step.queuePriority = .high
            step.qualityOfService = .userInitiated
            makers.addOperation(step)
        }
    }

    static func later(_ work: @escaping () -> Void) {
        let step = BlockOperation { autoreleasepool(invoking: work) }
        step.queuePriority = .low
        step.qualityOfService = .utility
        makers.addOperation(step)
    }

    static func of(file path: String, points: CGFloat = 64) -> NSImage? { ready(NSWorkspace.shared.icon(forFile: path), points: points) }

    static func ready(_ icon: NSImage, points: CGFloat = 64) -> NSImage? {
        let pixels = Int(points * 2), size = NSSize(width: points, height: points)
        var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        guard let source = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        // (Its own colours, unless they need more room than an ordinary picture has: those for bright HDR screens do.)
        let spaces = [source.colorSpace, CGColorSpace(name: CGColorSpace.displayP3), CGColorSpace(name: CGColorSpace.sRGB)].compactMap { $0 }
        for space in spaces where space.model == .rgb && !CGColorSpaceUsesExtendedRange(space) {
            guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { continue }
            context.interpolationQuality = .high
            context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
            if let image = context.makeImage() { return NSImage(cgImage: image, size: size) }
        }
        return NSImage(cgImage: source, size: size)
    }
}

/// A real preview of the file (photo, PDF page, video frame…) instead of a generic icon.
struct FileThumbnail: View {
    let url: URL
    var size: CGFloat = 46
    /// Takes all the room there is instead of a square of this size (a copied picture on its card).
    var fills = false
    @State private var image: NSImage?
    @State private var icon: NSImage?
    @State private var isLost = false

    /// Finder icons already looked up. Asking macOS for one can take a moment, so it happens once per
    /// file and off the main thread instead of on every redraw.
    private static let icons = NSCache<NSString, NSImage>()
    /// The pictures seen last, so a page that opens again starts with them instead of with plain icons.
    private static let pictures: NSCache<NSString, NSImage> = { let seen = NSCache<NSString, NSImage>(); seen.totalCostLimit = 24 << 20; return seen }()
    private var key: NSString { "\(url.path)@\(Int(size))" as NSString }

    /// The icon of a file you've seen here.
    static func known(_ url: URL) -> NSImage? { icons.object(forKey: url.path as NSString) }

    var body: some View {
        Group {
            if let image = image ?? Self.pictures.object(forKey: key) {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: fills ? 7 : size * 0.14, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    // (One that's tiny itself isn't blown up.)
                    .frame(maxWidth: fills ? max(image.size.width, 44) : nil, maxHeight: fills ? max(image.size.height, 44) : nil)
            } else if fills && !isLost {
                Color.clear
            } else if let icon = icon ?? Self.icons.object(forKey: url.path as NSString) {
                Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                // Until macOS hands over the real icon, never an empty space.
                Image(systemName: stand)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(size * 0.14)
            }
        }
        .frame(width: fills ? nil : size, height: fills ? nil : size)
        .frame(maxWidth: fills ? .infinity : nil, maxHeight: fills ? .infinity : nil)
        .task(id: url) { await load() }
    }

    private var stand: String {
        if url.pathExtension == "app" { return "app.fill" }
        return url.hasDirectoryPath && url.pathExtension.isEmpty ? "folder.fill" : "doc.fill"
    }

    private func load() async {
        let key = key
        image = Self.pictures.object(forKey: key)
        if let known = Self.icons.object(forKey: url.path as NSString) {
            icon = known
        } else {
            let path = url.path
            let found = await ReadyIcon.make { ReadyIcon.of(file: path) }
            if let found { Self.icons.setObject(found, forKey: path as NSString) }
            icon = found
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                   scale: scale, representationTypes: .thumbnail)
        let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        guard !Task.isCancelled else { return }
        guard let rep else { isLost = true; return }
        let picture = rep.nsImage
        Self.pictures.setObject(picture, forKey: key, cost: rep.cgImage.bytesPerRow * rep.cgImage.height)
        withAnimation(image == nil ? .easeOut(duration: 0.18) : nil) { image = picture }
    }
}

/// An app's icon, by bundle identifier or path, or the one of a kind of file. Finding an app and drawing its icon can take
/// macOS a while, so it's done once, in the background, and remembered.
struct AppIcon: View {
    var bundleID: String?
    var path: String?
    var type: UTType?
    /// The largest it's shown.
    var points: CGFloat = 64
    @State private var image: NSImage?
    private static let cache = NSCache<NSString, NSImage>()

    private var key: String { (path ?? bundleID ?? type?.identifier ?? "") + (points == 64 ? "" : "@\(points)") }

    /// Draws the icons of these apps and kinds of files ahead of time, so they're simply there when a page of them opens.
    static func warm(_ paths: [String]) { for path in paths { warm(path) { ReadyIcon.of(file: path) } } }
    static func warm(_ types: [UTType]) { for type in types { warm(type.identifier) { ReadyIcon.ready(NSWorkspace.shared.icon(for: type)) } } }

    private static func warm(_ key: String, _ work: @escaping () -> NSImage?) {
        ReadyIcon.later { if cache.object(forKey: key as NSString) == nil, let icon = work() { cache.setObject(icon, forKey: key as NSString) } }
    }

    var body: some View {
        Group {
            if let image = image ?? Self.cache.object(forKey: key as NSString) {
                // (Otherwise only every fifth point of it would be seen in a small one, and the thin red line on TextEdit's sheet isn't among them.)
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white.opacity(0.08)).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: image == nil)
        .task(id: key) {
            if let known = Self.cache.object(forKey: key as NSString) { image = known; return }
            let (path, bundleID, type, points) = (path, bundleID, type, points)
            let found = await ReadyIcon.make {
                if let type { return ReadyIcon.ready(NSWorkspace.shared.icon(for: type), points: points) }
                let file = path ?? bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
                return file.flatMap { ReadyIcon.of(file: $0, points: points) }
            }
            if let found { Self.cache.setObject(found, forKey: key as NSString) }
            image = found
        }
    }
}

/// Right-click actions for a file on the shelf or in the basket.
struct FileActionsMenu: View {
    let url: URL
    let shelf: ShelfStore
    var model: IslandModel?
    var onRemove: (() -> Void)?
    var removeTitle = "Remove from Shelf"

    var body: some View {
        Button("Open") { Front.open(url) }
        Button("Quick Look") { FileTools.quickLook([url]) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Divider()
        Button("Copy") { FileDrag.copy([url]) }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(url.path, forType: .string)
        }
        Button("Share…") { FileTools.share([url]) }
        Button("Rename…") {
            if let renamed = FileTools.rename(url) { shelf.replace(url, with: renamed) }
        }
        if FileTools.isImage(url) { Button("Pin to the Screen") { PinBoard.shared.pin(url) } }
        Divider()
        if let model {
            Button("Convert…") { model.pickFormat(for: [url]) }
            if FileKind(url) == .photo {
                Button("Edit Photo…") { PhotoEditor.open(url) }
                Button("Mark Up…") { PhotoEditor.open(url, .marks) }
            }
            if FileKind(url) == .pdf { Button("Arrange Pages…") { PageArranger.open(url) } }
        }
        if FileTools.isVideo(url) {
            Menu("Fit to Size") {
                ForEach([(10.0, "10 MB · Discord"), (16, "16 MB · WhatsApp"), (25, "25 MB · Email"), (50, "50 MB"), (100, "100 MB")], id: \.0) { mb, title in
                    Button(title) {
                        model?.showPeek(.info(symbol: "film.stack", text: "Fitting to \(Int(mb)) MB…"), for: 3)
                        FileTools.compressVideo(url, toMegabytes: mb, shelf: shelf) { result in
                            model?.showPeek(.info(symbol: result == nil ? "xmark.circle.fill" : "checkmark.circle.fill", text: result == nil ? "Couldn't compress" : "\(Int(mb)) MB copy added"), for: 2.5)
                        }
                    }
                }
            }
        }
        Divider()
        Button("AirDrop") { shelf.airDrop([url]) }
        Button("Upload & Copy Link…") {
            guard FileTools.confirmQuickshare(url) else { return }
            model?.showPeek(.info(symbol: "icloud.and.arrow.up", text: "Uploading…"), for: 30)
            FileTools.quickshare(url) { link in
                model?.showPeek(.info(symbol: link == nil ? "xmark.icloud.fill" : "link",
                                      text: link == nil ? "Upload failed" : "Link copied"), for: 2.5)
            }
        }
        if let onRemove {
            Divider()
            Button(removeTitle, action: onRemove)
        }
    }
}
