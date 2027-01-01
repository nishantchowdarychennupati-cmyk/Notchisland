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
