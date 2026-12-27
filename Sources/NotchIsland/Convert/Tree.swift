import Foundation

/// What JSON, YAML, TOML and XML files hold: values, lists, and names with values, in the order the file has them.
indirect enum Tree: Equatable {
    case nothing
    case truth(Bool)
    /// As it was written: 1.10 stays 1.10, and a long number keeps every digit.
    case number(String)
    case text(String)
    case list([Tree])
    case map([Pair])

    struct Pair: Equatable {
        var key: String
        var value: Tree
        init(_ key: String, _ value: Tree) { (self.key, self.value) = (key, value) }
    }

    struct Trouble: LocalizedError {
        var words: String
        var errorDescription: String? { words }
    }

    subscript(_ key: String) -> Tree? {
        guard case .map(let pairs) = self else { return nil }
        return pairs.first { $0.key == key }?.value
    }

    var isSimple: Bool {
        switch self {
        case .list, .map: return false
        default: return true
        }
    }

    /// The words of a simple value; lists and maps as one line of JSON.
    var plain: String {
        switch self {
        case .nothing: return ""
        case .truth(let yes): return yes ? "true" : "false"
        case .number(let s), .text(let s): return s
        case .list, .map: return json(indent: nil)
        }
    }

    /// Whether the letters are a number as JSON writes them (so 007 and +1 stay text).
    static func isNumber(_ s: String) -> Bool {
        var rest = Substring(s)
        func digits() -> Int { let n = rest.prefix { $0.isASCII && $0.isNumber }.count; rest = rest.dropFirst(n); return n }
        if rest.hasPrefix("-") { rest = rest.dropFirst() }
        let leadsWithZero = rest.hasPrefix("0"), whole = digits()
        guard whole > 0, !(leadsWithZero && whole > 1) else { return false }
        if rest.hasPrefix(".") { rest = rest.dropFirst(); guard digits() > 0 else { return false } }
        if let e = rest.first, e == "e" || e == "E" {
            rest = rest.dropFirst()
            if let sign = rest.first, sign == "+" || sign == "-" { rest = rest.dropFirst() }
            guard digits() > 0 else { return false }
        }
        return rest.isEmpty
    }

    // MARK: JSON

    init(json text: String) throws {
        var reader = JSONReader(bytes: Array(text.utf8))
        self = try reader.document()
    }

    /// `indent` nil: all on one line.
    func json(indent: Int? = 2, level: Int = 0) -> String {
        let space = indent.map { "\n" + String(repeating: " ", count: $0 * (level + 1)) } ?? "", end = indent.map { "\n" + String(repeating: " ", count: $0 * level) } ?? ""
        switch self {
        case .nothing: return "null"
        case .truth(let yes): return yes ? "true" : "false"
        case .number(let s): return s
        case .text(let s): return Self.quoted(s)
        case .list(let all): return all.isEmpty ? "[]" : "[" + all.map { space + $0.json(indent: indent, level: level + 1) }.joined(separator: indent == nil ? ", " : ",") + end + "]"
        case .map(let all): return all.isEmpty ? "{}" : "{" + all.map { space + Self.quoted($0.key) + ": " + $0.value.json(indent: indent, level: level + 1) }.joined(separator: indent == nil ? ", " : ",") + end + "}"
        }
    }

    static func quoted(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where u.value < 0x20: out += String(format: "\\u%04x", u.value)
            default: out.unicodeScalars.append(u)
            }
        }
        return out + "\""
    }

    private struct JSONReader {
        let bytes: [UInt8]
        var at = 0
        var depth = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { at = 3 }
        }

        func fail(_ words: String) -> Trouble { Trouble(words: "\(words) on line \(bytes[..<min(at, bytes.count)].reduce(1) { $0 + ($1 == 10 ? 1 : 0) })") }

        mutating func skip() {
            while at < bytes.count {
                switch bytes[at] {
                case 9, 10, 13, 32: at += 1
                // (Settings files often have comments.)
                case UInt8(ascii: "/") where at + 1 < bytes.count && bytes[at + 1] == UInt8(ascii: "/"): while at < bytes.count, bytes[at] != 10 { at += 1 }
                case UInt8(ascii: "/") where at + 1 < bytes.count && bytes[at + 1] == UInt8(ascii: "*"):
                    at += 2
                    while at + 1 < bytes.count, !(bytes[at] == UInt8(ascii: "*") && bytes[at + 1] == UInt8(ascii: "/")) { at += 1 }
                    at = min(at + 2, bytes.count)
                default: return
                }
            }
        }

        mutating func document() throws -> Tree {
            let value = try self.value()
            skip()
            guard at == bytes.count else { throw fail("There's something after the end") }
            return value
        }

        mutating func value() throws -> Tree {
            skip()
            guard at < bytes.count else { throw fail("The file ends too early") }
            depth += 1
            defer { depth -= 1 }
            guard depth < 400 else { throw fail("Too many levels") }
            switch bytes[at] {
            case UInt8(ascii: "{"):
                at += 1
                var pairs: [Pair] = []
                while true {
                    skip()
                    guard at < bytes.count else { throw fail("A “}” is missing") }
                    if bytes[at] == UInt8(ascii: "}") { at += 1; return .map(pairs) }
                    guard bytes[at] == UInt8(ascii: "\"") else { throw fail("A name in quotes was expected") }
                    let key = try string()
                    skip()
                    guard at < bytes.count, bytes[at] == UInt8(ascii: ":") else { throw fail("A “:” is missing") }
                    at += 1
                    pairs.append(Pair(key, try value()))
                    skip()
                    if at < bytes.count, bytes[at] == UInt8(ascii: ",") { at += 1 } else if at >= bytes.count || bytes[at] != UInt8(ascii: "}") { throw fail("A comma is missing") }
                }
            case UInt8(ascii: "["):
                at += 1
                var all: [Tree] = []
                while true {
                    skip()
                    guard at < bytes.count else { throw fail("A “]” is missing") }
                    if bytes[at] == UInt8(ascii: "]") { at += 1; return .list(all) }
                    all.append(try value())
                    skip()
                    if at < bytes.count, bytes[at] == UInt8(ascii: ",") { at += 1 } else if at >= bytes.count || bytes[at] != UInt8(ascii: "]") { throw fail("A comma is missing") }
                }
            case UInt8(ascii: "\""): return .text(try string())
            default:
                let start = at
                while at < bytes.count, ![9, 10, 13, 32, UInt8(ascii: ","), UInt8(ascii: "]"), UInt8(ascii: "}"), UInt8(ascii: "/")].contains(bytes[at]) { at += 1 }
                let word = String(decoding: bytes[start..<at], as: UTF8.self)
                switch word {
                case "null": return .nothing
                case "true": return .truth(true)
                case "false": return .truth(false)
                default:
                    guard Tree.isNumber(word) else { at = start; throw fail("“\(word.prefix(20))” isn't a value") }
                    return .number(word)
                }
            }
        }

        mutating func string() throws -> String {
            at += 1
            var out: [UInt8] = []
            while at < bytes.count {
                let byte = bytes[at]
                at += 1
                if byte == UInt8(ascii: "\"") { return String(decoding: out, as: UTF8.self) }
                guard byte == UInt8(ascii: "\\") else { out.append(byte); continue }
                guard at < bytes.count else { break }
                let code = bytes[at]
                at += 1
                switch code {
                case UInt8(ascii: "n"): out.append(10)
                case UInt8(ascii: "t"): out.append(9)
                case UInt8(ascii: "r"): out.append(13)
                case UInt8(ascii: "b"): out.append(8)
                case UInt8(ascii: "f"): out.append(12)
                case UInt8(ascii: "u"):
                    var unit = try hex()
                    // Two halves make one sign (most emoji).
                    if (0xD800..<0xDC00).contains(unit), at + 1 < bytes.count, bytes[at] == UInt8(ascii: "\\"), bytes[at + 1] == UInt8(ascii: "u") {
                        at += 2
                        let low = try hex()
                        if (0xDC00..<0xE000).contains(low) { unit = 0x10000 + (unit - 0xD800) << 10 + (low - 0xDC00) } else { out += Array("\u{FFFD}".utf8); unit = low }
                    }
                    out += Array(String(UnicodeScalar(unit).map(Character.init) ?? "\u{FFFD}").utf8)
                default: out.append(code)
                }
            }
            throw fail("A quote is missing")
        }

        mutating func hex() throws -> UInt32 {
            guard at + 4 <= bytes.count, let value = UInt32(String(decoding: bytes[at..<(at + 4)], as: UTF8.self), radix: 16) else { throw fail("A letter's code is wrong") }
            at += 4
            return value
        }
    }

    // MARK: XML

    init(xml data: Data) throws {
        let reader = XMLReader(), parser = XMLParser(data: data)
        parser.delegate = reader
        // (Never fetches anything the file points at.)
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), let root = reader.root else { throw Trouble(words: "The XML is broken on line \(parser.lineNumber)") }
        self = .map([Pair(root.name, root.tree)])
    }

    /// Names with attributes as "@name", repeated names as lists.
    private final class XMLReader: NSObject, XMLParserDelegate {
        final class Node {
            let name: String
            var attributes: [Pair] = [], children: [Node] = [], text = ""
            init(_ name: String) { self.name = name }

            var tree: Tree {
                let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if children.isEmpty, attributes.isEmpty { return words.isEmpty ? .nothing : Tree.guess(words) }
                var pairs = attributes, places: [String: Int] = [:], counts: [String: Int] = [:]
                for child in children { counts[child.name, default: 0] += 1 }
                for child in children {
                    if let place = places[child.name], case .list(let all) = pairs[place].value { pairs[place].value = .list(all + [child.tree]); continue }
                    places[child.name] = pairs.count
                    pairs.append(Pair(child.name, counts[child.name]! > 1 ? .list([child.tree]) : child.tree))
                }
                if !words.isEmpty { pairs.append(Pair("#text", .text(words))) }
                return .map(pairs)
            }
        }

        var root: Node?
        private var open: [Node] = []

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            let node = Node(name)
            node.attributes = attributes.sorted { $0.key < $1.key }.map { Pair("@" + $0.key, Tree.guess($0.value)) }
            if let last = open.last { last.children.append(node) } else { root = node }
            open.append(node)
            if open.count > 400 { parser.abortParsing() }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { open.removeLast() }
        func parser(_ parser: XMLParser, foundCharacters string: String) { open.last?.text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { open.last?.text += String(decoding: block, as: UTF8.self) }
    }

    /// What someone meant by bare letters: a number, yes or no, or just words.
    static func guess(_ s: String) -> Tree {
        switch s {
        case "true", "false": return .truth(s == "true")
        case _ where isNumber(s): return .number(s)
        default: return .text(s)
        }
    }

    static func escaped(_ s: String) -> String {
        var out = ""
        for u in s.unicodeScalars {
            switch u {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            // (XML can't hold these at all.)
            case _ where u.value < 0x20 && u != "\n" && u != "\t" && u != "\r": break
            default: out.unicodeScalars.append(u)
            }
        }
        return out
    }

    /// A name XML allows: letters, digits, "-", "_" and ".", not starting with a digit.
    static func tag(_ raw: String) -> String {
        var name = String(raw.map { $0.isLetter || $0.isNumber || "-_.".contains($0) ? $0 : "_" })
        if name.isEmpty { name = "item" }
        if let first = name.first, !first.isLetter, first != "_" { name = "_" + name }
        return name
    }

    func xml(root: String = "data", item: String = "item") -> String {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        func put(_ name: String, _ value: Tree, _ level: Int) {
            let space = String(repeating: "  ", count: level), name = Self.tag(name)
            switch value {
            case .nothing: out += "\(space)<\(name)/>\n"
            case .list(let all):
                // Repeated names, as XML itself does lists.
                all.forEach { put(name, $0, level) }
            case .map(let pairs):
                let attributes = pairs.filter { $0.key.hasPrefix("@") && $0.value.isSimple }, rest = pairs.filter { !($0.key.hasPrefix("@") && $0.value.isSimple) }
                out += "\(space)<\(name)" + attributes.map { " \(Self.tag(String($0.key.dropFirst())))=\"\(Self.escaped($0.value.plain))\"" }.joined()
                if rest.isEmpty { out += "/>\n"; return }
                if rest.count == 1, rest[0].key == "#text" { out += ">\(Self.escaped(rest[0].value.plain))</\(name)>\n"; return }
                out += ">\n"
                for pair in rest { if pair.key == "#text" { out += "\(space)  \(Self.escaped(pair.value.plain))\n" } else { put(pair.key, pair.value, level + 1) } }
                out += "\(space)</\(name)>\n"
            default: out += "\(space)<\(name)>\(Self.escaped(value.plain))</\(name)>\n"
            }
        }
        switch self {
        // One name at the top is already what XML wants.
        case .map(let pairs) where pairs.count == 1 && { if case .list = pairs[0].value { return false } else { return !pairs[0].key.hasPrefix("@") } }(): put(pairs[0].key, pairs[0].value, 0)
        case .list(let all):
            out += "<\(Self.tag(root))>\n"
            all.forEach { put(item, $0, 1) }
            out += "</\(Self.tag(root))>\n"
        default: put(root, self, 0)
        }
        return out
    }
}
