import Foundation

/// The thinking behind putting an app from a disk image into Applications; the doing is in `Installer`.
enum InstallRules {
    enum Verdict: Equatable { case new, update, same, older }

    struct Version: Equatable {
        /// "2.1", as its maker calls it, and the number of the build, which tells two of the same name apart.
        var name = "", build = ""
    }

    static func verdict(_ fresh: Version, over old: Version?) -> Verdict {
        guard let old else { return .new }
        for (a, b) in [(fresh.name, old.name), (fresh.build, old.build)] where a != b {
            if Leftovers.isNewer(a, than: b) { return .update }
            if Leftovers.isNewer(b, than: a) { return .older }
        }
        return .same
    }

    /// "Install Foo.app", "Foo Installer.app": that one does it itself, from where it is.
    static func installsItself(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter }
        return words.contains { ["install", "installer", "uninstall", "uninstaller", "setup", "updater"].contains($0) }
    }

    /// Which .dmg a volume comes from, from the answer of `hdiutil info -plist`. Nil if it isn't from one.
    static func image(mountedAt volume: String, in answer: Data) -> String? {
        let list = (try? PropertyListSerialization.propertyList(from: answer, format: nil)) as? [String: Any]
        for image in list?["images"] as? [[String: Any]] ?? [] {
            let places = (image["system-entities"] as? [[String: Any]] ?? []).compactMap { $0["mount-point"] as? String }
            if places.contains(volume) { return image["image-path"] as? String }
        }
        return nil
    }

    /// The mark macOS gives to what was downloaded, for the copy in Applications. It stays, so the first start is
    /// checked as always, and so does everything that's been noted in it, except that somebody had already said yes to
    /// the image (0x40). Put there by you, as if dragged in Finder (0x100): the app may then run from where it is.
    static func mark(from image: String) -> String {
        var parts = image.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        guard let first = parts.first, let flags = UInt32(first, radix: 16) else { return image }
        parts[0] = String(format: "%04x", flags & ~0x40 | 0x100)
        return parts.joined(separator: ";")
    }

    static func mark(at date: Date) -> String { "0181;" + String(Int(date.timeIntervalSince1970), radix: 16) + ";NotchIsland;" }
}

/// Where updates come from, and what's there.
enum UpdateRules {
    /// "owner/repository" from whatever was pasted: that, the page, or the link of the download itself.
    static func source(from pasted: String) -> String? {
        var words = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        func drop(_ start: String) -> Bool {
            guard words.lowercased().hasPrefix(start) else { return false }
            words.removeFirst(start.count)
            return true
        }
        for start in ["https://", "http://", "git@", "www."] { _ = drop(start) }
        for host in ["api.github.com/repos/", "github.com/", "github.com:", "raw.githubusercontent.com/"] where drop(host) { break }
        let parts = words.split(separator: "/", omittingEmptySubsequences: false).map { String($0.prefix { !"?#".contains($0) }) }
        guard parts.count > 1 else { return nil }
        let name = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        func isFine(_ word: String, _ others: String) -> Bool { !word.isEmpty && word.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || others.contains($0)) } }
        // (No dot in an owner's name: "example.com/…" is somewhere else.)
        return isFine(parts[0], "-") && isFine(name, "-_.") && name != "." && name != ".." ? parts[0] + "/" + name : nil
    }

    /// The same from what a browser has written on a download: where it was, and the page with the link to it. Only GitHub counts.
    static func source(writtenOn download: Data) -> String? {
        let links = (try? PropertyListSerialization.propertyList(from: download, format: nil)) as? [String] ?? []
        return links.lazy.filter { link in
            let host = URL(string: link)?.host?.lowercased() ?? ""
            return ["github.com", "www.github.com", "raw.githubusercontent.com"].contains(host)
        }.compactMap { source(from: $0) }.first
    }

    /// What `latest.json` says.
    struct Latest: Equatable {
        let version: InstallRules.Version
        /// Beside it. Never a link to somewhere else.
        let file: String
        let sum: String?
        let notes: String

        init?(_ data: Data) {
            guard let list = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let name = list["version"] as? String, !name.isEmpty,
                  let file = list["file"] as? String, file.hasSuffix(".dmg"), file.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }) else { return nil }
            version = .init(name: name, build: list["build"] as? String ?? "")
            self.file = file
            sum = list["sha256"] as? String
            notes = list["notes"] as? String ?? ""
        }
    }
}
