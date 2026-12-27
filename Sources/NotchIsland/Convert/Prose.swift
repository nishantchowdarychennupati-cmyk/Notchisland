import Foundation

/// A text with its structure: what Markdown, web pages, Word files, e-books and PDFs have in common.
struct Prose: Equatable {
    struct Style: OptionSet, Hashable {
        let rawValue: Int
        static let bold = Style(rawValue: 1), italic = Style(rawValue: 2), code = Style(rawValue: 4), struck = Style(rawValue: 8), above = Style(rawValue: 16), below = Style(rawValue: 32), underlined = Style(rawValue: 64)
    }

    struct Span: Equatable {
        var text: String
        var style: Style = []
        var link: String?
        /// A picture in the middle of a line.
        var picture: String?
    }

    indirect enum Block: Equatable {
        case heading(Int, [Span])
        case paragraph([Span])
        case list(isNumbered: Bool, start: Int, items: [[Block]])
        case quote([Block])
        case code(String, language: String)
        case table([[[Span]]], hasHead: Bool)
        case picture(String, words: String)
        case rule
    }

    var title = ""
    var blocks: [Block] = []
    /// By the name they're used under.
    var pictures: [String: Data] = [:]

    /// The words alone.
    static func plain(_ spans: [Span]) -> String { spans.map(\.text).joined() }

    /// Neighbours that look the same become one, and there's no space at either end.
    static func tidy(_ spans: [Span]) -> [Span] {
        var out: [Span] = []
        for span in spans where !span.text.isEmpty || span.picture != nil {
            if let last = out.last, last.style == span.style, last.link == span.link, last.picture == nil, span.picture == nil { out[out.count - 1].text += span.text } else { out.append(span) }
        }
        while let first = out.first, first.picture == nil {
            let rest = String(first.text.drop { $0 == " " || $0 == "\n" || $0 == "\t" })
            if rest.isEmpty { out.removeFirst(); continue }
            out[0].text = rest
            break
        }
        while let last = out.last, last.picture == nil {
            var rest = last.text
            while let c = rest.last, c == " " || c == "\n" || c == "\t" { rest.removeLast() }
            if rest.isEmpty { out.removeLast(); continue }
            out[out.count - 1].text = rest
            break
        }
        return out
    }

    /// The first heading, or the file's name.
    func named(_ fallback: String) -> String {
        if !title.isEmpty { return title }
        for case .heading(_, let spans) in blocks { return Self.plain(spans) }
        return fallback
    }

    // MARK: Plain text

    func text() -> String {
        func put(_ blocks: [Block], _ indent: String) -> [String] {
            blocks.map { block in
                switch block {
                case .heading(_, let spans), .paragraph(let spans): return Self.lines(Self.plain(spans), indent)
                case .list(let isNumbered, let start, let items):
                    return items.enumerated().map { i, item in
                        let mark = isNumbered ? "\(start + i). " : "• ", inner = put(item, indent + String(repeating: " ", count: mark.count)).joined(separator: "\n")
                        return indent + mark + inner.dropFirst(min(indent.count + mark.count, inner.count))
                    }.joined(separator: "\n")
                case .quote(let inner): return put(inner, indent + "    ").joined(separator: "\n\n")
                case .code(let code, _): return Self.lines(code.hasSuffix("\n") ? String(code.dropLast()) : code, indent + "    ")
                case .table(let rows, _):
                    let cells = rows.map { $0.map { Self.plain($0).replacingOccurrences(of: "\n", with: " ") } }, columns = cells.map(\.count).max() ?? 0
                    let widths = (0..<columns).map { c in cells.map { $0.indices.contains(c) ? $0[c].count : 0 }.max() ?? 0 }
                    return cells.map { row in
                        var line = indent
                        for (c, cell) in row.enumerated() { line += c == row.count - 1 ? cell : cell + String(repeating: " ", count: widths[c] - cell.count + 3) }
                        return line
                    }.joined(separator: "\n")
                case .picture(_, let words): return words.isEmpty ? "" : indent + "[\(words)]"
                case .rule: return indent + String(repeating: "–", count: 20)
                }
            }.filter { !$0.isEmpty }
        }
        return put(blocks, "").joined(separator: "\n\n") + "\n"
    }

