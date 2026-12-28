import Foundation

/// Rows and columns: what a spreadsheet, a CSV file, a list of records and a table in a note have in common.
struct DataTable: Equatable {
    var name: String
    var columns: [String]
    var rows: [[Tree]]

    /// The files it reads and writes. (Spreadsheets are in `Spreadsheet`.)
    enum Format: String, CaseIterable, Identifiable {
        case csv, tsv, json, jsonl, yaml, toml, xml, sql, markdown, html
        var id: Self { self }
        var fileExtension: String { self == .markdown ? "md" : rawValue }
    }

    static let extensions: Set<String> = ["csv", "tsv", "tab", "json", "jsonl", "ndjson", "yaml", "yml", "toml", "xml", "ini", "properties", "xlsx", "xlsm"]

    // MARK: Values

    /// What the letters in a cell are. Codes that start with a zero, and long card or order numbers, stay text.
    static func cell(_ s: String) -> Tree {
        if s.isEmpty { return .nothing }
        if Tree.isNumber(s), s.filter(\.isNumber).count <= 15 { return .number(s) }
        if s == "true" || s == "TRUE" { return .truth(true) }
        if s == "false" || s == "FALSE" { return .truth(false) }
        return .text(s)
    }

    // MARK: CSV

    /// Text in whatever encoding it was saved.
    static func text(_ data: Data) -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) ?? "" }
        let body = data.starts(with: [0xEF, 0xBB, 0xBF]) ? data.dropFirst(3) : data
        return String(data: body, encoding: .utf8) ?? String(data: body, encoding: .windowsCP1252) ?? String(decoding: body, as: UTF8.self)
    }

    /// `separator` nil: whichever of , ; tab and | the file uses.
    init(csv text: String, separator: Character? = nil, name: String = "data") {
        let bytes = Array(text.utf8), mark = (separator ?? Self.separator(in: text)).asciiValue ?? 44, quote = UInt8(ascii: "\"")
        var rows: [[String]] = [], row: [String] = [], field: [UInt8] = [], at = 0, inQuotes = false, wasQuoted = false
        func endField() {
            let words = String(decoding: field, as: UTF8.self)
            row.append(wasQuoted ? words : words.trimmingCharacters(in: .whitespaces))
            field.removeAll(keepingCapacity: true)
            wasQuoted = false
        }
        func endRow() {
            endField()
            if row.count > 1 || !(row.first ?? "").isEmpty { rows.append(row) }
            row = []
        }
        while at < bytes.count {
            let byte = bytes[at]
            at += 1
            if inQuotes {
                if byte != quote { field.append(byte) } else if at < bytes.count, bytes[at] == quote { field.append(quote); at += 1 } else { inQuotes = false }
            } else if byte == quote, field.allSatisfy({ $0 == 32 }) {
                field.removeAll(keepingCapacity: true)
                (inQuotes, wasQuoted) = (true, true)
            } else if byte == mark { endField() } else if byte == 10 { endRow() } else if byte == 13 {
                if at < bytes.count, bytes[at] == 10 { at += 1 }
                endRow()
            } else if !(wasQuoted && byte == 32) { field.append(byte) }
        }
        if !field.isEmpty || !row.isEmpty || wasQuoted { endRow() }
        self.init(name: name, cells: rows.map { $0.map(Self.cell) })
    }

    init(name: String, columns: [String], rows: [[Tree]]) { (self.name, self.columns, self.rows) = (name, columns, rows) }

    /// The first row has the names, when it looks like it does.
    init(name: String, cells: [[Tree]]) {
        let width = cells.map(\.count).max() ?? 0, even = cells.map { $0 + Array(repeating: .nothing, count: width - $0.count) }
        let head = even.first ?? [], hasNames = !head.isEmpty && head.allSatisfy { if case .text = $0 { return true } else { return $0 == .nothing } } && head.contains { $0 != .nothing }
        self.name = name
        columns = Self.distinct(hasNames ? head.map(\.plain) : head.indices.map { "Column \($0 + 1)" })
        rows = hasNames ? Array(even.dropFirst()) : even
    }

    /// Every column has a name of its own.
    static func distinct(_ raw: [String]) -> [String] {
        var used: Set<String> = []
        return raw.enumerated().map { i, raw in
            let base = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Column \(i + 1)" : raw.trimmingCharacters(in: .whitespacesAndNewlines)
            var name = base, n = 2
            while !used.insert(name).inserted { name = "\(base) \(n)"; n += 1 }
            return name
        }
    }

    /// The sign that splits the first lines into the same number of parts.
    static func separator(in text: String) -> Character {
        let lines = text.prefix(20_000).split(whereSeparator: \.isNewline).prefix(12).map(String.init)
        func parts(_ line: String, _ mark: Character) -> Int {
            var inQuotes = false, n = 0
            for c in line { if c == "\"" { inQuotes.toggle() } else if c == mark, !inQuotes { n += 1 } }
            return n
        }
        var best: Character = ",", most = 0.0
        for mark: Character in [",", ";", "\t", "|"] {
            let counts = lines.map { parts($0, mark) }
            guard let first = counts.first, first > 0 else { continue }
            let same = Double(counts.filter { $0 == first }.count) / Double(counts.count), many = min(Double(first), 9)
            let score: Double = same * 10 + many / 10
            if score > most { (best, most) = (mark, score) }
        }
        return best
    }

    func csv(separator: String = ",") -> String {
        func field(_ s: String) -> String {
            s.contains(separator) || s.contains("\"") || s.contains("\n") || s.contains("\r") || s.first == " " || s.last == " " ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
        }
        return ([columns.map(field)] + rows.map { $0.map { field($0.plain) } }).map { $0.joined(separator: separator) }.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: From and to records

    /// A list of records becomes rows; a file of settings becomes a row for each, named like "server.port".
    init(_ tree: Tree, name: String = "data") {
        var name = name, tree = tree
        // Around the list there are often a few names: {"data": {"items": […]}}.
        var depth = 0
        while case .map(let pairs) = tree, depth < 6 {
            let lists = pairs.filter { if case .list(let all) = $0.value { return all.contains { !$0.isSimple } } else { return false } }
            if lists.count == 1, pairs.filter({ !$0.value.isSimple }).count == 1, pairs.count <= 4 { (name, tree) = (lists[0].key, lists[0].value) } else if pairs.count == 1, case .map = pairs[0].value { (name, tree) = (pairs[0].key, pairs[0].value) } else { break }
            depth += 1
        }
        switch tree {
        case .list(let all):
            guard all.contains(where: { if case .map = $0 { return true } else { return false } }) else {
                if all.allSatisfy({ if case .list = $0 { return true } else { return false } }), !all.isEmpty {
                    // Lists in a list: rows without names.
                    self.init(name: name, cells: all.map { if case .list(let cells) = $0 { return cells } else { return [] } })
                } else { self.init(name: name, columns: ["value"], rows: all.map { [$0] }) }
                return
            }
            var columns: [String] = [], places: [String: Int] = [:], rows: [[Tree]] = []
            for item in all {
                var row = Array(repeating: Tree.nothing, count: columns.count)
                for pair in Self.flat(item, "value") {
                    if places[pair.key] == nil { places[pair.key] = columns.count; columns.append(pair.key) }
                    let place = places[pair.key]!
                    while row.count <= place { row.append(.nothing) }
                    row[place] = pair.value
                }
                rows.append(row)
            }
            self.init(name: name, columns: columns, rows: rows.map { $0 + Array(repeating: .nothing, count: columns.count - $0.count) })
        case .map: self.init(name: name, columns: ["name", "value"], rows: Self.flat(tree, "value").map { [.text($0.key), $0.value] })
        default: self.init(name: name, columns: ["value"], rows: tree == .nothing ? [] : [[tree]])
        }
    }

    /// Names inside names in one line, "address.city"; lists stay as they are.
    private static func flat(_ tree: Tree, _ name: String, _ depth: Int = 0) -> [Tree.Pair] {
        guard case .map(let pairs) = tree, !pairs.isEmpty, depth < 20 else { return [Tree.Pair(name, tree)] }
        return pairs.flatMap { pair -> [Tree.Pair] in
            if case .map(let inner) = pair.value, !inner.isEmpty { return flat(pair.value, "", depth + 1).map { Tree.Pair(pair.key + "." + $0.key, $0.value) } }
            return [pair]
        }
    }

    /// The rows as records, "address.city" as a name inside a name again.
    var tree: Tree {
        .list(rows.map { row in
            var pairs: [Tree.Pair] = []
            for (column, value) in zip(columns, row) { Self.put(value, at: column.split(separator: ".", omittingEmptySubsequences: false).map(String.init), into: &pairs) }
            return .map(pairs)
        })
    }

    private static func put(_ value: Tree, at path: [String], into pairs: inout [Tree.Pair]) {
        let isPath = path.count > 1 && path.allSatisfy { !$0.isEmpty && !$0.hasPrefix(" ") }
        guard isPath else { pairs.append(Tree.Pair(path.joined(separator: "."), value)); return }
        if let place = pairs.firstIndex(where: { $0.key == path[0] }) {
            guard case .map(var inner) = pairs[place].value else { pairs.append(Tree.Pair(path.joined(separator: "."), value)); return }
            put(value, at: Array(path.dropFirst()), into: &inner)
            pairs[place].value = .map(inner)
        } else {
            var inner: [Tree.Pair] = []
            put(value, at: Array(path.dropFirst()), into: &inner)
            pairs.append(Tree.Pair(path[0], .map(inner)))
        }
    }

    // MARK: Lines of settings

    /// INI and .properties: a row for each, with its section.
    init(ini text: String, name: String = "settings") {
        var section = "", rows: [[Tree]] = [], joined = ""
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n") {
            let line = joined + raw.trimmingCharacters(in: .whitespaces)
            joined = ""
            if line.hasSuffix("\\") { joined = String(line.dropLast()); continue }
            guard let first = line.first, first != "#", first != ";", first != "!" else { continue }
            if first == "[", let end = line.lastIndex(of: "]") { section = String(line[line.index(after: line.startIndex)..<end]); continue }
            guard let mark = line.firstIndex(where: { $0 == "=" || $0 == ":" }) else { rows.append([.text(section), .text(line), .nothing]); continue }
            var value = line[line.index(after: mark)...].trimmingCharacters(in: .whitespaces)
            if value.count > 1, let q = value.first, q == "\"" || q == "'", value.last == q { value = String(value.dropFirst().dropLast()) }
            rows.append([.text(section), .text(line[..<mark].trimmingCharacters(in: .whitespaces)), Self.cell(value)])
        }
        let hasSections = rows.contains { $0[0] != .text("") }
        self.init(name: name, columns: hasSections ? ["section", "name", "value"] : ["name", "value"], rows: hasSections ? rows : rows.map { Array($0.dropFirst()) })
    }

    // MARK: Tables in notes

    /// The first table in a Markdown note.
    init?(markdown text: String, name: String = "data") {
        func cells(_ line: String) -> [String]? {
            var line = line.trimmingCharacters(in: .whitespaces)
            guard line.contains("|") else { return nil }
            if line.hasPrefix("|") { line.removeFirst() }
            if line.hasSuffix("|"), !line.hasSuffix("\\|") { line.removeLast() }
            return line.replacingOccurrences(of: "\\|", with: "\u{1}").split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{1}", with: "|").replacingOccurrences(of: "<br>", with: "\n") }
        }
        let lines = text.components(separatedBy: .newlines)
        for i in lines.indices.dropLast() {
            guard let head = cells(lines[i]), let rule = cells(lines[i + 1]), rule.count == head.count, rule.allSatisfy({ $0.contains("-") && $0.allSatisfy { "-: ".contains($0) } }) else { continue }
            let later: [[String]] = lines[(i + 2)...].map(cells).prefix { $0 != nil }.compactMap { $0 }
            let body: [[Tree]] = later.map { (row: [String]) -> [Tree] in (0..<head.count).map { (k: Int) -> Tree in k < row.count ? Self.cell(row[k]) : .nothing } }
            self.init(name: name, columns: Self.distinct(head), rows: body)
            return
        }
        return nil
    }

    func markdown() -> String {
        func field(_ s: String) -> String { s.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\r\n", with: "<br>").replacingOccurrences(of: "\n", with: "<br>") }
        let numbers = columns.indices.map { c in !rows.isEmpty && rows.allSatisfy { if case .number = $0[c] { return true } else { return $0[c] == .nothing } } && rows.contains { $0[c] != .nothing } }
        let cells = [columns.map(field)] + rows.map { $0.map { field($0.plain) } }, widths = columns.indices.map { c in min(max(cells.map { $0[c].count }.max() ?? 3, 3), 40) }
        func line(_ row: [String]) -> String {
            "| " + row.enumerated().map { c, s in let gap = String(repeating: " ", count: max(widths[c] - s.count, 0)); return numbers[c] ? gap + s : s + gap }.joined(separator: " | ") + " |\n"
        }
        let rule = "| " + widths.enumerated().map { c, w in numbers[c] ? String(repeating: "-", count: w - 1) + ":" : String(repeating: "-", count: w) }.joined(separator: " | ") + " |\n"
        return line(cells[0]) + rule + cells.dropFirst().map(line).joined()
    }

    func html() -> String {
        let head = columns.map { "<th>\(Tree.escaped($0))</th>" }.joined()
        let body = rows.map { "<tr>" + $0.map { cell in if case .number(let n) = cell { return "<td class=\"n\">\(n)</td>" } else { return "<td>\(Tree.escaped(cell.plain))</td>" } }.joined() + "</tr>" }.joined(separator: "\n")
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><title>\(Tree.escaped(name))</title>
        <style>body{font:14px -apple-system,"Helvetica Neue",Arial,sans-serif;margin:32px}table{border-collapse:collapse}th,td{border-bottom:1px solid #ddd;padding:6px 12px;text-align:left;vertical-align:top}th{border-bottom:2px solid #999}td.n{text-align:right;font-variant-numeric:tabular-nums}</style>
        </head><body><table><thead><tr>\(head)</tr></thead><tbody>
        \(body)
        </tbody></table></body></html>

        """
    }

    // MARK: SQL

    func sql() -> String {
        func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        func value(_ cell: Tree) -> String {
            switch cell {
            case .nothing: return "NULL"
            case .truth(let yes): return yes ? "TRUE" : "FALSE"
            case .number(let n): return n
            default: return "'" + cell.plain.replacingOccurrences(of: "'", with: "''") + "'"
            }
        }
        let table = quoted(name.isEmpty ? "data" : name)
        let types = columns.indices.map { c -> String in
            let cells = rows.map { $0[c] }.filter { $0 != .nothing }
            if cells.isEmpty { return "TEXT" }
            if cells.allSatisfy({ if case .truth = $0 { return true } else { return false } }) { return "BOOLEAN" }
            if cells.allSatisfy({ if case .number(let n) = $0 { return !n.contains(".") && !n.lowercased().contains("e") } else { return false } }) { return "BIGINT" }
            return cells.allSatisfy({ if case .number = $0 { return true } else { return false } }) ? "DOUBLE PRECISION" : "TEXT"
        }
        var out = "CREATE TABLE \(table) (\n" + zip(columns, types).map { "  \(quoted($0)) \($1)" }.joined(separator: ",\n") + "\n);\n"
        let names = columns.map(quoted).joined(separator: ", ")
        func field(_ cell: Tree, _ type: String) -> String { type == "TEXT" && cell != .nothing ? value(.text(cell.plain)) : value(cell) }
        for start in stride(from: 0, to: rows.count, by: 500) {
            let part = rows[start..<min(start + 500, rows.count)].map { row -> String in "  (" + zip(row, types).map(field).joined(separator: ", ") + ")" }
            out += "\nINSERT INTO \(table) (\(names)) VALUES\n" + part.joined(separator: ",\n") + ";\n"
        }
        return out
    }

    // MARK: From file to file

    /// Reads a file of data. Files with levels (settings, records in records) keep them for `DataFile.text(as:)`.
    static func read(_ data: Data, type: String, name: String) throws -> DataFile {
        switch type.lowercased() {
        case "csv": return DataFile(table: DataTable(csv: text(data), name: name))
        case "tsv", "tab": return DataFile(table: DataTable(csv: text(data), separator: "\t", name: name))
        case "json": return DataFile(tree: try Tree(json: text(data)), name: name)
        case "jsonl", "ndjson":
            var all: [Tree] = []
            for (i, line) in text(data).split(separator: "\n", omittingEmptySubsequences: false).enumerated() where !line.allSatisfy(\.isWhitespace) {
                do { all.append(try Tree(json: String(line))) } catch { throw Tree.Trouble(words: "Line \(i + 1) isn't a record") }
            }
            return DataFile(tree: .list(all), name: name)
        case "yaml", "yml": return DataFile(tree: try Tree(yaml: text(data)), name: name)
        case "toml": return DataFile(tree: try Tree(toml: text(data)), name: name)
        case "xml": return DataFile(tree: try Tree(xml: data), name: name)
        case "ini", "properties", "conf", "cfg": return DataFile(table: DataTable(ini: text(data), name: name))
        case "xlsx", "xlsm": return DataFile(tables: try Spreadsheet.read(data))
        case "md", "markdown":
            guard let table = DataTable(markdown: text(data), name: name) else { throw Tree.Trouble(words: "There's no table in it") }
            return DataFile(table: table)
        default: throw Tree.Trouble(words: "It isn't a file of data")
        }
    }
}

/// What was read: tables, or something with levels that would lose them in a table.
struct DataFile {
    var tables: [DataTable]
    var tree: Tree

    init(table: DataTable) { (tables, tree) = ([table], table.tree) }
    init(tree: Tree, name: String) { (tables, self.tree) = ([DataTable(tree, name: name)], tree) }
    init(tables: [DataTable]) {
        self.tables = tables
        tree = tables.count == 1 ? tables[0].tree : .map(tables.map { Tree.Pair($0.name, $0.tree) })
    }

    var table: DataTable { tables.first ?? DataTable(name: "data", columns: [], rows: []) }

    func text(as format: DataTable.Format) -> String {
        switch format {
        case .csv: return table.csv()
        case .tsv: return table.csv(separator: "\t")
        case .json: return tree.json() + "\n"
        case .jsonl:
            if case .list(let all) = tree { return all.map { $0.json(indent: nil) + "\n" }.joined() }
            guard case .list(let rows) = table.tree, tables.count == 1, table.columns != ["name", "value"] else { return tree.json(indent: nil) + "\n" }
            return rows.map { $0.json(indent: nil) + "\n" }.joined()
        case .yaml: return tree.yaml()
        case .toml: return tree.toml(listName: table.name.isEmpty ? "items" : table.name)
        case .xml: return tree.xml(root: table.name.isEmpty ? "data" : table.name)
        case .sql: return tables.map { $0.sql() }.joined(separator: "\n")
        case .markdown: return tables.count == 1 ? table.markdown() : tables.map { "## \($0.name)\n\n" + $0.markdown() }.joined(separator: "\n")
        case .html: return table.html()
        }
    }
}
