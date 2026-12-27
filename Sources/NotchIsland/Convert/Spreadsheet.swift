import Foundation

/// Excel files (.xlsx): every sheet's cells as Excel shows them, and a clean workbook out of any table.
enum Spreadsheet {
    // MARK: Reading

    static func read(_ data: Data) throws -> [DataTable] {
        let files = try MiniZip.read(data) { $0.hasSuffix(".xml") || $0.hasSuffix(".rels") }
        guard let book = files["xl/workbook.xml"], let tree = try? Tree(xml: book), let root = tree["workbook"] ?? tree["x:workbook"] else { throw Tree.Trouble(words: "It isn't an Excel file") }
        let shared = files["xl/sharedStrings.xml"].map { Words.read($0) } ?? []
        let styles = files["xl/styles.xml"].map { Styles($0) } ?? Styles(nil)
        let is1904 = root["workbookPr"]?["@date1904"].map { $0.plain == "1" || $0.plain == "true" } ?? false
        // Which file is which sheet.
        var paths: [String: String] = [:]
        if let rels = files["xl/_rels/workbook.xml.rels"], let list = try? Tree(xml: rels)["Relationships"]?["Relationship"] {
            for rel in list.items { if let id = rel["@Id"]?.plain, let target = rel["@Target"]?.plain { paths[id] = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target } }
        }
        var tables: [DataTable] = []
        for (i, sheet) in (root["sheets"]?["sheet"]?.items ?? []).enumerated() where sheet["@state"]?.plain.lowercased().contains("hidden") != true {
            let path = sheet["@r:id"].flatMap { paths[$0.plain] } ?? "xl/worksheets/sheet\(i + 1).xml"
            guard let body = files[path] else { continue }
            let rows = SheetReader(shared: shared, styles: styles, is1904: is1904).rows(body)
            if rows.isEmpty { continue }
            tables.append(DataTable(name: sheet["@name"]?.plain ?? "Sheet \(i + 1)", cells: rows))
        }
        guard !tables.isEmpty else { throw Tree.Trouble(words: "There's nothing in it") }
        return tables
    }

    /// The words cells share. (Read with a parser of its own: `Tree` trims spaces, and here they count.)
    private final class Words: NSObject, XMLParserDelegate {
        var all: [String] = [], text = "", isText = false, isReading = false
        static func read(_ data: Data) -> [String] {
            let words = Words(), parser = XMLParser(data: data)
            parser.delegate = words
            parser.parse()
            return words.all
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            switch name {
            case "si": text = ""
            case "rPh": isReading = true  // how Japanese words are read, printed small above them
            case "t": isText = !isReading
            default: break
            }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "si": all.append(text)
            case "rPh": isReading = false
            case "t": isText = false
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if isText { text += string } }
    }

    /// Which numbers are dates, and which are per cent.
    private struct Styles {
        enum Kind { case plain, date, time, both, percent }
        var kinds: [Kind] = []

        init(_ data: Data?) {
            guard let data, let sheet = try? Tree(xml: data)["styleSheet"] else { return }
            var own: [Int: String] = [:]
            for format in sheet["numFmts"]?["numFmt"]?.items ?? [] { if let id = format["@numFmtId"].flatMap({ Int($0.plain) }) { own[id] = format["@formatCode"]?.plain ?? "" } }
            kinds = (sheet["cellXfs"]?["xf"]?.items ?? []).map { xf in
                let id = xf["@numFmtId"].flatMap { Int($0.plain) } ?? 0
                switch id {
                case 14...17, 27...31, 34...36, 50...54, 57, 58: return .date
                case 18...21, 32, 33, 45...47, 55, 56: return .time
                case 22: return .both
                case 9, 10: return .percent
                default: return own[id].map(Self.kind) ?? .plain
                }
            }
        }

        static func kind(_ code: String) -> Kind {
            // Without "words in quotes", [colours] and signs behind a backslash.
            let bare = code.replacingOccurrences(of: #""[^"]*"|\\.|\[[^\]hms]*\]|_.|\*."#, with: "", options: .regularExpression).lowercased().split(separator: ";").first.map(String.init) ?? ""
            let day = bare.contains("y") || bare.contains("d"), clock = bare.contains("h") || bare.contains("s")
            if day && clock { return .both }
            if day { return .date }
            if clock { return .time }
            if bare.contains("mmm") { return .date }
            return bare.contains("%") ? .percent : .plain
        }

        func kind(_ index: Int) -> Kind { kinds.indices.contains(index) ? kinds[index] : .plain }
    }

