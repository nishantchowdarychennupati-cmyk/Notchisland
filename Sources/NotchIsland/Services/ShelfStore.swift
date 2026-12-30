import AppKit
import UniformTypeIdentifiers

/// Temporary holding area for files dropped onto the notch.
/// (Only ever changed on the main thread.)
final class ShelfStore: ObservableObject, @unchecked Sendable {
    @Published private(set) var items: [URL] = []

    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
        pruneMissing()
    }

    /// A stand-in that's only looked at, never saved (see TabWarmer).
    init(sample: [URL]) { items = sample }

    func add(_ urls: [URL]) {
        // One spelling per file, so the same one can't be added twice and folders are recognised without
        // asking the disk again each time the shelf redraws.
        for url in urls.map({ URL(fileURLWithPath: $0.path) }) where !items.contains(url) {
            items.append(url)
        }
        save()
    }

    /// Keeps the item's place when a file is renamed.
    func replace(_ old: URL, with new: URL) {
        guard let index = items.firstIndex(of: old) else { return add([new]) }
        items[index] = URL(fileURLWithPath: new.path)
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        deleteIfOurs(url)
        save()
    }

    /// Clears everything except pinned files.
    func clear() {
        let keep = items.filter(isPinned)
        items.filter { !isPinned($0) }.forEach(deleteIfOurs)
        items = keep
        save()
    }

    // MARK: Pins

    func isPinned(_ url: URL) -> Bool { Preferences.shared.shelfPinned.contains(url.path) }

    func togglePin(_ url: URL) {
        objectWillChange.send()
        var pins = Preferences.shared.shelfPinned
        if let i = pins.firstIndex(of: url.path) { pins.remove(at: i) } else { pins.append(url.path) }
        Preferences.shared.shelfPinned = pins
        // Pinned files lead the shelf.
        items.sort { isPinned($0) && !isPinned($1) }
        save()
    }

    // MARK: Folders

    static func isFolder(_ url: URL) -> Bool {
        url.hasDirectoryPath && url.pathExtension.isEmpty
    }

    /// A new, empty folder on the shelf. Drop files onto it to collect them.
    @discardableResult
    func newFolder(named name: String = "Folder") -> URL? {
        let url = Self.uniqueURL(named: name)
        guard (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)) != nil else { return nil }
        add([url])
        return url
    }

    /// Copies files into a shelf folder (originals stay where they are).
    func collect(_ urls: [URL], into folder: URL) {
        for url in urls where url != folder {
            let destination = DropAction.unique(folder.appendingPathComponent(url.lastPathComponent))
            try? FileManager.default.copyItem(at: url, to: destination)
        }
        objectWillChange.send()
    }

    /// Files inside a folder, for the preview. (Not on the main queue: there can be a great many.)
    static func contents(of folder: URL) -> [URL] {
        let list = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return list.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// AirDrops files straight away without keeping them on the shelf (the AirDrop drop zone).
    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    /// Removes items whose files no longer exist (moved or deleted since they were shelved).
    func pruneMissing() {
        let list = items
        guard !list.isEmpty else { return }
        // In the background: a file on a sleeping disk or a slow server can take seconds to answer.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let missing = Set(list.filter { url in
                guard !FileManager.default.fileExists(atPath: url.path) else { return false }
                // On a drive that isn't connected right now: it'll be back.
                let parts = url.pathComponents
                if parts.count > 2, parts[1] == "Volumes" { return FileManager.default.fileExists(atPath: "/Volumes/" + parts[2]) }
                return true
            })
            guard !missing.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self else { return }
                self.items.removeAll { missing.contains($0) }
                self.save()
            }
        }
    }

    func airDropAll() {
        guard !items.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: items)
    }

    /// Loads file URLs from a drop. Returns false if nothing droppable was offered.
    /// Adds whatever was dropped to the shelf. Returns false if nothing usable was offered.
    func handleDrop(_ providers: [NSItemProvider], completion: @escaping (Int) -> Void) -> Bool {
        guard Self.canLoad(providers) else { return false }
        Self.loadFiles(from: providers) { [weak self] urls in
            self?.add(urls)
            completion(urls.count)
        }
        return true
    }

    /// Types the island accepts when you drop onto it.
    static let acceptedTypes: [UTType] = [.fileURL, .item]

    static func canLoad(_ providers: [NSItemProvider]) -> Bool {
        providers.contains { provider in
            provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || dataType(of: provider) != nil
                || provider.canLoadObject(ofClass: URL.self)
                || provider.canLoadObject(ofClass: String.self)
        }
    }

    /// Turns anything dropped into files on disk:
    /// - files (Finder, Desktop…) are used as they are;
    /// - photos and files from apps that hand over their contents or *promise* a file (WhatsApp,
    ///   Messages, Photos, images dragged from web pages) are saved into the shelf's own folder;
    /// - web links become .webloc files and plain text becomes a .txt file.
    static func loadFiles(from providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        // In the order you dropped them, whichever is ready first.
        var urls = [URL?](repeating: nil, count: providers.count)

        for (index, provider) in providers.enumerated() {
            func collect(_ url: URL?) {
                lock.lock()
                urls[index] = url
                lock.unlock()
            }
            group.enter()
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data {
                        collect(URL(dataRepresentation: data, relativeTo: nil))
                    } else {
                        collect(item as? URL)
                    }
                    group.leave()
                }
            } else if let type = dataType(of: provider) {
                provider.loadFileRepresentation(forTypeIdentifier: type) { temp, _ in
                    // The temporary file disappears when this returns, so copy it now.
                    collect(temp.flatMap { keepCopy(of: $0, suggestedName: provider.suggestedName, type: type) })
                    group.leave()
                }
            } else if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { link, _ in
                    collect(link.flatMap { $0.isFileURL ? $0 : saveLink($0, title: provider.suggestedName) })
                    group.leave()
                }
            } else if provider.canLoadObject(ofClass: String.self) {
                _ = provider.loadObject(ofClass: String.self) { text, _ in
                    collect(text.flatMap { saveText($0) })
                    group.leave()
                }
            } else {
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(urls.compactMap { $0 }) }
    }

    /// The best "real content" type a provider offers (images, PDFs, videos, documents…), skipping
    /// text and links, which are handled separately.
    private static func dataType(of provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .data) && !type.conforms(to: .text) && !type.conforms(to: .url)
                && type != .fileURL && !identifier.hasPrefix("dyn.")
        }
    }

    // MARK: Shelf's own folder (for things that aren't already files)

    static var inbox: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("NotchIsland/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static func uniqueURL(named name: String) -> URL {
        let safe = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var url = inbox.appendingPathComponent(safe)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = inbox.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    private static func keepCopy(of temp: URL, suggestedName: String?, type: String) -> URL? {
        var name = suggestedName ?? temp.lastPathComponent
        if URL(fileURLWithPath: name).pathExtension.isEmpty,
           let ext = UTType(type)?.preferredFilenameExtension ?? (temp.pathExtension.isEmpty ? nil : temp.pathExtension) {
            name += ".\(ext)"
        }
        let destination = uniqueURL(named: name)
        do {
            try FileManager.default.copyItem(at: temp, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    private static func saveLink(_ link: URL, title: String?) -> URL? {
        let name = (title?.isEmpty == false ? title! : (link.host ?? "Link")) + ".webloc"
        let destination = uniqueURL(named: name)
        let plist: NSDictionary = ["URL": link.absoluteString]
        return plist.write(to: destination, atomically: true) ? destination : nil
    }

    private static func saveText(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let firstLine = trimmed.split(whereSeparator: \.isNewline).first.map(String.init) ?? "Text"
        let title = String(firstLine.prefix(40))
        let destination = uniqueURL(named: title + ".txt")
        return (try? trimmed.write(to: destination, atomically: true, encoding: .utf8)) != nil ? destination : nil
    }

    /// Our own copies (dropped photos, links, text) are deleted when they leave the shelf.
    private func deleteIfOurs(_ url: URL) {
        if url.path.hasPrefix(Self.inbox.path) { try? FileManager.default.removeItem(at: url) }
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }
}
