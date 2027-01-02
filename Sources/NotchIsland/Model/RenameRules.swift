import Foundation

/// How a group of files is renamed. `{name}`, `{n}`, `{nn}`, `{nnn}`, `{date}`, `{time}` and `{folder}` stand for themselves.
struct RenameRules: Codable, Equatable {
    enum Letters: String, Codable, CaseIterable, Identifiable {
        case asIs, lower, upper, title
        var id: Self { self }
        var title: String { ["asIs": "As It Is", "lower": "small letters", "upper": "CAPITALS", "title": "Title Case"][rawValue]! }
    }
    var pattern = "{name}"
    var find = ""
    var replace = ""
    var usesRegex = false
    var letters = Letters.asIs
    var start = 1

    struct File: Equatable { var url: URL; var date: Date }

    /// The new names, in the same order. The ending of a file is never touched.
    func names(for files: [File]) -> [String] {
        let day = DateFormatter(), time = DateFormatter()
        for format in [day, time] { format.locale = Locale(identifier: "en_US_POSIX") }
        day.dateFormat = "yyyy-MM-dd"
        time.dateFormat = "HH-mm-ss"
        return files.enumerated().map { index, file in
            let ending = file.url.pathExtension
            var name = file.url.deletingPathExtension().lastPathComponent
            if !find.isEmpty {
                if usesRegex {
                    if let search = try? NSRegularExpression(pattern: find) { name = search.stringByReplacingMatches(in: name, range: NSRange(name.startIndex..., in: name), withTemplate: replace) }
                } else { name = name.replacingOccurrences(of: find, with: replace, options: .caseInsensitive) }
            }
            switch letters {
            case .asIs: break
            case .lower: name = name.lowercased()
            case .upper: name = name.uppercased()
            case .title: name = name.capitalized
            }
            let number = start + index
            var new = pattern.isEmpty ? "{name}" : pattern
            // (The name goes in last: a file may well be called "{n}".)
            for (mark, value) in [("{nnn}", String(format: "%03d", number)), ("{nn}", String(format: "%02d", number)), ("{n}", String(number)), ("{date}", day.string(from: file.date)),
                                  ("{time}", time.string(from: file.date)), ("{folder}", file.url.deletingLastPathComponent().lastPathComponent), ("{name}", name)] {
                new = new.replacingOccurrences(of: mark, with: value)
            }
            new = new.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
            while new.hasPrefix(".") { new.removeFirst() }
            if new.isEmpty { new = name.isEmpty ? "File" : name }
            return ending.isEmpty ? new : new + "." + ending
        }
    }

    enum Trouble: Equatable { case none, twice, taken }

    /// What stands in the way of a name: another file here gets the same one, or one that isn't being renamed has it.
    static func troubles(_ files: [URL], _ names: [String], exists: (URL) -> Bool) -> [Trouble] {
        let places = zip(files, names).map { $0.deletingLastPathComponent().appendingPathComponent($1) }
        // (The disk doesn't tell capitals from small letters.)
        let keys = places.map { $0.path.lowercased() }, own = Set(files.map { $0.path.lowercased() })
        let count = Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +)
        return places.enumerated().map { i, place in count[keys[i]]! > 1 ? .twice : !own.contains(keys[i]) && exists(place) ? .taken : .none }
    }
}
