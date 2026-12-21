import AppKit

/// What can happen to files dropped on the island (the drop zones). Choose and order them in Settings.
enum DropAction: String, CaseIterable, Identifiable {
    case shelf, airdrop, zip, jpeg, png, move, open
    var id: Self { self }

    var title: String {
        switch self {
        case .shelf: return "Keep on Shelf"
        case .airdrop: return "AirDrop"
        case .zip: return "Compress"
        case .jpeg: return "Convert to JPEG"
        case .png: return "Convert to PNG"
        case .move: return "Move to Folder"
        case .open: return "Open"
        }
    }

    var symbol: String {
        switch self {
        case .shelf: return "tray.and.arrow.down.fill"
        case .airdrop: return "dot.radiowaves.left.and.right"
        case .zip: return "doc.zipper"
        case .jpeg: return "photo"
        case .png: return "photo.on.rectangle"
        case .move: return "folder.fill"
        case .open: return "arrow.up.forward.app"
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
            urls.forEach { NSWorkspace.shared.open($0) }
        case .zip:
            run { compress(urls) } then: { result in finish([result], shelf: shelf) }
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

    private static func run<T>(_ work: @escaping () -> T, then done: @escaping (T) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = work()
            DispatchQueue.main.async { done(result) }
        }
    }

    private static func finish(_ results: [URL?], shelf: ShelfStore) {
        let made = results.compactMap { $0 }
        guard !made.isEmpty else { return }
        shelf.add(made)
        NSWorkspace.shared.activateFileViewerSelecting(made)
    }

    /// Where results go: next to the originals, or the shelf's folder for dropped photos/links.
    private static func outputFolder(for url: URL) -> URL {
        let parent = url.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path) ? parent : ShelfStore.inbox
    }

    private static func unique(_ url: URL) -> URL {
        var candidate = url
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let base = url.deletingPathExtension().lastPathComponent
            candidate = url.deletingLastPathComponent().appendingPathComponent("\(base) \(n)").appendingPathExtension(url.pathExtension)
            n += 1
        }
        return candidate
    }

    private static func tool(_ path: String, _ args: [String], in directory: URL? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if let directory { process.currentDirectoryURL = directory }
        process.standardOutput = Pipe()
        process.standardError = Pipe()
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
        for url in urls { try? FileManager.default.copyItem(at: url, to: named.appendingPathComponent(url.lastPathComponent)) }
        let destination = unique(folder.appendingPathComponent("Archive.zip"))
        let ok = tool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", named.path, destination.path])
        try? FileManager.default.removeItem(at: staging)
        return ok ? destination : nil
    }

    private static func convert(_ url: URL, to format: String) -> URL? {
        let ext = format == "jpeg" ? "jpg" : "png"
        guard url.pathExtension.lowercased() != ext else { return nil }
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
