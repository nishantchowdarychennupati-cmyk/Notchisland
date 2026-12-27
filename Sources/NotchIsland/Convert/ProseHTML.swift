import Foundation

/// Signs that are spelled out in web pages: &amp; &eacute; &#8217;
enum HTMLWords {
    private static let named: [String: String] = {
        var all: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{A0}", "shy": "\u{AD}", "ensp": "\u{2002}", "emsp": "\u{2003}", "thinsp": "\u{2009}", "zwnj": "\u{200C}", "zwj": "\u{200D}", "lrm": "\u{200E}", "rlm": "\u{200F}"]
        let signs = "iexcl¡ cent¢ pound£ curren¤ yen¥ brvbar¦ sect§ uml¨ copy© ordfª laquo« not¬ reg® macr¯ deg° plusmn± sup2² sup3³ acute´ microµ para¶ middot· cedil¸ sup1¹ ordmº raquo» frac14¼ frac12½ frac34¾ iquest¿ Agrave AgraveÀ AacuteÁ AcircÂ AtildeÃ AumlÄ AringÅ AEligÆ CcedilÇ EgraveÈ EacuteÉ EcircÊ EumlË IgraveÌ IacuteÍ IcircÎ IumlÏ ETHÐ NtildeÑ OgraveÒ OacuteÓ OcircÔ OtildeÕ OumlÖ times× OslashØ UgraveÙ UacuteÚ UcircÛ UumlÜ YacuteÝ THORNÞ szligß agraveà aacuteá acircâ atildeã aumlä aringå aeligæ ccedilç egraveè eacuteé ecircê eumlë igraveì iacuteí icircî iumlï ethð ntildeñ ograveò oacuteó ocircô otildeõ oumlö divide÷ oslashø ugraveù uacuteú ucircû uumlü yacuteý thornþ yumlÿ OEligŒ oeligœ ScaronŠ scaronš ndash– mdash— lsquo‘ rsquo’ sbquo‚ ldquo“ rdquo” bdquo„ dagger† Dagger‡ bull• hellip… permil‰ prime′ Prime″ lsaquo‹ rsaquo› euro€ trade™ larr← uarr↑ rarr→ darr↓ harr↔ minus− infin∞ asymp≈ ne≠ equiv≡ le≤ ge≥ check✓ star☆ hearts♥ alphaα betaβ gammaγ deltaδ piπ sigmaσ omegaω Deltaδ Omegaω"
        for word in signs.split(separator: " ") { if let sign = word.last, !sign.isASCII, word.count > 1 { all[String(word.dropLast())] = String(sign) } }
        all["Delta"] = "Δ"
        all["Omega"] = "Ω"
        return all
    }()

    static func decoded(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = "", rest = Substring(s)
        while let mark = rest.firstIndex(of: "&") {
            out += rest[..<mark]
            rest = rest[mark...]
            guard let end = rest.prefix(12).firstIndex(of: ";") else { out += "&"; rest = rest.dropFirst(); continue }
            let name = String(rest[rest.index(after: mark)..<end])
            var sign = named[name]
            if sign == nil, name.hasPrefix("#") {
                let code = name.dropFirst()
                let value = code.first == "x" || code.first == "X" ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                sign = value.map { String(Character(UnicodeScalar($0 == 0 ? 0xFFFD : $0) ?? "\u{FFFD}")) }
            }
            if let sign { out += sign; rest = rest[rest.index(after: end)...] } else { out += "&"; rest = rest.dropFirst() }
        }
        return out + rest
    }
}

extension Prose {
    /// A web page: only its words and their structure. Forgiving, as browsers are.
    init(html: String) {
        let root = HTMLNode.read(html)
        var walker = HTMLWalker(sizes: HTMLWalker.sizes(root))
        title = Self.plain(Self.tidy(walker.spans(root.find("title")?.children ?? [], [], nil)))
        let body = root.find("body") ?? root
        blocks = walker.blocks(body.children)
    }
}

final class HTMLNode {
    let tag: String
    var attributes: [String: String] = [:]
    var children: [HTMLNode] = []
    var text = ""

