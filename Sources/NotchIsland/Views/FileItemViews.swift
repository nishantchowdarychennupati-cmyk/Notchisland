import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Icons that are ready to draw.
///
/// macOS hands over an icon as a bundle of sizes and only unpacks it the first time it's drawn, which would be on
/// the main thread, in the middle of an animation. Drawing it once here, in the background, avoids that.
enum ReadyIcon {
    static func of(file path: String, points: CGFloat = 64) -> NSImage { ready(NSWorkspace.shared.icon(forFile: path), points: points) }

    static func ready(_ icon: NSImage, points: CGFloat = 64) -> NSImage {
        let pixels = Int(points * 2)
        var rect = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        guard let source = icon.cgImage(forProposedRect: &rect, context: nil, hints: nil),
              let space = source.colorSpace?.model == .rgb ? source.colorSpace : CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return icon }
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let image = context.makeImage() else { return icon }
        return NSImage(cgImage: image, size: NSSize(width: points, height: points))
    }
}

/// A real preview of the file (photo, PDF page, video frame…) instead of a generic icon.
struct FileThumbnail: View {
    let url: URL
    var size: CGFloat = 46
    @State private var image: NSImage?
    @State private var icon: NSImage?

    /// Finder icons already looked up. Asking macOS for one can take a moment, so it happens once per
    /// file and off the main thread instead of on every redraw.
    private static let icons = NSCache<NSString, NSImage>()

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.14, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            } else if let icon = icon ?? Self.icons.object(forKey: url.path as NSString) {
                Image(nsImage: icon).resizable()
            } else {
                // Until macOS hands over the real icon, never an empty space.
                Image(systemName: stand)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(.white.opacity(0.35))
                    .padding(size * 0.14)
            }
        }
        .frame(width: size, height: size)
        .task(id: url) { await load() }
    }

    private var stand: String {
        if url.pathExtension == "app" { return "app.fill" }
        return url.hasDirectoryPath && url.pathExtension.isEmpty ? "folder.fill" : "doc.fill"
    }

    private func load() async {
        if let known = Self.icons.object(forKey: url.path as NSString) {
            icon = known
        } else {
            let path = url.path
            let found = await Task.detached(priority: .userInitiated) { ReadyIcon.of(file: path) }.value
            Self.icons.setObject(found, forKey: path as NSString)
            icon = found
        }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size),
                                                   scale: scale, representationTypes: .thumbnail)
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            image = rep.nsImage
        }
    }
}

/// An app's icon, by bundle identifier or path. Finding an app and drawing its icon can take macOS a
/// while, so it's done once, in the background, and remembered.
struct AppIcon: View {
    var bundleID: String?
    var path: String?
    @State private var image: NSImage?
    private static let cache = NSCache<NSString, NSImage>()

    private var key: String { path ?? bundleID ?? "" }

    /// Draws the icons of these apps ahead of time, one after the other, so they're simply there when a page of them opens.
    static func warm(_ paths: [String]) {
        DispatchQueue.global(qos: .utility).async {
            for path in paths where cache.object(forKey: path as NSString) == nil {
                autoreleasepool { cache.setObject(ReadyIcon.of(file: path), forKey: path as NSString) }
            }
        }
    }

    var body: some View {
        Group {
            if let image = image ?? Self.cache.object(forKey: key as NSString) {
                Image(nsImage: image).resizable()
            } else {
                RoundedRectangle(cornerRadius: 4, style: .continuous).fill(.white.opacity(0.08)).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: image == nil)
        .task(id: key) {
            if let known = Self.cache.object(forKey: key as NSString) { image = known; return }
            let (path, bundleID) = (path, bundleID)
            let found = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                let file = path ?? bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
                return file.map { ReadyIcon.of(file: $0) }
            }.value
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
        Button("Open") { NSWorkspace.shared.open(url) }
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
            if FileKind(url) == .photo { Button("Edit Photo…") { PhotoEditor.open(url) } }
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
