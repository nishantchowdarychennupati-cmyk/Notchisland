import Foundation

/// Puts right what Quick Look leaves out when it shows a Word file or slides as a web page:
/// the standard font of the file, something close for fonts this Mac doesn't have, and the width of table columns.
enum OfficePage {
    static func mended(_ html: String, font: String?, isInstalled: (String) -> Bool) -> String {
        // Quick Look only says how wide a cell may be at most, so columns shrank to their words. (5 on each side is what Word leaves, too.)
        var page = html.replacingOccurrences(of: #"(<td[^>]*><div style=")max-width:([0-9.]+)px;?""#, with: #"$1width:$2px;max-width:$2px;box-sizing:border-box;padding:0 5px""#, options: .regularExpression)
        for name in Set(names(in: page)) where !isInstalled(name) {
            page = page.replacingOccurrences(of: "font-family:\"\(name)\"", with: "font-family:\"\(name)\",\(standIn(for: name))")
        }
        guard let font, !font.contains(where: { "\"<>{};\\".contains($0) }), let end = page.range(of: "</head>", options: .caseInsensitive) else { return page }
        page.insert(contentsOf: "<style>body{font-family:\"\(font)\",\(standIn(for: font))}</style>", at: end.lowerBound)
        return page
    }

    private static func names(in page: String) -> [String] {
        var names: [String] = [], rest = page[...]
        while let start = rest.range(of: "font-family:\""), let end = rest[start.upperBound...].firstIndex(of: "\"") {
            names.append(String(rest[start.upperBound..<end]))
            rest = rest[end...]
        }
        return names
    }

    /// Without it, every font that's missing would turn into Times.
    static func standIn(for font: String) -> String {
        let name = font.lowercased()
        func has(_ parts: [String]) -> Bool { parts.contains { name.contains($0) } }
        if has(["consolas", "courier", "mono", "console", "typewriter", "cascadia"]) { return "Menlo,monospace" }
        if !name.contains("sans"), has(["cambria", "times", "garamond", "georgia", "serif", "roman", "schoolbook", "bookman", "antiqua", "palatino", "constantia", "minion", "baskerville", "caslon", "bodoni", "didot", "sitka"]) { return "\"Times New Roman\",serif" }
        return "\"Helvetica Neue\",sans-serif"
    }

    /// The font a Word file or a presentation uses where it doesn't name another.
    static func font(of file: Data) -> String? {
        guard let files = try? MiniZip.read(file, where: { $0 == "word/styles.xml" || $0.hasSuffix("/theme/theme1.xml") }) else { return nil }
        let theme = files.first { $0.key.hasSuffix("theme1.xml") }.flatMap { try? Tree(xml: $0.value) }?["a:theme"]?["a:themeElements"]?["a:fontScheme"]
        func named(_ fonts: Tree?) -> String? {
            if let name = fonts?["@w:ascii"]?.plain, !name.isEmpty { return name }
            guard let kind = fonts?["@w:asciiTheme"]?.plain else { return nil }
            return theme?[kind.hasPrefix("major") ? "a:majorFont" : "a:minorFont"]?["a:latin"]?["@typeface"]?.plain
        }
        var found: String?
        if let data = files["word/styles.xml"], let styles = (try? Tree(xml: data))?["w:styles"] {
            let normal = styles["w:style"]?.items.first { $0["@w:type"]?.plain == "paragraph" && $0["@w:default"]?.plain == "1" }
            found = named(normal?["w:rPr"]?["w:rFonts"]) ?? named(styles["w:docDefaults"]?["w:rPrDefault"]?["w:rPr"]?["w:rFonts"])
        } else { found = theme?["a:minorFont"]?["a:latin"]?["@typeface"]?.plain }
        return found.flatMap { $0.isEmpty ? nil : $0 }
    }
}
