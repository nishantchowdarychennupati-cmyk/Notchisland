import Foundation

/// How a menu writes its shortcuts: ⌃⌥⇧⌘ and the key. Accessibility hands them over in four different ways.
enum MenuKeys {
    /// - Parameters:
    ///   - letter: the key as a character, for most of them.
    ///   - glyph: a number for keys that have a sign of their own in menus.
    ///   - code: the key itself, for some without a character.
    ///   - modifiers: 1 ⇧, 2 ⌥, 4 ⌃, 8 no ⌘, 16 🌐.
    static func text(letter: String?, glyph: Int?, code: Int?, modifiers: Int?) -> String {
        let held = modifiers ?? 0
        guard let key = glyph.flatMap({ glyphs[$0] }) ?? letter.flatMap(name) ?? code.flatMap({ codes[$0] }) else { return "" }
        return (held & 16 != 0 ? "fn " : "") + (held & 4 != 0 ? "⌃" : "") + (held & 2 != 0 ? "⌥" : "") + (held & 1 != 0 ? "⇧" : "") + (held & 8 == 0 ? "⌘" : "") + key
    }

    private static func name(_ letter: String) -> String? {
        guard let sign = letter.unicodeScalars.first else { return nil }
        if let known = signs[sign.value] { return known }
        // (Anything else that can't be seen wouldn't help.)
        return sign.value < 33 || sign.value == 127 || (0xF700...0xF8FF).contains(sign.value) ? nil : letter.uppercased()
    }

    private static let signs: [UInt32: String] = [3: "⌤", 8: "⌫", 9: "⇥", 10: "↩", 13: "↩", 25: "⇤", 27: "⎋", 32: "Space", 127: "⌫", 0xF700: "↑", 0xF701: "↓", 0xF702: "←", 0xF703: "→",
                                                  0xF728: "⌦", 0xF729: "↖", 0xF72B: "↘", 0xF72C: "⇞", 0xF72D: "⇟"]
        .merging((0..<20).map { (0xF704 + UInt32($0), "F\($0 + 1)") }) { a, _ in a }

    private static let glyphs: [Int: String] = [2: "⇥", 3: "⇤", 4: "⌤", 9: "Space", 10: "⌦", 11: "↩", 23: "⌫", 27: "⎋", 28: "⌧", 98: "⇞", 99: "⇪", 100: "←", 101: "→", 102: "↖", 104: "↑", 105: "↘", 106: "↓", 107: "⇟"]
        .merging((0..<12).map { (111 + $0, "F\($0 + 1)") }) { a, _ in a }

    private static let codes: [Int: String] = [36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 53: "⎋", 76: "⌤", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11", 109: "F10", 111: "F12", 115: "↖", 116: "⇞",
                                               117: "⌦", 118: "F4", 119: "↘", 120: "F2", 121: "⇟", 122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑"]
}

/// What a page or a document is called, without what its app adds to that.
enum PlaceName {
    /// - Parameter isTab: Chrome and its relatives say how much memory a tab takes, in whatever language: "Trains - Memory usage - 15.4 MB".
    static func clean(_ title: String, app: String, isTab: Bool = false) -> String {
        var title = title
        if isTab, let tail = title.range(of: #" - [^-]{3,40} - [0-9][0-9.,]*\s?\p{L}{1,3}$"#, options: .regularExpression), tail.lowerBound > title.startIndex { title = String(title[..<tail.lowerBound]) }
        // "Chess - Microsoft Edge" and "Chess — Mozilla Firefox" are both just chess: which app it is stands beside it.
        guard !isTab, app.count > 1, title.hasSuffix(app) else { return title }
        for dash in [" - ", " — ", " – "] {
            guard let cut = title.range(of: dash, options: .backwards), cut.lowerBound > title.startIndex, title[cut.upperBound...].count <= app.count + 10 else { continue }
            return String(title[..<cut.lowerBound])
        }
        return title
    }
}