    private static func lines(_ text: String, _ indent: String) -> String { indent.isEmpty ? text : text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : indent + $0 }.joined(separator: "\n") }

    /// A text without any structure: an empty line starts a new paragraph.
    init(plain text: String) {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var open: [String] = []
        for line in lines + [""] {
            if !line.allSatisfy(\.isWhitespace) { open.append(line); continue }
            if !open.isEmpty { blocks.append(.paragraph([Span(text: open.joined(separator: "\n"))])) }
            open = []
        }
    }

    init(title: String = "", blocks: [Block] = [], pictures: [String: Data] = [:]) { (self.title, self.blocks, self.pictures) = (title, blocks, pictures) }

    // MARK: Writing Markdown

    func markdown() -> String {
        func escaped(_ s: String, inTable: Bool) -> String {
            var out = "", before: Character = " "
            for c in s {
                switch c {
                case "\\", "`", "*", "[", "]", "<": out += "\\" + String(c)
                // An underscore inside a word means nothing.
                case "_": out += before.isLetter || before.isNumber ? "_" : "\\_"
                case "|": out += inTable ? "\\|" : "|"
                case "\n": out += inTable ? "<br>" : "  \n"
                default: out.append(c)
                }
                before = c
            }
            return out
        }
        func inline(_ spans: [Span], inTable: Bool = false) -> String {
            spans.map { span in
                if let picture = span.picture { return "![\(escaped(span.text, inTable: inTable))](\(Self.target(picture)))" }
                var s = span.text
                if span.style.contains(.code) {
                    let fence = s.contains("`") ? "``" : "`", room = s.hasPrefix("`") || s.hasSuffix("`") ? " " : ""
                    s = fence + room + s.replacingOccurrences(of: "\n", with: " ") + room + fence
                } else {
                    // The marks have to touch the words.
                    let lead = String(s.prefix { $0 == " " || $0 == "\n" }), rest = String(s.dropFirst(lead.count)), tail = String(rest.reversed().prefix { $0 == " " || $0 == "\n" }.reversed()), core = String(rest.dropLast(tail.count))
                    var marked = escaped(core, inTable: inTable)
                    if !core.isEmpty {
                        if span.style.contains(.above) { marked = "<sup>\(marked)</sup>" }
                        if span.style.contains(.below) { marked = "<sub>\(marked)</sub>" }
                        if span.style.contains(.struck) { marked = "~~\(marked)~~" }
                        if span.style.contains(.italic) { marked = "*\(marked)*" }
                        if span.style.contains(.bold) { marked = "**\(marked)**" }
                        if let link = span.link { marked = link == core && (link.hasPrefix("http") || link.hasPrefix("mailto:")) ? "<\(link)>" : "[\(marked)](\(Self.target(link)))" }
                    }
                    return escaped(lead, inTable: inTable) + marked + escaped(tail, inTable: inTable)
                }
                return span.link.map { "[\(s)](\(Self.target($0)))" } ?? s
            }.joined()
        }
        /// A paragraph that starts like a list, a heading or a quote mustn't become one.
        func guarded(_ s: String) -> String {
            s.components(separatedBy: "\n").map { line in
                if let c = line.first, "#>".contains(c) || (("+-=".contains(c)) && (line.count == 1 || line.dropFirst().first == " " || line.allSatisfy { $0 == c })) { return "\\" + line }
                let digits = line.prefix { $0.isASCII && $0.isNumber }
                if !digits.isEmpty, digits.count < 10, let mark = line.dropFirst(digits.count).first, mark == "." || mark == ")", line.dropFirst(digits.count + 1).first == " " { return digits + "\\" + line.dropFirst(digits.count) }
                return line
            }.joined(separator: "\n")
        }
        func put(_ blocks: [Block]) -> String {
            var parts: [String] = []
            for (i, block) in blocks.enumerated() {
                switch block {
                case .heading(let level, let spans): parts.append(String(repeating: "#", count: min(max(level, 1), 6)) + " " + inline(spans).replacingOccurrences(of: "  \n", with: " "))
                case .paragraph(let spans): parts.append(guarded(inline(spans)))
                case .list(let isNumbered, let start, let items):
                    // Without empty lines between them, when every item is short.
                    let isTight = items.allSatisfy { $0.count <= 1 || ($0.count == 2 && { if case .list = $0 { return true } else { return false } }($0[1])) }
                    // (Two lists in a row need different marks to stay two.)
                    var mark = "-"
                    if i > 0, case .list(let other, _, _) = blocks[i - 1], other == isNumbered { mark = "*" }
                    parts.append(items.enumerated().map { n, item in
                        let lead = isNumbered ? "\(start + n)\(mark == "-" ? "." : ")") " : "\(mark) ", space = String(repeating: " ", count: lead.count)
                        let body = put(item).components(separatedBy: "\n").enumerated().map { $0 == 0 || $1.isEmpty ? $1 : space + $1 }.joined(separator: "\n")
                        return lead + (isTight ? body.replacingOccurrences(of: "\n\n\(space)", with: "\n\(space)") : body)
                    }.joined(separator: isTight ? "\n" : "\n\n"))
                case .quote(let inner): parts.append(put(inner).components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> " + $0 }.joined(separator: "\n"))
                case .code(let code, let language):
                    let fence = code.contains("```") ? "~~~~" : "```"
                    parts.append("\(fence)\(language)\n\(code.hasSuffix("\n") ? String(code.dropLast()) : code)\n\(fence)")
                case .table(let rows, let hasHead):
                    let columns = max(rows.map(\.count).max() ?? 1, 1), head = hasHead ? rows.first ?? [] : [], body = hasHead ? Array(rows.dropFirst()) : rows
                    func line(_ row: [[Span]]) -> String { "| " + (0..<columns).map { $0 < row.count ? inline(Self.tidy(row[$0]), inTable: true) : "" }.joined(separator: " | ") + " |" }
                    parts.append(([line(head), "|" + String(repeating: " --- |", count: columns)] + body.map(line)).joined(separator: "\n"))
                case .picture(let source, let words): parts.append("![\(escaped(words, inTable: false))](\(Self.target(source)))")
                case .rule: parts.append("---")
                }
            }
            return parts.joined(separator: "\n\n")
        }
        return put(blocks) + "\n"
    }

    private static func target(_ link: String) -> String { link.contains(where: { " ()<>".contains($0) }) ? "<" + link.replacingOccurrences(of: "<", with: "%3C").replacingOccurrences(of: ">", with: "%3E") + ">" : link }

    // MARK: Writing HTML

    /// Only what goes inside the page. Also valid XHTML, for e-books.
    func htmlBody() -> String {
        func inline(_ spans: [Span]) -> String {
            spans.map { span in
                if let picture = span.picture { return "<img src=\"\(Tree.escaped(picture))\" alt=\"\(Tree.escaped(span.text))\"/>" }
                var s = Tree.escaped(span.text).replacingOccurrences(of: "\n", with: "<br/>")
                for (style, tag) in [(Style.code, "code"), (.above, "sup"), (.below, "sub"), (.struck, "s"), (.underlined, "u"), (.italic, "em"), (.bold, "strong")] where span.style.contains(style) { s = "<\(tag)>\(s)</\(tag)>" }
                return span.link.map { "<a href=\"\(Tree.escaped($0))\">\(s)</a>" } ?? s
            }.joined()
        }
        func put(_ blocks: [Block], tight: Bool = false) -> String {
            blocks.map { block in
                switch block {
                case .heading(let level, let spans): return "<h\(min(max(level, 1), 6))>\(inline(spans))</h\(min(max(level, 1), 6))>"
                case .paragraph(let spans): return tight ? inline(spans) : "<p>\(inline(spans))</p>"
                case .list(let isNumbered, let start, let items):
                    let tag = isNumbered ? "ol" : "ul", isTight = items.allSatisfy { $0.filter { if case .paragraph = $0 { return true } else { return false } }.count <= 1 }
                    return "<\(tag)\(isNumbered && start != 1 ? " start=\"\(start)\"" : "")>\n" + items.map { "<li>\(put($0, tight: isTight))</li>\n" }.joined() + "</\(tag)>"
                case .quote(let inner): return "<blockquote>\n\(put(inner))\n</blockquote>"
                case .code(let code, let language): return "<pre><code\(language.isEmpty ? "" : " class=\"language-\(Tree.escaped(language))\"")>\(Tree.escaped(code))</code></pre>"
                case .table(let rows, let hasHead):
                    func line(_ row: [[Span]], _ tag: String) -> String { "<tr>" + row.map { "<\(tag)>\(inline($0))</\(tag)>" }.joined() + "</tr>\n" }
                    let head = hasHead ? rows.first.map { "<thead>\n\(line($0, "th"))</thead>\n" } ?? "" : ""
                    return "<table>\n\(head)<tbody>\n" + rows.dropFirst(hasHead ? 1 : 0).map { line($0, "td") }.joined() + "</tbody>\n</table>"
                case .picture(let source, let words): return "<p class=\"picture\"><img src=\"\(Tree.escaped(source))\" alt=\"\(Tree.escaped(words))\"/></p>"
                case .rule: return "<hr/>"
                }
            }.joined(separator: "\n")
        }
        return put(blocks)
    }

    /// How pages look on screen and on paper: Apple's letters, room to breathe, nothing cut in two.
    static let look = """
    :root{color-scheme:light}
    body{font:12pt/1.55 -apple-system,"SF Pro Text","Helvetica Neue",Arial,sans-serif;color:#1d1d1f;max-width:44em;margin:2.5em auto;padding:0 1.5em;-webkit-hyphens:auto}
    h1,h2,h3,h4,h5,h6{line-height:1.2;font-weight:700;margin:1.6em 0 .5em;break-after:avoid;-webkit-hyphens:none}
    h1{font-size:2em;letter-spacing:-.015em}h2{font-size:1.5em;letter-spacing:-.01em}h3{font-size:1.22em}h4,h5,h6{font-size:1em}
    body>:first-child{margin-top:0}
    p,ul,ol,blockquote,pre,table{margin:0 0 .85em}li{margin:.2em 0}li>ul,li>ol{margin:.2em 0}
    a{color:#0066cc;text-decoration:none}img{max-width:100%;height:auto}p.picture{text-align:center}
    blockquote{border-left:3px solid #d2d2d7;margin-left:0;padding-left:1em;color:#515154}
    code{font:.88em ui-monospace,"SF Mono",Menlo,monospace;background:#f2f2f4;border-radius:4px;padding:.12em .35em}
    pre{background:#f5f5f7;border-radius:8px;padding:.9em 1.1em;white-space:pre-wrap;break-inside:avoid}pre code{background:none;padding:0}
    table{border-collapse:collapse;width:100%;font-size:.93em}th,td{border-bottom:1px solid #d2d2d7;padding:.45em .7em;text-align:left;vertical-align:top}th{border-bottom:2px solid #86868b}tr{break-inside:avoid}thead{display:table-header-group}
    hr{border:0;border-top:1px solid #d2d2d7;margin:2em 0}
    @media print{body{max-width:none;margin:0;padding:0;font-size:11pt}}

    """

    /// A page on its own, with its pictures inside.
    func html(name: String) -> String {
        var body = htmlBody()
        for (source, data) in pictures { body = body.replacingOccurrences(of: "src=\"\(Tree.escaped(source))\"", with: "src=\"data:\(Self.mediaType(source, data));base64,\(data.base64EncodedString())\"") }
        return "<!doctype html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<meta name=\"viewport\" content=\"width=device-width\">\n<title>\(Tree.escaped(named(name)))</title>\n<style>\n\(Self.look)</style>\n</head>\n<body>\n\(body)\n</body>\n</html>\n"
    }

    /// From the first bytes: names lie.
    static func mediaType(_ name: String, _ data: Data) -> String {
        let head = [UInt8](data.prefix(16))
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if head.starts(with: [0xFF, 0xD8]) { return "image/jpeg" }
        if head.starts(with: Array("GIF8".utf8)) { return "image/gif" }
        if head.count > 11, Array(head[8..<12]) == Array("WEBP".utf8) { return "image/webp" }
        return name.lowercased().hasSuffix(".svg") ? "image/svg+xml" : "image/png"
    }
}