    init(_ tag: String, text: String = "") { (self.tag, self.text) = (tag, text) }

    func find(_ tag: String, _ depth: Int = 0) -> HTMLNode? {
        guard depth < 200 else { return nil }
        for child in children { if child.tag == tag { return child }; if let found = child.find(tag, depth + 1) { return found } }
        return nil
    }

    private static let empty: Set<String> = ["br", "hr", "img", "input", "meta", "link", "area", "base", "col", "embed", "source", "track", "wbr", "param"]
    private static let blockTags: Set<String> = ["p", "div", "ul", "ol", "table", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "hr", "section", "article", "header", "footer", "aside", "main", "nav", "figure", "form", "dl", "address"]
    /// What a new tag ends by itself: a new item ends the one before.
    private static func closes(_ new: String, _ open: String) -> Bool {
        switch open {
        case "p": return blockTags.contains(new)
        case "li": return new == "li"
        case "td", "th": return ["td", "th", "tr", "tbody", "tfoot"].contains(new)
        case "tr": return ["tr", "tbody", "tfoot"].contains(new)
        case "thead", "tbody": return ["tbody", "tfoot"].contains(new)
        case "dt", "dd": return ["dt", "dd"].contains(new)
        case "option": return new == "option"
        default: return false
        }
    }

    static func read(_ html: String) -> HTMLNode {
        let root = HTMLNode("root"), s = Array(html.utf8), count = s.count
        var open = [root], at = 0
        func string(_ from: Int, _ to: Int) -> String { from < to ? String(decoding: s[from..<to], as: UTF8.self) : "" }
        func matches(_ word: String, at place: Int) -> Bool {
            let w = Array(word.utf8)
            guard place + w.count <= count else { return false }
            for i in 0..<w.count { let b = s[place + i]; if (b >= 65 && b <= 90 ? b + 32 : b) != w[i] { return false } }
            return true
        }
        func add(_ text: String) { if !text.isEmpty { open[open.count - 1].children.append(HTMLNode("#text", text: text)) } }
        while at < count {
            guard s[at] == 60 else {
                let start = at
                while at < count, s[at] != 60 { at += 1 }
                add(HTMLWords.decoded(string(start, at)))
                continue
            }
            if matches("<!--", at: at) { at += 4; while at < count, !matches("-->", at: at) { at += 1 }; at = min(at + 3, count); continue }
            if matches("<![cdata[", at: at) { let start = at + 9; at = start; while at < count, !matches("]]>", at: at) { at += 1 }; add(string(start, at)); at = min(at + 3, count); continue }
            guard at + 1 < count, case let next = s[at + 1], next == 47 || next == 33 || next == 63 || (next | 32 >= 97 && next | 32 <= 122) else { add("<"); at += 1; continue }
            if next == 33 || next == 63 { while at < count, s[at] != 62 { at += 1 }; at += 1; continue }
            let isEnd = next == 47
            at += isEnd ? 2 : 1
            let start = at
            while at < count, ![9, 10, 13, 32, 47, 62].contains(s[at]) { at += 1 }
            var name = string(start, at).lowercased()
            // (e-books: "epub:switch", "svg:image")
            if let colon = name.lastIndex(of: ":") { name = String(name[name.index(after: colon)...]) }
            let node = HTMLNode(name)
            var closesItself = false
            while at < count, s[at] != 62 {
                if [9, 10, 13, 32].contains(s[at]) { at += 1; continue }
                if s[at] == 47 { closesItself = true; at += 1; continue }
                closesItself = false
                let from = at
                while at < count, ![9, 10, 13, 32, 47, 61, 62].contains(s[at]) { at += 1 }
                let key = string(from, at).lowercased()
                while at < count, [9, 10, 13, 32].contains(s[at]) { at += 1 }
                guard at < count, s[at] == 61 else { if from == at { at += 1 }; if !key.isEmpty { node.attributes[key] = "" }; continue }
                at += 1
                while at < count, [9, 10, 13, 32].contains(s[at]) { at += 1 }
                guard at < count else { break }
                if s[at] == 34 || s[at] == 39 {
                    let quote = s[at], begin = at + 1
                    at = begin
                    while at < count, s[at] != quote { at += 1 }
                    node.attributes[key] = HTMLWords.decoded(string(begin, at))
                    at += 1
                } else {
                    let begin = at
                    while at < count, ![9, 10, 13, 32, 62].contains(s[at]) { at += 1 }
                    node.attributes[key] = HTMLWords.decoded(string(begin, at))
                }
            }
            at = min(at + 1, count)
            if isEnd {
                if let place = open.lastIndex(where: { $0.tag == name }), place > 0 { open.removeSubrange(place...) }
                continue
            }
            while open.count > 1, closes(name, open[open.count - 1].tag) { open.removeLast() }
            open[open.count - 1].children.append(node)
            if name == "script" || name == "style" || name == "textarea" {
                let begin = at
                while at < count, !matches("</" + name, at: at) { at += 1 }
                node.children.append(HTMLNode("#text", text: string(begin, at)))
                while at < count, s[at] != 62 { at += 1 }
                at = min(at + 1, count)
            } else if !empty.contains(name), !closesItself, open.count < 180 { open.append(node) }
        }
        return root
    }
}

