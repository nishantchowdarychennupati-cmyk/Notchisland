import Foundation

/// YAML and TOML: the settings files of most projects.
extension Tree {
    // MARK: Writing YAML

    func yaml() -> String {
        func scalar(_ value: Tree) -> String {
            guard case .text(let s) = value else { return value == .nothing ? "null" : value.plain }
            return Self.isPlainYAML(s) ? s : Self.quoted(s)
        }
        func put(_ value: Tree, _ level: Int) -> String {
            let space = String(repeating: "  ", count: level)
            switch value {
            case .map(let pairs) where !pairs.isEmpty:
                return pairs.map { pair in
                    let key = Self.isPlainYAML(pair.key) ? pair.key : Self.quoted(pair.key)
                    switch pair.value {
                    case .map(let inner) where !inner.isEmpty: return "\(space)\(key):\n" + put(pair.value, level + 1)
                    case .list(let inner) where !inner.isEmpty: return "\(space)\(key):\n" + put(pair.value, level + 1)
                    case .text(let s) where s.contains("\n") && !s.contains("\r") && s.first != " " && s.first != "\n" && !s.contains("\t"):
                        // Several lines stay readable. The mark says what happens to the line breaks at the end.
                        let ends = s.reversed().prefix { $0 == "\n" }.count, body = String(s.dropLast(ends)), mark = ends == 0 ? "-" : ends == 1 ? "" : "+"
                        let lines = body.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? "" : "\(space)  \($0)" }
                        return "\(space)\(key): |\(mark)\n" + lines.joined(separator: "\n") + "\n" + String(repeating: "\n", count: max(ends - 1, 0))
                    default: return "\(space)\(key): \(inlineEmpty(pair.value) ?? scalar(pair.value))\n"
                    }
                }.joined()
            case .list(let all) where !all.isEmpty:
                return all.map { item in
                    if item.isSimple || item.count == 1 { return "\(space)- \(inlineEmpty(item) ?? scalar(item))\n" }
                    // The first line goes right behind the dash.
                    return "\(space)- " + String(put(item, level + 1).dropFirst((level + 1) * 2))
                }.joined()
            default: return space + (inlineEmpty(value) ?? scalar(value)) + "\n"
            }
        }
        func inlineEmpty(_ value: Tree) -> String? {
            switch value {
            case .map(let pairs) where pairs.isEmpty: return "{}"
            case .list(let all) where all.isEmpty: return "[]"
            default: return nil
            }
        }
        return put(self, 0)
    }

    /// Whether YAML reads the bare letters back as the same text.
    private static func isPlainYAML(_ s: String) -> Bool {
        guard let first = s.first, let last = s.last, !first.isWhitespace, !last.isWhitespace else { return false }
        if "-?:,[]{}#&*!|>'\"%@`=<~".contains(first) || last == ":" || s.contains(": ") || s.contains(" #") || s.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) { return false }
        if first.isNumber || first == "+" || first == "." { return !(Double(s) != nil || s.replacingOccurrences(of: "_", with: "").allSatisfy(\.isNumber) || looksLikeTime(s)) }
        return !["null", "true", "false", "yes", "no", "on", "off", "y", "n", "nan", "inf"].contains(s.lowercased())
    }

    private static func looksLikeTime(_ s: String) -> Bool { s.allSatisfy { $0.isNumber || ":-.TZ +".contains($0) } }

    // MARK: Reading YAML

    /// Blocks, lists, quoted and multi-line text, {…} and […], comments, names for repeated parts (&a, *a, <<).
    /// Several documents in one file become a list.
    init(yaml text: String) throws {
        var documents: [Tree] = [], lines: [YAMLReader.Line] = [], number = 0, hasMark = false
        func close() throws {
            defer { lines = [] }
            guard hasMark || !lines.allSatisfy(\.isBlank) else { return }
            var reader = YAMLReader(lines: lines)
            documents.append(try reader.document())
        }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            number += 1
            let line = number == 1 && raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
            if line == "---" || line.hasPrefix("--- ") {
                if !lines.allSatisfy(\.isBlank) || hasMark { try close() }
                (lines, hasMark) = ([], true)
                if line.count > 4 { lines.append(.init(raw: String(line.dropFirst(4)), number: number)) }
            } else if line == "..." { try close(); hasMark = false } else if !(line.hasPrefix("%") && lines.isEmpty) { lines.append(.init(raw: line, number: number)) }
        }
        try close()
        self = documents.count == 1 ? documents[0] : documents.isEmpty ? .nothing : .list(documents)
    }

    fileprivate struct YAMLReader {
        struct Line {
            let raw: String, number: Int, indent: Int, body: String
            var isBlank: Bool { body.isEmpty }
            init(raw: String, number: Int) {
                (self.raw, self.number) = (raw, number)
                indent = raw.prefix { $0 == " " }.count
                body = YAMLReader.withoutComment(String(raw.dropFirst(indent))).yamlTrimmed
            }
            init(raw: String, number: Int, indent: Int, body: String) { (self.raw, self.number, self.indent, self.body) = (raw, number, indent, body) }
        }

        var lines: [Line]
        var at = 0
        var depth = 0
        var names: [String: Tree] = [:]
        /// How much the repeated parts have grown to: a few lines can ask for billions of copies.
        var copies = 0

        init(lines: [Line]) { self.lines = lines }

        func fail(_ words: String) -> Trouble { Trouble(words: "\(words) on line \(lines.indices.contains(at) ? lines[at].number : lines.last?.number ?? 1)") }

        /// Without what follows " #" outside of quotes.
        static func withoutComment(_ s: String) -> String {
            guard s.contains("#") else { return s }
            var quote: Character?, before: Character = " ", out = ""
            for c in s {
                if let q = quote { if c == q, !(q == "\"" && before == "\\") { quote = nil } } else if (c == "\"" || c == "'") && (before == " " || "[{,:".contains(before)) { quote = c } else if c == "#", before == " " || before == "\t" { break }
                out.append(c)
                before = c
            }
            return out
        }

        mutating func skipBlank() { while at < lines.count, lines[at].isBlank { at += 1 } }

        mutating func document() throws -> Tree {
            skipBlank()
            guard at < lines.count else { return .nothing }
            let value = try block(lines[at].indent)
            skipBlank()
            guard at >= lines.count else { throw fail("The spaces at the start don't fit") }
            return value
        }

        /// Everything from here that's indented by `indent`.
        mutating func block(_ indent: Int) throws -> Tree {
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { throw fail("Too many levels") }
            let line = lines[at]
            if line.raw.dropFirst(line.raw.prefix { $0 == " " }.count).hasPrefix("\t") { throw fail("There's a tab at the start") }
            if line.body == "-" || line.body.hasPrefix("- ") { return try sequence(indent) }
            if Self.key(line.body) != nil { return try mapping(indent) }
            return try loose()
        }

        mutating func sequence(_ indent: Int) throws -> Tree {
            var all: [Tree] = []
            while true {
                skipBlank()
                guard at < lines.count, lines[at].indent == indent, lines[at].body == "-" || lines[at].body.hasPrefix("- ") else { break }
                let line = lines[at], rest = String(line.body.dropFirst()), gap = rest.prefix { $0 == " " }.count, body = String(rest.dropFirst(gap))
                if body.isEmpty { at += 1; all.append(try below(indent)); continue }
                // What stands behind the dash is a block of its own, that much further in.
                if body == "-" || body.hasPrefix("- ") || Self.key(body) != nil {
                    lines[at] = Line(raw: String(repeating: " ", count: indent + 1 + gap) + body, number: line.number, indent: indent + 1 + gap, body: body)
                    all.append(try block(indent + 1 + gap))
                } else { all.append(try value(body, indent)) }
            }
            return .list(all)
        }

        mutating func mapping(_ indent: Int) throws -> Tree {
            var pairs: [Pair] = [], places: [String: Int] = [:]
            while true {
                skipBlank()
                guard at < lines.count, lines[at].indent == indent, let (key, rest) = Self.key(lines[at].body) else { break }
                let value: Tree
                if rest.isEmpty {
                    at += 1
                    skipBlank()
                    // A list may stand right under its name, without being further in.
                    if at < lines.count, lines[at].indent == indent, lines[at].body == "-" || lines[at].body.hasPrefix("- ") { value = try sequence(indent) } else { value = try below(indent) }
                } else { value = try self.value(rest, indent) }
                if key == "<<" {
                    // Everything from the parts named here, except what's written out.
                    let parts: [Tree]
                    if case .list(let all) = value { parts = all } else { parts = [value] }
                    for case .map(let inner) in parts { for pair in inner where places[pair.key] == nil { places[pair.key] = pairs.count; pairs.append(pair) } }
                } else if let place = places[key] { pairs[place].value = value } else { places[key] = pairs.count; pairs.append(Pair(key, value)) }
            }
            if at < lines.count, lines[at].indent > indent { throw fail("The spaces at the start don't fit") }
            return .map(pairs)
        }

        /// What's further in than `indent`, or nothing.
        mutating func below(_ indent: Int) throws -> Tree {
            skipBlank()
            guard at < lines.count, lines[at].indent > indent else { return .nothing }
            return try block(lines[at].indent)
        }

        /// A value that starts on this line, behind its name or dash.
        mutating func value(_ raw: String, _ indent: Int) throws -> Tree {
            guard let first = raw.first else { at += 1; return .nothing }
            switch first {
            case "&":
                let name = String(raw.dropFirst().prefix { !$0.isWhitespace }), rest = raw.dropFirst(name.count + 1).yamlTrimmed
                let value: Tree
                if rest.isEmpty { at += 1; value = try below(indent) } else { value = try self.value(rest, indent) }
                names[name] = value
                return value
            case "*":
                at += 1
                return try named(String(raw.dropFirst()).yamlTrimmed)
            case "!":
                // A type: "!!str 12" is text, the others say what the value already looks like.
                let kind = raw.prefix { !$0.isWhitespace }, rest = raw.dropFirst(kind.count).yamlTrimmed
                if rest.isEmpty { at += 1; return try below(indent) }
                let value = try self.value(rest, indent)
                return kind == "!!str" && value.isSimple ? .text(value.plain) : value
            case "|", ">": return try lined(raw, indent)
            case "[", "{":
                var text = raw
                at += 1
                while !Self.isClosed(text) {
                    guard at < lines.count else { throw fail("A bracket is missing") }
                    let next = lines[at].raw.yamlTrimmed
                    if let quote = Self.state(text).1 { text = Self.joined(text, next, quote) } else if !next.isEmpty { text += " " + lines[at].body }
                    at += 1
                }
                var flow = Flow(letters: Array(text), names: names)
                let value = try flow.whole()
                return value
            case "\"", "'":
                var text = raw
                at += 1
                while Self.endOfQuote(text) == nil {
                    guard at < lines.count else { throw fail("A quote is missing") }
                    text = Self.joined(text, lines[at].raw.yamlTrimmed, first)
                    at += 1
                }
                return .text(Self.unquoted(text))
            default:
                at += 1
                var text = raw
                while at < lines.count, !lines[at].isBlank, lines[at].indent > indent, Self.key(lines[at].body) == nil { text += " " + lines[at].body; at += 1 }
                return Self.scalar(text)
            }
        }

        /// Bare text as the whole document or item, perhaps over several lines.
        mutating func loose() throws -> Tree { try value(lines[at].body, lines[at].indent - 1) }

        mutating func named(_ name: String) throws -> Tree {
            guard let value = names[name] else { throw fail("“\(name)” isn't named anywhere above") }
            copies += value.count
            guard copies < 2_000_000 else { throw fail("The file repeats itself too often") }
            return value
        }

        /// Text over several lines: "|" keeps the breaks, ">" joins them.
        mutating func lined(_ head: String, _ indent: Int) throws -> Tree {
            let folds = head.hasPrefix(">"), keep = head.contains("+"), strip = head.contains("-"), given = head.compactMap(\.wholeNumberValue).first
            at += 1
            var body: [String] = [], inner = given.map { max(indent, 0) + $0 }
            while at < lines.count {
                let line = lines[at], blank = line.raw.yamlTrimmed.isEmpty
                if blank { body.append(""); at += 1; continue }
                if inner == nil { inner = line.indent }
                guard line.indent >= inner!, line.indent > indent else { break }
                body.append(String(line.raw.dropFirst(inner!)))
                at += 1
            }
            var ends = 0
            while body.last?.isEmpty == true { body.removeLast(); ends += 1 }
            guard !body.isEmpty else { return .text(keep ? String(repeating: "\n", count: ends) : "") }
            var text = ""
            if folds {
                for (i, line) in body.enumerated() {
                    if i > 0 {
                        let before = body[i - 1]
                        if line.isEmpty { text += "\n" } else if !before.isEmpty { text += line.hasPrefix(" ") || before.hasPrefix(" ") ? "\n" : " " }
                    }
                    text += line
                }
            } else { text = body.joined(separator: "\n") }
            return .text(text + (strip ? "" : keep ? String(repeating: "\n", count: ends + 1) : "\n"))
        }

        // MARK: Pieces

        /// "name: value" → the name and what follows; nil when the line isn't one.
        static func key(_ body: String) -> (String, String)? {
            guard let first = body.first else { return nil }
            if first == "\"" || first == "'" {
                guard let end = endOfQuote(body) else { return nil }
                let rest = body[body.index(after: end)...].drop { $0 == " " }
                guard rest.hasPrefix(":"), rest.count == 1 || rest.dropFirst().first == " " else { return nil }
                return (unquoted(String(body[...end])), rest.dropFirst().yamlTrimmed)
            }
            if "[{#|>%@`".contains(first) { return nil }
            var name = Substring(body)
            if first == "?", name.hasPrefix("? ") { name = name.dropFirst(2) }
            var at = name.startIndex
            while at < name.endIndex {
                let next = name.index(after: at)
                if name[at] == ":", next == name.endIndex || name[next] == " " || name[next] == "\t" {
                    let key = name[..<at].yamlTrimmed
                    return key.isEmpty ? nil : (key, name[next...].yamlTrimmed)
                }
                at = next
            }
            return nil
        }

        static func scalar(_ raw: String) -> Tree {
            let s = raw.yamlTrimmed
            switch s {
            case "", "~", "null", "Null", "NULL": return .nothing
            case "true", "True", "TRUE": return .truth(true)
            case "false", "False", "FALSE": return .truth(false)
            default:
                if Tree.isNumber(s) { return .number(s) }
                // 0x1F, 0o17 and 1_000 are numbers too.
                if s.hasPrefix("0x"), let n = UInt64(s.dropFirst(2), radix: 16) { return .number("\(n)") }
                if s.hasPrefix("0o"), let n = UInt64(s.dropFirst(2), radix: 8) { return .number("\(n)") }
                return .text(s)
            }
        }

        static func endOfQuote(_ s: String) -> String.Index? {
            guard let quote = s.first else { return nil }
            var at = s.index(after: s.startIndex)
            while at < s.endIndex {
                let next = s.index(after: at)
                if quote == "\"", s[at] == "\\" { at = next < s.endIndex ? s.index(after: next) : next; continue }
                if s[at] == quote {
                    if quote == "'", next < s.endIndex, s[next] == "'" { at = s.index(after: next); continue }
                    return at
                }
                at = next
            }
            return nil
        }

        static func unquoted(_ s: String) -> String {
            guard let quote = s.first, let end = endOfQuote(s) else { return s }
            let inner = String(s[s.index(after: s.startIndex)..<end])
            return quote == "'" ? inner.replacingOccurrences(of: "''", with: "'") : Tree.unescaped(inner)
        }

        static func isClosed(_ s: String) -> Bool { let (open, quote) = state(s); return open <= 0 && quote == nil }

        /// Text in quotes that goes on in the next line: a line break is a space, an empty line a line break, and in
        /// double quotes a backslash at the end joins the two directly.
        static func joined(_ text: String, _ next: String, _ quote: Character) -> String {
            if quote == "\"", text.reversed().prefix(while: { $0 == "\\" }).count % 2 == 1 { return String(text.dropLast()) + next }
            return text + (next.isEmpty ? "\n" : (text.hasSuffix("\n") ? "" : " ") + next)
        }

        /// How many brackets are open, and the quote it ends inside of.
        private static func state(_ s: String) -> (Int, Character?) {
            var open = 0, quote: Character?, before: Character = " "
            for c in s {
                if let q = quote { if c == q, !(q == "\"" && before == "\\") { quote = nil } } else if c == "\"" || c == "'", " [{,:".contains(before) { quote = c } else if c == "[" || c == "{" { open += 1 } else if c == "]" || c == "}" { open -= 1 }
                before = before == "\\" && c == "\\" ? " " : c
            }
            return (open, quote)
        }

        /// {a: 1, b: [x, "y"]} on one line.
        struct Flow {
            let letters: [Character]
            let names: [String: Tree]
            var at = 0
            var depth = 0

            init(letters: [Character], names: [String: Tree]) { (self.letters, self.names) = (letters, names) }

            mutating func skip() { while at < letters.count, letters[at] == " " || letters[at] == "\t" || letters[at] == "\n" { at += 1 } }

            mutating func whole() throws -> Tree {
                let value = try self.value()
                skip()
                guard at == letters.count else { throw Trouble(words: "There's something behind the bracket") }
                return value
            }

            mutating func value() throws -> Tree {
                depth += 1
                defer { depth -= 1 }
                guard depth < 200 else { throw Trouble(words: "Too many levels") }
                skip()
                guard at < letters.count else { throw Trouble(words: "A bracket is missing") }
                switch letters[at] {
                case "[":
                    at += 1
                    var all: [Tree] = []
                    while true {
                        skip()
                        guard at < letters.count else { throw Trouble(words: "A “]” is missing") }
                        if letters[at] == "]" { at += 1; return .list(all) }
                        all.append(try value())
                        skip()
                        if at < letters.count, letters[at] == "," { at += 1 } else if at >= letters.count || letters[at] != "]" { throw Trouble(words: "A comma is missing") }
                    }
                case "{":
                    at += 1
                    var pairs: [Pair] = []
                    while true {
                        skip()
                        guard at < letters.count else { throw Trouble(words: "A “}” is missing") }
                        if letters[at] == "}" { at += 1; return .map(pairs) }
                        let key = try word(isKey: true)
                        skip()
                        if at < letters.count, letters[at] == ":" { at += 1; skip(); pairs.append(Pair(key.plain, at < letters.count && ",}".contains(letters[at]) ? .nothing : try value())) } else { pairs.append(Pair(key.plain, .nothing)) }
                        skip()
                        if at < letters.count, letters[at] == "," { at += 1 } else if at >= letters.count || letters[at] != "}" { throw Trouble(words: "A comma is missing") }
                    }
                default: return try word(isKey: false)
                }
            }

            mutating func word(isKey: Bool) throws -> Tree {
                let start = at
                if letters[at] == "\"" || letters[at] == "'" {
                    let rest = String(letters[at...])
                    guard let end = YAMLReader.endOfQuote(rest) else { throw Trouble(words: "A quote is missing") }
                    at += rest.distance(from: rest.startIndex, to: end) + 1
                    return .text(YAMLReader.unquoted(rest))
                }
                while at < letters.count, !",]}[{".contains(letters[at]), !(letters[at] == ":" && (at + 1 >= letters.count || " ,]}\"'".contains(letters[at + 1]))) { at += 1 }
                let raw = String(letters[start..<at]).yamlTrimmed
                if raw.hasPrefix("*"), let value = names[String(raw.dropFirst())] { return value }
                if at == start { throw Trouble(words: "A value is missing") }
                return isKey ? .text(raw) : YAMLReader.scalar(raw)
            }
        }
    }

    /// How many values it holds, all levels together.
    var count: Int {
        switch self {
        case .list(let all): return all.reduce(1) { $0 + $1.count }
        case .map(let pairs): return pairs.reduce(1) { $0 + $1.value.count }
        default: return 1
        }
    }

    /// \n, \t, \u00e9 and their like in text from between double quotes.
    static func unescaped(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = "", rest = Substring(s)
        while let c = rest.popFirst() {
            guard c == "\\", let code = rest.popFirst() else { out.append(c); continue }
            switch code {
            case "n": out += "\n"
            case "t": out += "\t"
            case "r": out += "\r"
            case "0": out += "\0"
            case "b": out += "\u{8}"
            case "f": out += "\u{C}"
            case "e": out += "\u{1B}"
            case "a": out += "\u{7}"
            case "v": out += "\u{B}"
            case "_": out += "\u{A0}"
            case "N": out += "\u{85}"
            case "L": out += "\u{2028}"
            case "P": out += "\u{2029}"
            case "x", "u", "U":
                let size = code == "x" ? 2 : code == "u" ? 4 : 8
                var value = UInt32(rest.prefix(size), radix: 16) ?? 0xFFFD
                rest = rest.dropFirst(size)
                if (0xD800..<0xDC00).contains(value), rest.hasPrefix("\\u"), let low = UInt32(rest.dropFirst(2).prefix(4), radix: 16), (0xDC00..<0xE000).contains(low) {
                    value = 0x10000 + (value - 0xD800) << 10 + (low - 0xDC00)
                    rest = rest.dropFirst(6)
                }
                out.unicodeScalars.append(UnicodeScalar(value) ?? "\u{FFFD}")
            default: out.append(code)
            }
        }
        return out
    }
}

private extension String {
    /// Without spaces and tabs around it. (Special spaces are part of the text.)
    var yamlTrimmed: String { trimmingCharacters(in: CharacterSet(charactersIn: " \t")) }
}
private extension Substring {
    var yamlTrimmed: String { String(self).yamlTrimmed }
}
