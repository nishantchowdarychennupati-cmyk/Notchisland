import AppKit
import UniformTypeIdentifiers

/// Temporary holding area for files dropped onto the notch.
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []

    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for url in urls where !items.contains(url) {
            items.append(url)
        }
        save()
    }

    /// Keeps the item's place when a file is renamed.
    func replace(_ old: URL, with new: URL) {
        guard let index = items.firstIndex(of: old) else { return add([new]) }
        items[index] = new
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        deleteIfOurs(url)
        save()
    }

    func clear() {
        items.forEach(deleteIfOurs)
        items.removeAll()
        save()
    }

    /// AirDrops files straight away without keeping them on the shelf (the AirDrop drop zone).
    func airDrop(_ urls: [URL]) {
        guard !urls.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: urls)
    }

    /// Removes items whose files no longer exist (moved or deleted since they were shelved).
    func pruneMissing() {
        let existing = items.filter { FileManager.default.fileExists(atPath: $0.path) }
        if existing.count != items.count {
            items = existing
            save()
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
        var urls: [URL] = []
        func collect(_ url: URL?) {
            guard let url else { return }
            lock.lock()
            urls.append(url)
            lock.unlock()
        }

        for provider in providers {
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
        group.notify(queue: .main) { completion(urls) }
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
