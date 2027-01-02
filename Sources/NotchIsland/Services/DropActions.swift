import AppKit
import PDFKit

/// What can happen to files dropped on the island (the drop zones). Choose and order them in Settings.
enum DropAction: String, CaseIterable, Identifiable {
    case shelf, airdrop, zip, pdf, jpeg, png, move, open, rename, lock, scrub, link, vault
    var id: Self { self }

    var title: String {
        switch self {
        case .shelf: return "Keep on Shelf"
        case .airdrop: return "AirDrop"
        case .zip: return "Compress"
        case .pdf: return "Make a PDF"
        case .jpeg: return "Convert to JPEG"
        case .png: return "Convert to PNG"
        case .move: return "Move to Folder"
        case .open: return "Open"
        case .rename: return "Rename"
        case .lock: return "Encrypt"
        case .scrub: return "Clean Photos"
        case .link: return "Share Link"
        case .vault: return "Private Vault"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: return "tray.and.arrow.down.fill"
        case .airdrop: return "dot.radiowaves.left.and.right"
        case .zip: return "doc.zipper"
        case .pdf: return "doc.richtext"
        case .jpeg: return "photo"
        case .png: return "photo.on.rectangle"
        case .move: return "folder.fill"
        case .open: return "arrow.up.forward.app"
        case .rename: return "character.cursor.ibeam"
        case .lock: return "lock.doc.fill"
        case .scrub: return "location.slash.fill"
        case .link: return "link.badge.plus"
        case .vault: return "lock.square.stack.fill"
        }
    }

    /// Runs the action. Results (a zip, converted images) are added to the shelf and shown in Finder.
    static func perform(_ action: DropAction, urls: [URL], prefs: Preferences, shelf: ShelfStore) {
        guard !urls.isEmpty else { return }
        switch action {
        case .shelf:
            shelf.add(urls)
        case .airdrop:
            shelf.airDrop(urls)
        case .open:
            urls.forEach { Front.open($0) }
        case .rename: RenameDesk.show(urls)
        case .lock: SafeFiles.lock(urls)
        case .scrub: SafeFiles.clean(urls)
        case .link: ShareLinks.make(urls)
        case .vault: Passwords.shared.store(urls)
        case .zip:
            run { compress(urls) } then: { result in finish([result], shelf: shelf) }
        case .pdf:
            run { combine(urls) } then: { result in
                if result == nil { NSSound.beep() }
                finish([result], shelf: shelf)
            }
        case .jpeg, .png:
            let format = action == .jpeg ? "jpeg" : "png"
            run { urls.compactMap { convert($0, to: format) } } then: { results in finish(results, shelf: shelf) }
        case .move:
            let folder = prefs.moveFolder.isEmpty
                ? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first!
                : URL(fileURLWithPath: prefs.moveFolder, isDirectory: true)
            run { urls.compactMap { move($0, to: folder) } } then: { results in
                if !results.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(results) }
            }
        }
    }

    static func run<T>(_ work: @escaping () -> T, then done: @escaping (T) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async { done(result) }
        }
    }

    static func finish(_ results: [URL?], shelf: ShelfStore) {
        let made = results.compactMap { $0 }
        guard !made.isEmpty else { return }
        shelf.add(made)
        NSWorkspace.shared.activateFileViewerSelecting(made)
    }

    /// Where results go: next to the originals, or the shelf's folder for dropped photos/links.
    static func outputFolder(for url: URL) -> URL {
        let parent = url.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : ShelfStore.inbox
    }

    /// Where a picture from the clipboard would be if it were a file, and what it would be called.
    static var clipboardPlace: URL {
        let form = DateFormatter()
        form.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? ShelfStore.inbox
        return unique(folder.appendingPathComponent("Clipboard \(form.string(from: Date())).png"))
    }

    static func unique(_ url: URL) -> URL {
        var candidate = url
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = url.deletingPathExtension().lastPathComponent
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(base) \(n)")
            if !url.pathExtension.isEmpty { candidate.appendPathExtension(url.pathExtension) }
            n += 1
        }
        return candidate
    }

    static func tool(_ path: String, _ args: [String], in directory: URL? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if let directory { process.currentDirectoryURL = directory }
        // (Not a pipe: with nobody reading it, a tool with a lot to say would wait forever.)
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    private static func compress(_ urls: [URL]) -> URL? {
        let first = urls[0]
        let folder = outputFolder(for: first)
        if urls.count == 1 {
            let destination = unique(folder.appendingPathComponent(first.lastPathComponent).appendingPathExtension("zip"))
            return tool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", first.path, destination.path]) ? destination : nil
        }
        // Several files: gather them in a temporary folder, then zip that.
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland Archive \(UUID().uuidString.prefix(6))")
        let named = staging.appendingPathComponent("Archive")
        try? FileManager.default.createDirectory(at: named, withIntermediateDirectories: true)
        // (Two files of the same name from different folders both go in.)
        for url in urls { try? FileManager.default.copyItem(at: url, to: unique(named.appendingPathComponent(url.lastPathComponent))) }
        let destination = unique(folder.appendingPathComponent("Archive.zip"))
        let ok = tool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", named.path, destination.path])
        try? FileManager.default.removeItem(at: staging)
        return ok ? destination : nil
    }

    static func canBePage(_ url: URL) -> Bool { url.pathExtension.lowercased() == "pdf" || FileTools.isImage(url) }

    /// Pictures and PDFs, one after the other in the order they were dropped, as one PDF. Anything else is skipped.
    static func combine(_ urls: [URL]) -> URL? {
        let result = PDFDocument()
        for url in urls {
            autoreleasepool {
                if let pdf = PDFDocument(url: url) {
                    for index in 0..<pdf.pageCount { if let page = pdf.page(at: index) { result.insert(page, at: result.pageCount) } }
                } else if FileTools.isImage(url), let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 {
                    // About the size of a sheet of paper, however many pixels the photo has.
                    let long = max(image.size.width, image.size.height), scale = min(1, 842 / long)
                    let box = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                    let options: [PDFPage.ImageInitializationOption: Any] = [.mediaBox: box, .compressionQuality: 0.85, .upscaleIfSmaller: true]
                    if let page = PDFPage(image: image, options: options) { result.insert(page, at: result.pageCount) }
                }
            }
        }
        guard result.pageCount > 0, let first = urls.first else { return nil }
        let name = urls.count == 1 ? first.deletingPathExtension().lastPathComponent : "Combined"
        let destination = unique(outputFolder(for: first).appendingPathComponent(name).appendingPathExtension("pdf"))
        return result.write(to: destination) ? destination : nil
    }

    private static func convert(_ url: URL, to format: String) -> URL? {
        let ext = format == "jpeg" ? "jpg" : "png"
        // Already is one: it's kept as it is.
        guard url.pathExtension.lowercased() != ext, !(ext == "jpg" && url.pathExtension.lowercased() == "jpeg") else { return url }
        let destination = unique(outputFolder(for: url).appendingPathComponent(url.deletingPathExtension().lastPathComponent).appendingPathExtension(ext))
        return tool("/usr/bin/sips", ["-s", "format", format, url.path, "--out", destination.path]) ? destination : nil
    }

    private static func move(_ url: URL, to folder: URL) -> URL? {
        let destination = unique(folder.appendingPathComponent(url.lastPathComponent))
        do {
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}
