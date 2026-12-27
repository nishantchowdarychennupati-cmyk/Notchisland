import Foundation

extension Prose {
    /// Markdown as GitHub writes it: headings, lists in lists, ticked boxes, tables, code, quotes, links and pictures.
    init(markdown text: String) {
        var reader = MarkdownReader(text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
        blocks = reader.read()
        title = reader.title
    }
}

private struct MarkdownReader {
    private var lines: [String]
    private(set) var title = ""
    /// "[name]: https://…", said once and used by name.
    private var links: [String: String] = [:]

    init(_ text: String) {
        lines = text.components(separatedBy: "\n").map { $0.contains("\t") ? Self.withoutTabs($0) : $0 }
        if lines.last == "" { lines.removeLast() }
        // Settings at the top, between two "---" lines: only the title matters.
        if lines.first == "---", let end = lines.dropFirst().firstIndex(where: { $0 == "---" || $0 == "..." }), end > 1, end < 60, lines[1..<end].allSatisfy({ $0.contains(":") || $0.hasPrefix(" ") || $0.hasPrefix("-") || $0.isEmpty || $0.hasPrefix("#") }), lines[1].contains(":") {
            for line in lines[1..<end] where line.lowercased().hasPrefix("title:") { title = line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: " \"'")) }
            lines.removeFirst(end + 1)
        }
        var rest: [String] = [], isCode = false
        for line in lines {
            if line.drop(while: { $0 == " " }).hasPrefix("```") { isCode.toggle() }
            if !isCode, let (name, link) = Self.definition(line) { links[name] = links[name] ?? link } else { rest.append(line) }
        }
        lines = rest
    }

    /// Tabs at the start of a line, and behind the marks of lists and quotes, as the spaces they stand for.
    private static func withoutTabs(_ line: String) -> String {
        var out = "", rest = Substring(line), column = 0
        while true {
            while let c = rest.first, c == " " || c == "\t" { let n = c == " " ? 1 : 4 - column % 4; out += String(repeating: " ", count: n); column += n; rest = rest.dropFirst() }
            // "- ", "12. ", ">": what's behind it can be set in as well.
            let digits = rest.prefix { $0.isASCII && $0.isNumber }.count, width = rest.first.map { "-*+>".contains($0) } == true ? 1 : (1...9).contains(digits) && rest.dropFirst(digits).first.map { ".)".contains($0) } == true ? digits + 1 : 0
            guard width > 0, let next = rest.dropFirst(width).first, next == " " || next == "\t" else { return out + rest }
            out += rest.prefix(width)
            column += width
            rest = rest.dropFirst(width)
        }
    }

    /// Where a link goes, without backslashes and codes.
    private static func target(_ raw: String) -> String {
        var out = "", rest = Substring(raw)
        while let c = rest.popFirst() { if c == "\\", let next = rest.first, next.isASCII, next.isPunctuation || next.isSymbol { out.append(next); rest = rest.dropFirst() } else { out.append(c) } }
        return entities(out)
    }

    private static func definition(_ line: String) -> (String, String)? {
        let s = line.drop { $0 == " " }
        guard line.count - s.count < 4, s.hasPrefix("["), !s.hasPrefix("[^"), let end = s.range(of: "]:") else { return nil }
        let name = s[s.index(after: s.startIndex)..<end.lowerBound], link = s[end.upperBound...].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return name.allSatisfy(\.isWhitespace) || link.isEmpty ? nil : (name.lowercased(), target(link.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))))
    }

    mutating func read() -> [Prose.Block] { blocks(lines, 0) }

    private static func indent(_ s: String) -> Int { s.prefix { $0 == " " }.count }
    private static func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " } }

    private static func isRule(_ s: String) -> Bool {
        let bare = s.filter { $0 != " " }
        return indent(s) < 4 && bare.count >= 3 && (bare.allSatisfy { $0 == "-" } || bare.allSatisfy { $0 == "*" } || bare.allSatisfy { $0 == "_" })
    }

    private static func fence(_ s: String) -> (mark: String, info: String)? {
        guard indent(s) < 4 else { return nil }
        let t = s.drop { $0 == " " }
        for c: Character in ["`", "~"] {
            let n = t.prefix { $0 == c }.count
            if n >= 3 { let info = t.dropFirst(n).trimmingCharacters(in: .whitespaces); return c == "`" && info.contains("`") ? nil : (String(repeating: c, count: n), info) }
        }
        return nil
    }

    private static func heading(_ s: String) -> (Int, String)? {
        guard indent(s) < 4 else { return nil }
        let t = s.trimmingCharacters(in: .whitespaces), n = t.prefix { $0 == "#" }.count
        guard (1...6).contains(n), t.count == n || t.dropFirst(n).first == " " || t.dropFirst(n).first == "\t" else { return nil }
        var words = t.dropFirst(n).trimmingCharacters(in: .whitespaces)
        // "## Like this ##"
        let tail = words.reversed().prefix { $0 == "#" }.count
        if tail > 0, tail == words.count || words.dropLast(tail).last == " " { words = words.dropLast(tail).trimmingCharacters(in: .whitespaces) }
        return (n, words)
    }

    /// "- ", "3. ": the mark, how far in the words start, and what they are.
    private static func item(_ s: String) -> (isNumbered: Bool, number: Int, mark: Character, inset: Int, rest: String)? {
        let lead = indent(s), t = s.dropFirst(lead)
        guard let first = t.first else { return nil }
        var width = 0, number = 1, mark = first
        if "-*+".contains(first) { width = 1 } else {
            let digits = t.prefix { $0.isASCII && $0.isNumber }
            guard !digits.isEmpty, digits.count < 10, let end = t.dropFirst(digits.count).first, end == "." || end == ")" else { return nil }
            (width, number, mark) = (digits.count + 1, Int(digits) ?? 1, end)
        }
        let rest = t.dropFirst(width), gap = rest.prefix { $0 == " " }.count
        guard rest.isEmpty || gap > 0, !isRule(s) else { return nil }
        // (More than four spaces: code inside the item.)
        let room = rest.isEmpty || gap == rest.count ? 1 : gap > 4 ? 1 : gap
        return (!"-*+".contains(first), number, mark, lead + width + room, String(rest.dropFirst(room)))
    }

    private static func cells(_ line: String) -> [String] {
        var out: [String] = [], cell = "", isCode = false, before: Character = " "
        for c in line.trimmingCharacters(in: .whitespaces) {
            if c == "`" { isCode.toggle() }
            if c == "|", before == "\\" { cell.removeLast(); cell.append("|") } else if c == "|", !isCode { out.append(cell); cell = "" } else { cell.append(c) }
            before = c
        }
        out.append(cell)
        if out.first?.allSatisfy({ $0 == " " }) == true { out.removeFirst() }
        if out.last?.allSatisfy({ $0 == " " }) == true, line.trimmingCharacters(in: .whitespaces).hasSuffix("|") { out.removeLast() }
        return out.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableRule(_ s: String) -> Bool { s.contains("-") && s.contains("|") && cells(s).allSatisfy { $0.contains("-") && $0.allSatisfy { "-: ".contains($0) } } }

    private func startsSomething(_ s: String) -> Bool {
        if Self.heading(s) != nil || Self.fence(s) != nil || Self.isRule(s) || s.drop(while: { $0 == " " }).hasPrefix(">") { return true }
        // (Only a list that starts at one can interrupt a paragraph.)
        return Self.item(s).map { !$0.rest.isEmpty && (!$0.isNumbered || $0.number == 1) } ?? false
    }

    private func blocks(_ lines: [String], _ depth: Int) -> [Prose.Block] {
        guard depth < 24 else { return [.paragraph([Prose.Span(text: lines.joined(separator: "\n"))])] }
        var out: [Prose.Block] = [], at = 0
        while at < lines.count {
            let line = lines[at]
            if Self.isBlank(line) { at += 1; continue }
            if Self.indent(line) >= 4 {
                var code: [String] = []
                while at < lines.count, Self.indent(lines[at]) >= 4 || Self.isBlank(lines[at]) { code.append(String(lines[at].dropFirst(4))); at += 1 }
                while code.last?.allSatisfy({ $0 == " " }) == true { code.removeLast() }
                out.append(.code(code.joined(separator: "\n") + "\n", language: ""))
                continue
            }
            if let (mark, info) = Self.fence(line) {
                let inset = Self.indent(line)
                var code: [String] = []
                at += 1
                while at < lines.count {
                    let t = lines[at].trimmingCharacters(in: .whitespaces)
                    if Self.indent(lines[at]) < 4, t.hasPrefix(mark), t.allSatisfy({ $0 == mark.first }) { break }
                    code.append(String(lines[at].dropFirst(min(Self.indent(lines[at]), inset))))
                    at += 1
                }
                at += 1
                out.append(.code(code.isEmpty ? "" : code.joined(separator: "\n") + "\n", language: info.split(separator: " ").first.map(String.init) ?? ""))
                continue
            }
            if let (level, words) = Self.heading(line) { out.append(.heading(level, inline(words))); at += 1; continue }
            if Self.isRule(line) { out.append(.rule); at += 1; continue }
            if line.drop(while: { $0 == " " }).hasPrefix(">") {
                var inner: [String] = []
                while at < lines.count, !Self.isBlank(lines[at]) {
                    let t = lines[at].drop { $0 == " " }
                    if t.hasPrefix(">") { inner.append(String(t.dropFirst(t.dropFirst().first == " " ? 2 : 1))) } else if startsSomething(lines[at]) { break } else { inner.append(t.allSatisfy { $0 == "=" } ? "\\" + t : String(t)) }
                    at += 1
                }
                out.append(.quote(blocks(inner, depth + 1)))
                continue
            }
            if let first = Self.item(line) {
                var items: [[Prose.Block]] = []
                while at < lines.count, let item = Self.item(lines[at]), item.isNumbered == first.isNumbered, item.mark == first.mark, Self.indent(lines[at]) < 4 {
                    var inner = [item.rest], hadGap = false
                    at += 1
                    while at < lines.count {
                        if Self.isBlank(lines[at]) { hadGap = true; inner.append(""); at += 1; continue }
                        if Self.indent(lines[at]) >= item.inset { inner.append(String(lines[at].dropFirst(item.inset))) } else if !hadGap, !startsSomething(lines[at]), Self.item(lines[at]) == nil {
                            // Goes on in the next line without being set in.
                            inner.append(lines[at].trimmingCharacters(in: .whitespaces))
                        } else { break }
                        hadGap = false
                        at += 1
                    }
                    while inner.count > 1, inner.last!.isEmpty { inner.removeLast() }
                    var parts = blocks(inner, depth + 1)
                    // Ticked and open boxes.
                    if case .paragraph(var spans)? = parts.first, let head = spans.first, head.style.isEmpty {
                        for (box, sign) in [("[ ] ", "☐ "), ("[x] ", "☑ "), ("[X] ", "☑ ")] where head.text.hasPrefix(box) { spans[0].text = sign + head.text.dropFirst(4); parts[0] = .paragraph(spans) }
                    }
                    items.append(parts)
                }
                out.append(.list(isNumbered: first.isNumbered, start: first.number, items: items))
                continue
            }
            if at + 1 < lines.count, line.contains("|"), Self.isTableRule(lines[at + 1]), Self.cells(line).count == Self.cells(lines[at + 1]).count {
                let columns = Self.cells(line).count
                var rows = [Self.cells(line).map { inline($0) }]
                at += 2
                while at < lines.count, !Self.isBlank(lines[at]), lines[at].contains("|") || !startsSomething(lines[at]) {
                    let row = Self.cells(lines[at])
                    rows.append((0..<columns).map { $0 < row.count ? inline(row[$0]) : [] })
                    at += 1
                }
                out.append(.table(rows, hasHead: true))
                continue
            }
            if line.hasPrefix("<"), line.dropFirst().first.map({ $0.isLetter || $0 == "/" || $0 == "!" }) == true, !line.hasPrefix("<http"), !line.hasPrefix("<mailto") {
                // A piece of a web page, up to the next empty line.
                var piece: [String] = []
                while at < lines.count, !Self.isBlank(lines[at]) { piece.append(lines[at]); at += 1 }
                out += Prose(html: piece.joined(separator: "\n")).blocks
                continue
            }
            var words: [String] = [], level = 0
            while at < lines.count, !Self.isBlank(lines[at]) {
                // A table can follow a line of text directly.
                if !words.isEmpty, at + 1 < lines.count, lines[at].contains("|"), Self.isTableRule(lines[at + 1]), Self.cells(lines[at]).count == Self.cells(lines[at + 1]).count { break }
                if !words.isEmpty {
                    let t = lines[at].trimmingCharacters(in: .whitespaces)
                    // A line of "=" or "-" under it makes it a heading.
                    if Self.indent(lines[at]) < 4, t.allSatisfy({ $0 == "=" }) || t.allSatisfy({ $0 == "-" }) { level = t.first == "=" ? 1 : 2; at += 1; break }
                    if startsSomething(lines[at]) { break }
                }
                words.append(String(lines[at].drop { $0 == " " }))
                at += 1
            }
            let spans = inline(words.joined(separator: "\n"))
            if level > 0 { out.append(.heading(level, spans)) } else if spans.count == 1, let picture = spans[0].picture, spans[0].link == nil { out.append(.picture(picture, words: spans[0].text)) } else if !spans.isEmpty { out.append(.paragraph(spans)) }
        }
        return out
    }

    // MARK: Inside a line

    private enum Piece {
        case text(String)
        case span(Prose.Span)
        /// A run of "*", "_" or "~" that may open or close something.
        case mark(Character, Int, opens: Bool, closes: Bool)
        case inner([Prose.Span])
    }

    private func inline(_ raw: String, _ depth: Int = 0) -> [Prose.Span] {
        let s = Array(raw)
        guard depth < 16 else { return [Prose.Span(text: raw)] }
        var pieces: [Piece] = [], text = "", at = 0
        func close() { if !text.isEmpty { pieces.append(.text(text)); text = "" } }
        func end(of open: Character, _ closing: Character, from start: Int) -> Int? {
            var level = 0, i = start
            while i < s.count {
                if s[i] == "\\" { i += 2; continue }
                if s[i] == open { level += 1 } else if s[i] == closing { level -= 1; if level == 0 { return i } }
                i += 1
            }
            return nil
        }
        while at < s.count {
            let c = s[at]
            switch c {
            case "\\" where at + 1 < s.count:
                let next = s[at + 1]
                if next == "\n" { text += "\n"; at += 2 } else if next.isASCII, next.isPunctuation || next.isSymbol { text.append(next); at += 2 } else { text.append(c); at += 1 }
            case "`":
                let n = s[at...].prefix { $0 == "`" }.count
                var i = at + n, found: Int?
                while i < s.count { if s[i] == "`" { let m = s[i...].prefix { $0 == "`" }.count; if m == n { found = i; break }; i += m } else { i += 1 } }
                if let found {
                    var code = String(s[(at + n)..<found]).replacingOccurrences(of: "\n", with: " ")
                    if code.count > 2, code.hasPrefix(" "), code.hasSuffix(" "), !code.allSatisfy({ $0 == " " }) { code = String(code.dropFirst().dropLast()) }
                    close()
                    pieces.append(.span(Prose.Span(text: code, style: .code)))
                    at = found + n
                } else { text += String(repeating: "`", count: n); at += n }
            case "!" where at + 1 < s.count && s[at + 1] == "[", "[":
                let isPicture = c == "!", start = isPicture ? at + 1 : at
                guard let stop = end(of: "[", "]", from: start) else { text.append(c); at += 1; continue }
                let words = String(s[(start + 1)..<stop])
                var target: String?, next = stop + 1
                if next < s.count, s[next] == "(", let last = end(of: "(", ")", from: next) {
                    var inside = String(s[(next + 1)..<last]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if inside.hasPrefix("<"), let close = inside.firstIndex(of: ">") { inside = String(inside[inside.index(after: inside.startIndex)..<close]) } else if let gap = inside.firstIndex(where: { $0 == " " || $0 == "\n" }) { inside = String(inside[..<gap]) }
                    (target, next) = (Self.target(inside), last + 1)
                } else if next < s.count, s[next] == "[", let last = end(of: "[", "]", from: next) {
                    let name = String(s[(next + 1)..<last])
                    if let link = links[(name.isEmpty ? words : name).lowercased()] { (target, next) = (link, last + 1) }
                } else if let link = links[words.lowercased()] { target = link }
                guard let target else { text.append(c); at += 1; continue }
                close()
                if isPicture { pieces.append(.span(Prose.Span(text: Prose.plain(inline(words, depth + 1)), picture: target))) } else { pieces.append(.inner(inline(words, depth + 1).map { var span = $0; span.link = target; return span })) }
                at = next
            case "<":
                guard let stop = s[at...].firstIndex(of: ">") else { text.append(c); at += 1; continue }
                let inside = String(s[(at + 1)..<stop])
                if !inside.contains(" "), inside.contains(":") || inside.contains("@"), !inside.hasPrefix("/"), inside.first?.isLetter == true {
                    close()
                    pieces.append(.span(Prose.Span(text: inside, link: inside.contains(":") ? inside : "mailto:" + inside)))
                    at = stop + 1
                } else if let first = inside.first, first.isLetter || first == "/" || first == "!" {
                    // A tag from a web page: a line break counts, small letters above and below too, the rest is skipped.
                    let tag = inside.lowercased().prefix { $0.isLetter || $0 == "/" }
                    if tag == "br" || tag == "br/" { text += "\n"; at = stop + 1; continue }
                    if let style: Prose.Style = ["sup": .above, "sub": .below, "u": .underlined, "b": .bold, "strong": .bold, "i": .italic, "em": .italic, "code": .code, "kbd": .code, "s": .struck, "del": .struck][String(tag)] {
                        let closing = Array("</\(tag)>")
                        var i = stop + 1
                        while i + closing.count <= s.count, String(s[i..<(i + closing.count)]).lowercased() != String(closing) { i += 1 }
                        if i + closing.count <= s.count {
                            close()
                            pieces.append(.inner(inline(String(s[(stop + 1)..<i]), depth + 1).map { var span = $0; span.style.insert(style); return span }))
                            at = i + closing.count
                            continue
                        }
                    }
                    at = stop + 1
                } else { text.append(c); at += 1 }
            case "&":
                if let stop = s[at...].prefix(12).firstIndex(of: ";"), case let code = String(s[at...stop]), case let sign = Self.entities(code), sign != code { text += sign; at = stop + 1 } else { text.append(c); at += 1 }
            case "\n":
                // Two spaces at the end of a line keep the break; otherwise it's a space.
                let spaces = text.reversed().prefix { $0 == " " }.count
                text = String(text.dropLast(spaces)) + (spaces >= 2 ? "\n" : " ")
                at += 1
            case "*", "_", "~":
                let n = s[at...].prefix { $0 == c }.count, before: Character = at > 0 ? s[at - 1] : " ", after: Character = at + n < s.count ? s[at + n] : " "
                if c == "~", n != 2 { text += String(repeating: "~", count: n); at += n; continue }
                func isSpace(_ c: Character) -> Bool { c.isWhitespace }
                func isSign(_ c: Character) -> Bool { c.isPunctuation || c.isSymbol }
                let left = !isSpace(after) && (!isSign(after) || isSpace(before) || isSign(before)), right = !isSpace(before) && (!isSign(before) || isSpace(after) || isSign(after))
                close()
                pieces.append(.mark(c, n, opens: c == "_" ? left && (!right || isSign(before)) : left, closes: c == "_" ? right && (!left || isSign(after)) : right))
                at += n
            case "h" where text.last.map({ !$0.isLetter && !$0.isNumber }) ?? true && (String(s[at...].prefix(8)) == "https://" || String(s[at...].prefix(7)) == "http://"):
                // A bare address.
                var link = String(s[at...].prefix { !$0.isWhitespace && !"<>\"`|".contains($0) })
                while let last = link.last, ".,;:!?*_~'".contains(last) || (last == ")" && !link.contains("(")) { link.removeLast() }
                close()
                pieces.append(.span(Prose.Span(text: link, link: link)))
                at += link.count
            default: text.append(c); at += 1
            }
        }
        close()
        return Prose.tidy(Self.paired(pieces))
    }

    /// Finds which marks belong together, from the inside out.
    private static func paired(_ raw: [Piece]) -> [Prose.Span] {
        var pieces = raw, closer = 0
        while closer < pieces.count {
            guard case .mark(let c, let n, _, true) = pieces[closer] else { closer += 1; continue }
            var opener = closer - 1, found = false
            while opener >= 0 {
                if case .mark(let d, let m, true, let alsoCloses) = pieces[opener], d == c {
                    // (The rule of three, so that "**a*b**" comes out right.)
                    if case .mark(_, _, let alsoOpens, _) = pieces[closer], alsoCloses || alsoOpens, (n + m) % 3 == 0, !(n % 3 == 0 && m % 3 == 0) { opener -= 1; continue }
                    let used = c == "~" ? 2 : min(n, m) >= 2 ? 2 : 1, style: Prose.Style = c == "~" ? .struck : used == 2 ? .bold : .italic
                    let inner = spans(Array(pieces[(opener + 1)..<closer])).map { span -> Prose.Span in var span = span; if !span.style.contains(.code) || span.picture == nil { span.style.insert(style) }; return span }
                    var new: [Piece] = []
                    if m > used, case .mark(_, _, let o, let k) = pieces[opener] { new.append(.mark(c, m - used, opens: o, closes: k)) }
                    new.append(.inner(inner))
                    let place = opener + new.count
                    if n > used, case .mark(_, _, let o, let k) = pieces[closer] { new.append(.mark(c, n - used, opens: o, closes: k)) }
                    pieces.replaceSubrange(opener...closer, with: new)
                    (closer, found) = (place, true)
                    break
                }
                opener -= 1
            }
            if !found { closer += 1 }
        }
        return spans(pieces)
    }

    private static func spans(_ pieces: [Piece]) -> [Prose.Span] {
        pieces.flatMap { piece -> [Prose.Span] in
            switch piece {
            case .text(let s): return [Prose.Span(text: s)]
            case .span(let span): return [span]
            case .mark(let c, let n, _, _): return [Prose.Span(text: String(repeating: c, count: n))]
            case .inner(let spans): return spans
            }
        }
    }

    static func entities(_ s: String) -> String { HTMLWords.decoded(s) }
}
