import Foundation

/// What an app leaves behind in the Library when it's only dragged to the Trash, told by its identifier and its name.
/// Careful rather than thorough: something is only listed if it can't very well belong to anything else.
struct Leftovers {
    enum Kind: String, CaseIterable {
        case settings = "Settings", data = "Data", caches = "Cache", logs = "Logs", helpers = "Helpers"

        var symbol: String {
            switch self {
            case .settings: return "slider.horizontal.3"
            case .data: return "internaldrive.fill"
            case .caches: return "clock.arrow.circlepath"
            case .logs: return "text.alignleft"
            case .helpers: return "gearshape.2.fill"
            }
        }
    }

    struct Item: Identifiable, Equatable {
        let path: String
        let kind: Kind
        var id: String { path }
        var word: String { Leftovers.word(for: path) }
    }

    /// What it is, in a word. (What it's called says little: most of it has the name of the app.)
    static func word(for path: String) -> String {
        let words = ["Preferences": "Settings", "SyncedPreferences": "Settings", "Saved Application State": "Open windows", "Application Support": "Data", "Containers": "Its own folder", "WebKit": "Web data",
                     "Group Containers": "Shared folder", "Caches": "Cache", "HTTPStorages": "Web cache", "Cookies": "Cookies", "Logs": "Logs", "DiagnosticReports": "Crash report", "LaunchAgents": "Helper", "Application Scripts": "Scripts"]
        // (The innermost folder that says anything.)
        let folders = path.components(separatedBy: "/Library/").last?.split(separator: "/").dropLast().map(String.init) ?? []
        return folders.reversed().lazy.compactMap { words[$0] }.first ?? "Files"
    }

    /// com.maker.App
    let bundleID: String
    /// What it's called in Finder, and what it calls itself.
    let names: [String]
    /// The identifiers of the helpers inside it.
    var helpers: [String] = []
    /// Folders it shares with other apps of its maker, unless one of those is still here.
    var groups: [String] = []
    /// Everything else that's installed.
    var others: [String] = []
    var otherNames: [String] = []

    /// - Parameter list: what's in a folder, by name; nothing if it isn't there.
    func find(in library: String, list: (String) -> [String]) -> [Item] {
        guard bundleID.contains("."), !Self.isApple(bundleID) else { return [] }
        var found: [Item] = []
        func look(_ folder: String, _ kind: Kind, named: Bool = false) {
            for entry in list(library + "/" + folder).sorted() where !entry.hasPrefix(".") && (isIts(entry) || named && isCalled(entry)) {
                found.append(Item(path: library + "/" + folder + "/" + entry, kind: kind))
            }
        }
        look("Preferences", .settings)
        look("Preferences/ByHost", .settings)
        look("SyncedPreferences", .settings)
        look("Saved Application State", .settings)
        look("Application Support", .data, named: true)
        look("Containers", .data)
        look("WebKit", .data)
        for entry in list(library + "/Group Containers").sorted() where groups.contains(entry) || isIts(Self.withoutTeam(entry)) { found.append(Item(path: library + "/Group Containers/" + entry, kind: .data)) }
        look("Caches", .caches, named: true)
        look("HTTPStorages", .caches)
        look("Cookies", .caches)
        look("Logs", .logs, named: true)
        for entry in list(library + "/Logs/DiagnosticReports").sorted() where isReport(entry) { found.append(Item(path: library + "/Logs/DiagnosticReports/" + entry, kind: .logs)) }
        look("LaunchAgents", .helpers)
        look("Application Scripts", .helpers)
        // Some put theirs in a folder of their maker: Google/Chrome.
        if let maker = Self.parts(bundleID).dropFirst().first, maker.count > 2 {
            for (folder, kind) in [("Application Support", Kind.data), ("Caches", .caches), ("Logs", .logs)] {
                guard let home = list(library + "/" + folder).first(where: { $0.lowercased() == maker.lowercased() }), !isCalled(home), !isIts(home) else { continue }
                let inside = library + "/" + folder + "/" + home
                for entry in list(inside).sorted() where isCalled(entry, by: maker) { found.append(Item(path: inside + "/" + entry, kind: kind)) }
            }
        }
        return found
    }

    // MARK: Whose is it?

    /// com.maker.App, com.maker.App.plist, com.maker.App.helper: its own, unless another app fits better.
    func isIts(_ entry: String) -> Bool {
        let entry = entry.lowercased()
        for id in [bundleID] + helpers.filter(isOfSameMaker) {
            let id = id.lowercased()
            if entry == id { return true }
            guard entry.hasPrefix(id + ".") else { continue }
            // (Of a short one like "md.obsidian" nothing but what macOS adds itself.)
            let rest = String(entry.dropFirst(id.count + 1))
            guard Self.parts(id).count > 2 || ["plist", "savedstate", "binarycookies"].contains(rest) else { continue }
            return !others.contains { other in
                let other = other.lowercased()
                return other != id && other.hasPrefix(id + ".") && (entry == other || entry.hasPrefix(other + "."))
            }
        }
        return false
    }

    /// Exactly its name. Too short a one could be anybody's.
    private func isCalled(_ entry: String) -> Bool {
        let entry = entry.lowercased()
        return entry.count > 3 && names.contains { $0.lowercased() == entry } && !otherNames.contains { $0.lowercased() == entry }
    }

    /// The same without the maker's: "Chrome" in the folder "Google".
    private func isCalled(_ entry: String, by maker: String) -> Bool {
        let entry = entry.lowercased(), maker = maker.lowercased() + " "
        guard entry.count > 2 else { return false }
        let own = names.map { $0.lowercased() } + [Self.parts(bundleID).last?.lowercased() ?? ""]
        return own.contains(entry) || own.contains { $0.hasPrefix(maker) && $0.dropFirst(maker.count) == entry }
    }

    /// "Name-2026-12-24-101500.ips"
    private func isReport(_ entry: String) -> Bool {
        names.contains { name in name.count > 3 && entry.hasPrefix(name) && entry.dropFirst(name.count).first.map { "-_".contains($0) } == true && entry.dropFirst(name.count + 1).first?.isNumber == true }
    }

    private func isOfSameMaker(_ id: String) -> Bool {
        let own = Self.parts(bundleID).prefix(2), its = Self.parts(id)
        return own.count == 2 && its.count > 2 && its.prefix(2).elementsEqual(own, by: { $0.lowercased() == $1.lowercased() })
    }

    /// "ABCDE12345.com.maker.App" and "group.com.maker.App" → "com.maker.App"
    private static func withoutTeam(_ group: String) -> String {
        let all = parts(group)
        guard all.count > 2 else { return group }
        let isTeam = all[0].count == 10 && all[0].allSatisfy { $0.isNumber || $0.isUppercase && $0.isASCII }
        var rest = isTeam ? all.dropFirst() : all[...]
        if rest.first == "group" { rest = rest.dropFirst() }
        return rest.joined(separator: ".")
    }

    private static func parts(_ id: String) -> [String] { id.split(separator: ".").map(String.init) }

    /// Apple's own: part of macOS, or wanted by it.
    static func isApple(_ bundleID: String) -> Bool { bundleID.lowercased().hasPrefix("com.apple.") }

    // MARK: Versions

    /// Whether the first is newer. ("1.10" is, than "1.9".)
    static func isNewer(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedDescending }
}