private struct HTMLWalker {
    /// How big the letters of each class are, and whether they're bold: macOS writes headings that way.
    struct Look { var size: Double?, isBold = false, isItalic = false }
    let looks: [String: Look]
    let normal: Double

    init(sizes: ([String: Look], Double)) { (looks, normal) = sizes }

    static func sizes(_ root: HTMLNode) -> ([String: Look], Double) {
        var looks: [String: Look] = [:]
        func visit(_ node: HTMLNode, _ depth: Int) {
            if node.tag == "style" { for child in node.children { read(child.text) } }
            if depth < 100 { node.children.forEach { visit($0, depth + 1) } }
        }
        func read(_ css: String) {
            for rule in css.components(separatedBy: "}") {
                let parts = rule.components(separatedBy: "{")
                guard parts.count == 2 else { continue }
                var look = Look()
                for line in parts[1].components(separatedBy: ";") {
                    let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                    guard pair.count == 2 else { continue }
                    if pair[0] == "font" || pair[0] == "font-size" {
                        for word in pair[1].split(whereSeparator: { $0 == " " || $0 == "/" }) { if let size = Double(word.replacingOccurrences(of: "px", with: "").replacingOccurrences(of: "pt", with: "")) { look.size = size; break } }
                    }
                    if pair[0].hasPrefix("font"), pair[1].contains("bold") || pair[1] == "700" { look.isBold = true }
                    if pair[0].hasPrefix("font"), pair[1].contains("italic") { look.isItalic = true }
                }
                for name in parts[0].components(separatedBy: ",") {
                    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let dot = name.lastIndex(of: "."), !name.contains(" ") { looks[String(name[name.index(after: dot)...])] = look }
                }
            }
        }
        visit(root, 0)
        // The size most of the words have.
        var letters: [Double: Int] = [:]
        func count(_ node: HTMLNode, _ size: Double?, _ depth: Int) {
            let own = node.attributes["class"].flatMap { looks[$0]?.size } ?? size
            if node.tag == "#text", let own { letters[own, default: 0] += node.text.count }
            if depth < 100, node.tag != "style" { node.children.forEach { count($0, own, depth + 1) } }
        }
        count(root, nil, 0)
        return (looks, letters.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 12)
    }

    private static let skipped: Set<String> = ["head", "script", "style", "title", "noscript", "template", "svg", "math", "iframe", "button", "select", "input", "form#"]
    private static let blockTags: Set<String> = ["p", "div", "ul", "ol", "table", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "pre", "hr", "section", "article", "header", "footer", "aside", "main", "nav", "figure", "figcaption", "form", "dl", "dt", "dd", "address", "body", "html", "center", "details", "summary", "fieldset", "li", "tr", "td", "tbody", "thead"]

