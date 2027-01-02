import Foundation

/// "Every screenshot that lands in Downloads goes to Pictures": what happens by itself to new files in a folder.
struct FolderRule: Codable, Equatable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case any, pictures, films, documents, archives
        var title: String { ["Everything", "Pictures", "Films", "Documents", "Archives"][Self.allCases.firstIndex(of: self)!] }
        func fits(_ file: URL) -> Bool {
            let ending = file.pathExtension.lowercased()
            switch self {
            case .any: return true
            case .pictures: return FileTools.isImage(file)
            case .films: return ["mov", "mp4", "m4v", "mkv", "webm", "avi"].contains(ending)
            case .documents: return ["pdf", "doc", "docx", "pages", "txt", "md", "rtf", "xls", "xlsx", "numbers", "ppt", "pptx", "key", "csv"].contains(ending)
            case .archives: return ["zip", "rar", "7z", "gz", "tgz", "tar", "dmg", "pkg"].contains(ending)
            }
        }
    }
    enum Act: String, Codable, CaseIterable { case move, shelf, jpeg, scrub
        var title: String { ["Move to…", "Put on the shelf", "Make a JPEG of it", "Remove place and camera"][Self.allCases.firstIndex(of: self)!] }
    }
    var id = UUID()
    var folder: String
    var kind = Kind.any
    var act = Act.move
    var target = ""
}

final class FolderRules {
    private var watchers: [String: FolderWatcher] = [:]
    private var rules: [FolderRule] = []
    /// What a rule has made itself. Without this it would start all over with its own result.
    private var made = Set<String>()

    func set(_ new: [FolderRule]) {
        rules = new.filter { !$0.folder.isEmpty && ($0.act != .move || (!$0.target.isEmpty && $0.target != $0.folder)) }
        let folders = Set(rules.map(\.folder))
        for (folder, watcher) in watchers where !folders.contains(folder) { watcher.watch(""); watchers[folder] = nil }
        for folder in folders where watchers[folder] == nil {
            let watcher = FolderWatcher()
            watcher.onNewFiles = { [weak self] in self?.came($0, folder) }
            watcher.watch(folder)
            watchers[folder] = watcher
        }
    }

    private func came(_ files: [URL], _ folder: String) {
        for file in files where made.remove(file.path) == nil && !file.hasDirectoryPath {
            // The first rule that fits is the one that counts.
            guard let rule = rules.first(where: { $0.folder == folder && $0.kind.fits(file) }) else { continue }
            settled(file, rule)
        }
    }

    /// A film that's still being copied is left alone until it stops growing.
    private func settled(_ file: URL, _ rule: FolderRule, size: Int = -1, tries: Int = 0) {
        let now = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? nil
        guard let now, tries < 600 else { return }
        guard now == size, now > 0 else { return DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.settled(file, rule, size: now, tries: tries + 1) } }
        guard let model = Toolbox.shared.model else { return }
        switch rule.act {
        case .shelf: model.shelf.add([file])
        case .scrub: if FileTools.isImage(file) { expect(file, "clean"); SafeFiles.clean([file]) }
        case .jpeg:
            guard FileTools.isImage(file), !["jpg", "jpeg"].contains(file.pathExtension.lowercased()) else { return }
            DispatchQueue.global(qos: .utility).async {
                let place = DropAction.unique(file.deletingPathExtension().appendingPathExtension("jpg"))
                DispatchQueue.main.sync { _ = self.made.insert(place.path) }
                _ = DropAction.tool("/usr/bin/sips", ["-s", "format", "jpeg", file.path, "--out", place.path])
            }
        case .move:
            let place = DropAction.unique(URL(fileURLWithPath: rule.target, isDirectory: true).appendingPathComponent(file.lastPathComponent))
            made.insert(place.path)
            DispatchQueue.global(qos: .utility).async {
                do { try FileManager.default.moveItem(at: file, to: place); Toolbox.shared.say("folder.fill", "\(place.lastPathComponent) is in \(place.deletingLastPathComponent().lastPathComponent)") } catch { Toolbox.shared.say("exclamationmark.triangle.fill", "\(file.lastPathComponent) couldn’t be moved") }
            }
        }
    }
    /// The copy without its details lies beside the original, and carries "(clean)" in its name.
    private func expect(_ file: URL, _ word: String) { made.insert(file.deletingPathExtension().path + " (\(word))." + file.pathExtension) }
}
