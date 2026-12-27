import Foundation

extension Tree {
    // MARK: Reading TOML

    init(toml text: String) throws {
        var reader = TOMLReader(letters: Array(text.replacingOccurrences(of: "\r\n", with: "\n")))
        self = try reader.document()
    }

    private struct TOMLReader {
        /// Tables are filled in from several places in the file, so they're objects until the end.
        final class Table {
            var keys: [String] = [], values: [String: Any] = [:]
            func set(_ key: String, _ value: Any) { if values[key] == nil { keys.append(key) }; values[key] = value }
            var tree: Tree { .map(keys.map { Pair($0, Self.tree(values[$0]!)) }) }
            static func tree(_ value: Any) -> Tree {
                switch value {
                case let table as Table: return table.tree
                case let all as [Table]: return .list(all.map(\.tree))
                default: return value as? Tree ?? .nothing
                }
            }
        }

        let letters: [Character]
        var at = 0

        init(letters: [Character]) { self.letters = letters }

        func fail(_ words: String) -> Trouble { Trouble(words: "\(words) on line \(letters[..<min(at, letters.count)].reduce(1) { $0 + ($1 == "\n" ? 1 : 0) })") }
        var now: Character? { at < letters.count ? letters[at] : nil }
        func isNext(_ s: String) -> Bool { let s = Array(s); return at + s.count <= letters.count && Array(letters[at..<(at + s.count)]) == s }
        mutating func spaces() { while let c = now, c == " " || c == "\t" { at += 1 } }
        /// Spaces, line breaks and comments.
        mutating func gap() { while let c = now { if c == "#" { while let d = now, d != "\n" { _ = d; at += 1 } } else if c.isWhitespace { at += 1 } else { return } } }

        mutating func document() throws -> Tree {
            let root = Table()
            var here = root
            while true {
                gap()
                guard let c = now else { return root.tree }
                if c == "[" {
                    let isMany = isNext("[[")
                    at += isMany ? 2 : 1
                    let path = try keys()
                    guard isNext(isMany ? "]]" : "]") else { throw fail("A “]” is missing") }
                    at += isMany ? 2 : 1
                    var table = root
                    for key in path.dropLast() { table = try inner(table, key) }
                    let last = path[path.count - 1]
                    if isMany {
                        let made = Table()
                        guard table.values[last] == nil || table.values[last] is [Table] else { throw fail("“\(last)” is there already") }
                        table.set(last, (table.values[last] as? [Table] ?? []) + [made])
                        here = made
                    } else { here = try inner(table, last) }
                } else {
                    try pair(into: here)
                }
                spaces()
                if now == "#" { gap() } else if let c = now, c != "\n" { throw fail("There's something behind the value") }
            }
        }

        /// The table with that name, made when it isn't there; of several, the last one.
        func inner(_ table: Table, _ key: String) throws -> Table {
            switch table.values[key] {
            case nil:
                let made = Table()
                table.set(key, made)
                return made
            case let found as Table: return found
            case let all as [Table]: return all[all.count - 1]
            default: throw fail("“\(key)” is a value already")
            }
        }

        mutating func pair(into table: Table) throws {
            let path = try keys()
            spaces()
            guard now == "=" else { throw fail("An “=” is missing") }
            at += 1
            spaces()
            var here = table
            for key in path.dropLast() { here = try inner(here, key) }
            here.set(path[path.count - 1], try value(0))
        }

        mutating func keys() throws -> [String] {
            var path: [String] = []
            while true {
                spaces()
                if now == "\"" || now == "'" { path.append(try string()) } else {
                    let start = at
                    while let c = now, c.isLetter || c.isNumber || c == "_" || c == "-" { at += 1 }
                    guard at > start else { throw fail("A name is missing") }
                    path.append(String(letters[start..<at]))
                }
                spaces()
                guard now == "." else { return path }
                at += 1
            }
        }