    private final class SheetReader: NSObject, XMLParserDelegate {
        let shared: [String], styles: Styles, is1904: Bool
        var cells: [[Tree]] = [], row = 0, column = 0, type = "", style = 0, text = "", takes = false, inCell = false

        init(shared: [String], styles: Styles, is1904: Bool) { (self.shared, self.styles, self.is1904) = (shared, styles, is1904) }

        func rows(_ data: Data) -> [[Tree]] {
            let parser = XMLParser(data: data)
            parser.delegate = self
            parser.parse()
            // Without the empty rows and columns around the table.
            while cells.last?.allSatisfy({ $0 == .nothing }) == true { cells.removeLast() }
            let firsts = cells.compactMap { $0.firstIndex { $0 != .nothing } }.min() ?? 0
            return cells.drop { $0.allSatisfy { $0 == .nothing } }.map { Array($0.dropFirst(firsts)) }.filter { !$0.allSatisfy { $0 == .nothing } }
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            switch name {
            case "row": row = attributes["r"].flatMap(Int.init).map { $0 - 1 } ?? row + 1; column = 0
            case "c":
                inCell = true
                (type, style, text) = (attributes["t"] ?? "n", attributes["s"].flatMap(Int.init) ?? 0, "")
                if let place = attributes["r"] { column = Spreadsheet.column(place) }
            case "v", "t": takes = inCell
            case "rPh": inCell = false
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if takes { text += string } }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "v", "t": takes = false
            case "rPh": inCell = true
            case "c":
                inCell = false
                // (A broken file can name a cell far beyond what Excel has.)
                guard row >= 0, row < 1_048_576, column >= 0, column < 16_384 else { return }
                let value = self.value
                if value != .nothing {
                    while cells.count <= row { cells.append([]) }
                    while cells[row].count <= column { cells[row].append(.nothing) }
                    cells[row][column] = value
                }
                column += 1
            default: break
            }
        }

        private var value: Tree {
            switch type {
            case "s": return Int(text).flatMap { shared.indices.contains($0) ? shared[$0] : nil }.map { $0.isEmpty ? .nothing : .text($0) } ?? .nothing
            case "str", "inlineStr", "e", "d": return text.isEmpty ? .nothing : .text(text)
            case "b": return .truth(text == "1")
            default:
                guard let number = Double(text) else { return text.isEmpty ? .nothing : .text(text) }
                switch styles.kind(style) {
                case .plain: return .number(Spreadsheet.tidy(number))
                case .percent: return .text(Spreadsheet.tidy(number * 100) + "%")
                case .date: return .text(Spreadsheet.day(number, is1904: is1904))
                case .time: return .text(Spreadsheet.clock(number))
                case .both: return .text(Spreadsheet.day(number, is1904: is1904) + " " + Spreadsheet.clock(number))
                }
            }
        }
    }

    /// 0.1 + 0.2 as Excel shows it: 15 digits.
    static func tidy(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
        let short = String(format: "%.15g", value)
        return Tree.isNumber(short) ? short : "\(value)"
    }