    private func holdsBlocks(_ node: HTMLNode, _ depth: Int = 0) -> Bool { depth < 60 && node.children.contains { Self.blockTags.contains($0.tag) || (!$0.children.isEmpty && holdsBlocks($0, depth + 1)) } }

    mutating func blocks(_ nodes: [HTMLNode], _ depth: Int = 0) -> [Prose.Block] {
        var out: [Prose.Block] = [], line: [HTMLNode] = []
        func paragraph(_ nodes: [HTMLNode], _ look: Look? = nil) {
            var style: Prose.Style = []
            if look?.isBold == true { style.insert(.bold) }
            if look?.isItalic == true { style.insert(.italic) }
            let spans = Prose.tidy(spans(nodes, style, nil))
            guard !spans.isEmpty else { return }
            if spans.count == 1, let picture = spans[0].picture { out.append(.picture(picture, words: spans[0].text)) } else if let size = look?.size, size >= normal * 1.18, Prose.plain(spans).count < 200 {
                let level = size >= normal * 1.9 ? 1 : size >= normal * 1.4 ? 2 : 3
                out.append(.heading(level, Self.light(spans)))
            } else { out.append(.paragraph(spans)) }
        }
        func close() { if !line.isEmpty { paragraph(line); line = [] } }
        guard depth < 60 else { return [] }
        for node in nodes where !Self.skipped.contains(node.tag) {
            guard Self.blockTags.contains(node.tag) || holdsBlocks(node) else { line.append(node); continue }
            close()
            switch node.tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let spans = Prose.tidy(spans(node.children, [], nil))
                if !spans.isEmpty { out.append(.heading(Int(String(node.tag.last!))!, Self.light(spans))) }
            case "ul", "ol":
                var items: [[Prose.Block]] = []
                for child in node.children where !Self.skipped.contains(child.tag) {
                    // A list right inside a list belongs to the item before.
                    if child.tag == "ul" || child.tag == "ol" { let inner = blocks([child], depth + 1); if items.isEmpty { items.append(inner) } else { items[items.count - 1] += inner } } else if child.tag != "#text" || !child.text.allSatisfy(\.isWhitespace) {
                        let inner = blocks(child.tag == "li" ? child.children : [child], depth + 1)
                        if !inner.isEmpty { items.append(inner) }
                    }
                }
                if !items.isEmpty { out.append(.list(isNumbered: node.tag == "ol", start: node.attributes["start"].flatMap(Int.init) ?? 1, items: items)) }
            case "blockquote":
                let inner = blocks(node.children, depth + 1)
                if !inner.isEmpty { out.append(.quote(inner)) }
            case "pre":
                var words = "", language = ""
                func gather(_ node: HTMLNode) {
                    if node.tag == "#text" { words += node.text } else if node.tag == "br" { words += "\n" }
                    if node.tag == "code", let name = node.attributes["class"]?.split(separator: " ").first(where: { $0.hasPrefix("language-") }) { language = String(name.dropFirst(9)) }
                    node.children.forEach(gather)
                }
                gather(node)
                if words.hasPrefix("\n") { words.removeFirst() }
                out.append(.code(words.hasSuffix("\n") || words.isEmpty ? words : words + "\n", language: language))
            case "hr": out.append(.rule)
            case "table":
                var rows: [[[Prose.Span]]] = [], hasHead = false
                func gather(_ nodes: [HTMLNode], _ isHead: Bool) {
                    for child in nodes {
                        if child.tag == "tr" {
                            let cells = child.children.filter { $0.tag == "td" || $0.tag == "th" }
                            guard !cells.isEmpty else { continue }
                            if rows.isEmpty, isHead || cells.allSatisfy({ $0.tag == "th" }) { hasHead = true }
                            var row: [[Prose.Span]] = []
                            for cell in cells {
                                // Several paragraphs in a cell become lines.
                                var spans: [Prose.Span] = []
                                for block in blocks(cell.children, depth + 1) { if !spans.isEmpty { spans.append(Prose.Span(text: "\n")) }; spans += Self.spans(of: block) }
                                row.append(Prose.tidy(spans))
                                for _ in 1..<max(min(cell.attributes["colspan"].flatMap(Int.init) ?? 1, 50), 1) { row.append([]) }
                            }
                            rows.append(row)
                        } else if ["thead", "tbody", "tfoot"].contains(child.tag) { gather(child.children, child.tag == "thead") }
                    }
                }
                gather(node.children, false)
                // A table with a single cell is there for its looks.
                if rows.count == 1, rows[0].count == 1 { out += blocks(node.find("td")?.children ?? node.find("th")?.children ?? [], depth + 1) } else if !rows.isEmpty { out.append(.table(rows, hasHead: hasHead)) }
            case "dt": paragraph([node], Look(isBold: true))
            default:
                if holdsBlocks(node) { out += blocks(node.children, depth + 1) } else { paragraph(node.children, node.attributes["class"].flatMap { looks[$0] }) }
            }
        }
        close()
        return out
    }

    /// Headings are bold anyway.
    private static func light(_ spans: [Prose.Span]) -> [Prose.Span] { spans.map { span in var span = span; span.style.remove(.bold); return span } }

    /// The words of a block in one line.
    static func spans(of block: Prose.Block) -> [Prose.Span] {
        switch block {
        case .heading(_, let spans), .paragraph(let spans): return spans
        case .list(let isNumbered, let start, let items):
            return items.enumerated().flatMap { i, item in [Prose.Span(text: (i > 0 ? "\n" : "") + (isNumbered ? "\(start + i). " : "• "))] + item.flatMap { spans(of: $0) } }
        case .quote(let inner): return inner.flatMap { spans(of: $0) }
        case .code(let code, _): return [Prose.Span(text: code.trimmingCharacters(in: .newlines), style: .code)]
        case .table(let rows, _): return rows.enumerated().flatMap { i, row in [Prose.Span(text: i > 0 ? "\n" : "")] + row.enumerated().flatMap { [Prose.Span(text: $0 > 0 ? "  " : "")] + $1 } }
        case .picture(let source, let words): return [Prose.Span(text: words, picture: source)]
        case .rule: return []
        }
    }

    func spans(_ nodes: [HTMLNode], _ style: Prose.Style, _ link: String?, _ depth: Int = 0) -> [Prose.Span] {
        var out: [Prose.Span] = []
        guard depth < 60 else { return out }
        for node in nodes where !Self.skipped.contains(node.tag) {
            switch node.tag {
            case "#text":
                // Any run of spaces and line breaks is one space.
                var words = "", wasSpace = out.last.map { $0.text.hasSuffix(" ") || $0.text.hasSuffix("\n") } ?? false
                for c in node.text { if c == " " || c.isNewline || c == "\t" { if !wasSpace { words += " " }; wasSpace = true } else { words.append(c); wasSpace = false } }
                if !words.isEmpty { out.append(Prose.Span(text: words, style: style, link: link)) }
            case "br": out.append(Prose.Span(text: "\n", style: [], link: nil))
            case "img", "image":
                if let source = node.attributes["src"] ?? node.attributes["href"] ?? node.attributes["xlink:href"], !source.isEmpty { out.append(Prose.Span(text: node.attributes["alt"] ?? "", link: link, picture: source)) }
            default:
                var inner = style
                switch node.tag {
                case "b", "strong": inner.insert(.bold)
                case "i", "em", "cite", "var", "dfn": inner.insert(.italic)
                case "code", "kbd", "samp", "tt": inner.insert(.code)
                case "s", "strike", "del": inner.insert(.struck)
                case "sup": inner.insert(.above)
                case "sub": inner.insert(.below)
                case "u", "ins": inner.insert(.underlined)
                default: break
                }
                if let look = node.attributes["class"].flatMap({ looks[$0] }) { if look.isBold { inner.insert(.bold) }; if look.isItalic { inner.insert(.italic) } }
                let target = node.tag == "a" ? node.attributes["href"].flatMap { $0.isEmpty || $0.hasPrefix("javascript:") ? nil : $0 } ?? link : link
                out += spans(node.children, inner, target, depth + 1)
            }
        }
        return out
    }
}
