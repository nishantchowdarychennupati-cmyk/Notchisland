import Foundation

/// A few letters that become a whole text as you type them: ";sig" and your signature is there.
struct Snippet: Codable, Equatable, Identifiable {
    var id = UUID()
    var trigger: String
    var text: String
}

enum SnippetBook {
    /// The text with today's date and the like in it, and how far back the cursor goes from its end.
    static func fill(_ text: String, now: Date = Date(), clipboard: String = "", locale: Locale = .current) -> (text: String, back: Int) {
        let format = DateFormatter()
        format.locale = locale
        func date(_ style: DateFormatter.Style, _ time: DateFormatter.Style) -> String { format.dateStyle = style; format.timeStyle = time; return format.string(from: now) }
        var new = ""
        var cursor: Int?
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "{") {
            new += rest[..<open]
            rest = rest[open...]
            guard let close = rest.firstIndex(of: "}") else { break }
            let mark = rest[rest.index(after: open)..<close]
            switch mark.lowercased() {
            case "date": new += date(.medium, .none)
            case "longdate": new += date(.full, .none)
            case "time": new += date(.none, .short)
            case "isodate": new += iso(now)
            case "weekday": format.setLocalizedDateFormatFromTemplate("EEEE"); new += format.string(from: now); format.dateFormat = nil
            case "clipboard": new += clipboard
            case "cursor": cursor = new.count
            default:
                // "{date+7}": in a week.
                if mark.lowercased().hasPrefix("date"), let days = Int(mark.dropFirst(4)), let then = Calendar.current.date(byAdding: .day, value: days, to: now) {
                    format.dateStyle = .medium; format.timeStyle = .none
                    new += format.string(from: then)
                } else { new += rest[open...close] }
            }
            rest = rest[rest.index(after: close)...]
        }
        new += rest
        return (new, cursor.map { new.count - $0 } ?? 0)
    }

    private static func iso(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format.string(from: date)
    }

    /// The snippet whose letters were just finished. The longest wins.
    static func match(_ typed: String, in list: [Snippet]) -> Snippet? {
        list.filter { $0.trigger.count > 1 && typed.hasSuffix($0.trigger) }.max { $0.trigger.count < $1.trigger.count }
    }
}

/// The last letters you typed, and no more than that.
struct TypedTail {
    private(set) var text = ""
    static let longest = 32

    mutating func type(_ letters: String) {
        if letters.contains(where: \.isNewline) { text = ""; return }
        text = String((text + letters).suffix(Self.longest))
    }
    mutating func delete() { if !text.isEmpty { text.removeLast() } }
    mutating func forget() { text = "" }
}