    /// Excel counts days from the last day of 1899, and believes 1900 was a leap year.
    static func day(_ serial: Double, is1904: Bool) -> String {
        var days = Int(serial.rounded(.down)) + (is1904 ? 1462 : 0)
        if days < 60 { days += 1 }
        // Civil date from days, as in the Gregorian calendar.
        let z = days - 25_569 + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1, m = mp < 10 ? mp + 3 : mp - 9
        return String(format: "%04d-%02d-%02d", yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }

    static func clock(_ serial: Double) -> String {
        let s = Int(((serial - serial.rounded(.down)) * 86_400).rounded()) % 86_400
        return s % 60 == 0 ? String(format: "%02d:%02d", s / 3600, s / 60 % 60) : String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    /// "AB12" → 27.
    static func column(_ place: String) -> Int {
        var n = 0
        for u in place.unicodeScalars { guard let letter = ("A"..."Z").contains(u) ? Int(u.value) - 64 : nil, n < 20_000 else { break }; n = n * 26 + letter }
        return n - 1
    }

    static func letters(_ column: Int) -> String {
        var n = column + 1, out = ""
        while n > 0 { out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out; n = (n - 1) / 26 }
        return out
    }

    // MARK: Writing

    /// A workbook with a sheet for each table: names in bold on a row that stays in view, columns as wide as they need.
    static func write(_ tables: [DataTable]) -> Data {
        var names: [String] = []
        for table in tables {
            // Excel allows 31 letters, not these signs, and no name twice.
            let base = String(table.name.map { "[]:*?/\\".contains($0) ? "-" : $0 }.prefix(28)).trimmingCharacters(in: CharacterSet(charactersIn: "' "))
            var name = base.isEmpty ? "Sheet" : base, n = 2
            while names.contains(where: { $0.lowercased() == name.lowercased() }) { name = "\(base.prefix(26)) \(n)"; n += 1 }
            names.append(name)
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", package = "http://schemas.openxmlformats.org/package/2006"
        var entries = [
            MiniZip.Entry(name: "[Content_Types].xml", data: Data((head + "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>" + tables.indices.map { "<Override PartName=\"/xl/worksheets/sheet\($0 + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>" }.joined() + "</Types>").utf8)),
            MiniZip.Entry(name: "_rels/.rels", data: Data((head + "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>").utf8)),
            MiniZip.Entry(name: "xl/workbook.xml", data: Data((head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(office)\"><sheets>" + names.enumerated().map { "<sheet name=\"\(Tree.escaped($1))\" sheetId=\"\($0 + 1)\" r:id=\"rId\($0 + 1)\"/>" }.joined() + "</sheets></workbook>").utf8)),
            MiniZip.Entry(name: "xl/_rels/workbook.xml.rels", data: Data((head + "<Relationships xmlns=\"\(package)/relationships\">" + tables.indices.map { "<Relationship Id=\"rId\($0 + 1)\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet\($0 + 1).xml\"/>" }.joined() + "<Relationship Id=\"rId\(tables.count + 1)\" Type=\"\(office)/styles\" Target=\"styles.xml\"/></Relationships>").utf8)),
            MiniZip.Entry(name: "xl/styles.xml", data: Data((head + "<styleSheet xmlns=\"\(main)\"><fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/><family val=\"2\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>").utf8)),
        ]
        for (i, table) in tables.enumerated() { entries.append(MiniZip.Entry(name: "xl/worksheets/sheet\(i + 1).xml", data: Data(sheet(table, head: head, main: main).utf8))) }
        return MiniZip.write(entries)
    }

    private static func sheet(_ table: DataTable, head: String, main: String) -> String {
        func cell(_ value: Tree, _ place: String, bold: Bool = false) -> String {
            let style = bold ? " s=\"1\"" : ""
            switch value {
            case .nothing: return ""
            case .truth(let yes): return "<c r=\"\(place)\"\(style) t=\"b\"><v>\(yes ? 1 : 0)</v></c>"
            case .number(let n) where Double(n)?.isFinite == true: return "<c r=\"\(place)\"\(style)><v>\(n)</v></c>"
            default:
                // (A cell holds 32,767 signs at most: Excel calls the file broken otherwise.)
                return "<c r=\"\(place)\"\(style) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(Tree.escaped(String(value.plain.prefix(32_767))))</t></is></c>"
            }
        }
        let widths = table.columns.indices.map { c in min(max(([table.columns[c].count] + table.rows.prefix(200).map { $0.indices.contains(c) ? $0[c].plain.count : 0 }).max() ?? 8, 8) + 2, 60) }
        var out = head + "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><sheetFormatPr defaultRowHeight=\"15\"/>"
        if !widths.isEmpty { out += "<cols>" + widths.enumerated().map { "<col min=\"\($0 + 1)\" max=\"\($0 + 1)\" width=\"\($1)\" customWidth=\"1\"/>" }.joined() + "</cols>" }
        out += "<sheetData><row r=\"1\">" + table.columns.enumerated().map { cell(.text($1), letters($0) + "1", bold: true) }.joined() + "</row>"
        for (r, row) in table.rows.prefix(1_048_575).enumerated() { out += "<row r=\"\(r + 2)\">" + row.enumerated().map { cell($1, letters($0) + "\(r + 2)") }.joined() + "</row>" }
        return out + "</sheetData></worksheet>"
    }
}

extension Tree {
    /// A list's values; one value by itself counts as a list of one, as in XML.
    var items: [Tree] { if case .list(let all) = self { return all } else { return self == .nothing ? [] : [self] } }
}