        mutating func value(_ depth: Int) throws -> Tree {
            guard depth < 200 else { throw fail("Too many levels") }
            guard let c = now else { throw fail("A value is missing") }
            switch c {
            case "\"", "'": return .text(try string())
            case "[":
                at += 1
                var all: [Tree] = []
                while true {
                    gap()
                    if now == "]" { at += 1; return .list(all) }
                    all.append(try value(depth + 1))
                    gap()
                    if now == "," { at += 1 } else if now != "]" { throw fail("A comma or “]” is missing") }
                }
            case "{":
                at += 1
                let table = Table()
                while true {
                    gap()
                    if now == "}" { at += 1; return table.tree }
                    try pair(into: table)
                    gap()
                    if now == "," { at += 1 } else if now != "}" { throw fail("A comma or “}” is missing") }
                }
            default:
                let start = at
                while let c = now, !",]}#\n".contains(c) { at += 1 }
                let raw = String(letters[start..<at]).trimmingCharacters(in: .whitespaces), word = raw.replacingOccurrences(of: "_", with: "")
                guard !raw.isEmpty else { throw fail("A value is missing") }
                if raw == "true" || raw == "false" { return .truth(raw == "true") }
                if Tree.isNumber(word) { return .number(word) }
                if word.hasPrefix("+"), Tree.isNumber(String(word.dropFirst())) { return .number(String(word.dropFirst())) }
                for (mark, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where word.hasPrefix(mark) { if let n = UInt64(word.dropFirst(2), radix: radix) { return .number("\(n)") } }
                // Dates and times, inf and nan: as they're written.
                guard raw.first!.isNumber || ["inf", "nan", "+inf", "-inf", "+nan", "-nan"].contains(raw) else { throw fail("“\(raw.prefix(20))” isn't a value") }
                return .text(raw)
            }
        }

        mutating func string() throws -> String {
            let quote = now!, triple = String(repeating: quote, count: 3)
            if isNext(triple) {
                at += 3
                if now == "\n" { at += 1 }
                var out = ""
                while !isNext(triple) {
                    guard let c = now else { throw fail("Three quotes are missing") }
                    if c == "\\", quote == "\"", at + 1 < letters.count {
                        // A backslash at the end of a line joins it with the next.
                        var next = at + 1
                        while next < letters.count, letters[next] == " " || letters[next] == "\t" { next += 1 }
                        if next < letters.count, letters[next] == "\n" { at = next; while let d = now, d.isWhitespace { _ = d; at += 1 }; continue }
                        out.append(c); at += 1
                        out.append(letters[at]); at += 1
                    } else { out.append(c); at += 1 }
                }
                at += 3
                // (Up to two quotes may stand right before the closing three.)
                while now == quote { out.append(quote); at += 1 }
                return quote == "\"" ? Tree.unescaped(out) : out
            }
            at += 1
            var out = ""
            while let c = now, c != "\n" {
                at += 1
                if c == quote { return quote == "\"" ? Tree.unescaped(out) : out }
                out.append(c)
                if c == "\\", quote == "\"", let d = now { out.append(d); at += 1 }
            }
            throw fail("A quote is missing")
        }
    }

    // MARK: Writing TOML

    /// TOML has no "nothing": such values are left out. A list at the top gets a name, as TOML needs one.
    func toml(listName: String = "items") -> String {
        func key(_ s: String) -> String { !s.isEmpty && s.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_" } ? s : Self.quoted(s) }
        func inline(_ value: Tree) -> String {
            switch value {
            case .text(let s): return Self.quoted(s)
            case .list(let all): return "[" + all.filter { $0 != .nothing }.map(inline).joined(separator: ", ") + "]"
            case .map(let pairs): return pairs.isEmpty ? "{}" : "{ " + pairs.filter { $0.value != .nothing }.map { "\(key($0.key)) = \(inline($0.value))" }.joined(separator: ", ") + " }"
            default: return value.plain
            }
        }
        func isTables(_ value: Tree) -> Bool {
            guard case .list(let all) = value, !all.isEmpty else { return false }
            return all.allSatisfy { if case .map = $0 { return true } else { return false } }
        }
        var out = ""
        func put(_ pairs: [Pair], _ path: String) {
            // Plain values first: behind a [table] line they'd belong to that table.
            for pair in pairs where pair.value != .nothing {
                if case .map = pair.value { continue }
                if !isTables(pair.value) { out += "\(key(pair.key)) = \(inline(pair.value))\n" }
            }
            for pair in pairs {
                let name = path.isEmpty ? key(pair.key) : path + "." + key(pair.key)
                if case .map(let inner) = pair.value { out += (out.isEmpty ? "" : "\n") + "[\(name)]\n"; put(inner, name) } else if isTables(pair.value), case .list(let all) = pair.value {
                    for case .map(let inner) in all { out += (out.isEmpty ? "" : "\n") + "[[\(name)]]\n"; put(inner, name) }
                }
            }
        }
        if case .map(let pairs) = self { put(pairs, "") } else { put([Pair(listName, self)], "") }
        return out
    }
}
