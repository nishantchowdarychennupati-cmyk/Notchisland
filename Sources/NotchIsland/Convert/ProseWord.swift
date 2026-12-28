import Foundation

extension Prose {
    // MARK: Reading Word files

    /// A .docx with its headings, lists, tables, links and pictures.
    init(docx data: Data) throws {
        let files = try MiniZip.read(data) { $0.hasPrefix("word/") || $0.hasPrefix("docProps/") }
        guard let main = files["word/document.xml"] else { throw Tree.Trouble(words: "It isn't a Word file") }
        let reader = WordReader(files)
        blocks = reader.read(main)
        pictures = reader.pictures
        if let core = files["docProps/core.xml"], let tree = try? Tree(xml: core), let words = tree["cp:coreProperties"]?["dc:title"]?.plain, words != "Word Document" { title = words }
    }

    // MARK: Writing Word files

    /// A real Word file: headings show in its navigation and contents, lists count by themselves, tables can be changed.
    /// `size`: how big a picture is, in pixels.
    func docx(name: String, size: (Data) -> (Int, Int)?) -> Data {
        var rels: [(id: String, type: String, target: String, isOutside: Bool)] = [("rId1", "styles", "styles.xml", false), ("rId2", "numbering", "numbering.xml", false)]
        var media: [MiniZip.Entry] = [], places: [String: (String, Int, Int)] = [:], drawing = 0, lists: [(isNumbered: Bool, start: Int)] = []
        func picture(_ source: String, _ words: String) -> String {
            guard let data = pictures[source] else { return "" }
            if places[source] == nil {
                guard let (width, height) = size(data), width > 0, height > 0 else { return "" }
                let kind = Self.mediaType(source, data).components(separatedBy: "/").last!.replacingOccurrences(of: "jpeg", with: "jpg"), file = "image\(media.count + 1).\(kind)", id = "rId\(rels.count + 1)"
                guard ["png", "jpg", "gif"].contains(kind) else { return "" }
                media.append(MiniZip.Entry(name: "word/media/" + file, data: data, isStored: true))
                rels.append((id, "image", "media/" + file, false))
                places[source] = (id, width, height)
            }
            guard let (id, width, height) = places[source] else { return "" }
            // At most as wide as the text (6.27 inches on A4), at 96 dots per inch.
            let scale = min(1, 6.27 * 96 / Double(width), 8.5 * 96 / Double(height)), w = Int(Double(width) * scale * 9525), h = Int(Double(height) * scale * 9525)
            drawing += 1
            return "<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(w)\" cy=\"\(h)\"/><wp:docPr id=\"\(drawing)\" name=\"Picture \(drawing)\" descr=\"\(Tree.escaped(words))\"/><a:graphic xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:nvPicPr><pic:cNvPr id=\"\(drawing)\" name=\"Picture \(drawing)\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"\(id)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(w)\" cy=\"\(h)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>"
        }
        func runs(_ spans: [Span]) -> String {
            spans.map { span in
                if let source = span.picture { return picture(source, span.text) }
                var look = ""
                if span.style.contains(.code) { look += "<w:rStyle w:val=\"CodeWords\"/>" } else if span.link != nil { look += "<w:rStyle w:val=\"Hyperlink\"/>" }
                if span.style.contains(.bold) { look += "<w:b/>" }
                if span.style.contains(.italic) { look += "<w:i/>" }
                if span.style.contains(.struck) { look += "<w:strike/>" }
                if span.style.contains(.underlined) { look += "<w:u w:val=\"single\"/>" }
                if span.style.contains(.above) { look += "<w:vertAlign w:val=\"superscript\"/>" } else if span.style.contains(.below) { look += "<w:vertAlign w:val=\"subscript\"/>" }
                let words = span.text.components(separatedBy: "\n").map { line in line.components(separatedBy: "\t").map { $0.isEmpty ? "" : "<w:t xml:space=\"preserve\">\(Tree.escaped($0))</w:t>" }.joined(separator: "<w:tab/>") }.joined(separator: "<w:br/>")
                let run = "<w:r>" + (look.isEmpty ? "" : "<w:rPr>\(look)</w:rPr>") + words + "</w:r>"
                guard let link = span.link, !link.isEmpty else { return run }
                if link.hasPrefix("#") { return run }
                let id = rels.first { $0.isOutside && $0.target == link }?.id ?? { rels.append(("rId\(rels.count + 1)", "hyperlink", link, true)); return rels.last!.id }()
                return "<w:hyperlink r:id=\"\(id)\">\(run)</w:hyperlink>"
            }.joined()
        }
        func paragraph(_ look: String, _ inner: String) -> String { "<w:p>" + (look.isEmpty ? "" : "<w:pPr>\(look)</w:pPr>") + inner + "</w:p>" }
        func put(_ blocks: [Block], _ level: Int, _ frame: String) -> String {
            blocks.map { block in
                switch block {
                case .heading(let n, let spans): return paragraph("<w:pStyle w:val=\"Heading\(min(max(n, 1), 6))\"/>", runs(spans))
                case .paragraph(let spans): return paragraph(frame, runs(spans))
                case .picture(let source, let words): return paragraph("<w:jc w:val=\"center\"/>", picture(source, words))
                case .rule: return paragraph("<w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"BFBFBF\"/></w:pBdr>", "")
                case .code(let code, _): return paragraph("<w:pStyle w:val=\"Code\"/>", runs([Span(text: code.hasSuffix("\n") ? String(code.dropLast()) : code)]))
                case .quote(let inner): return put(inner, level, "<w:pStyle w:val=\"Quote\"/>")
                case .list(let isNumbered, let start, let items):
                    lists.append((isNumbered, start))
                    let number = lists.count
                    return items.map { item in
                        var isFirst = true
                        return item.map { part -> String in
                            defer { isFirst = false }
                            if case .paragraph(let spans) = part {
                                // (What follows in the same item is set in, without a number of its own.)
                                return paragraph(isFirst ? "<w:pStyle w:val=\"ListParagraph\"/><w:numPr><w:ilvl w:val=\"\(min(level, 8))\"/><w:numId w:val=\"\(number)\"/></w:numPr>" : "<w:pStyle w:val=\"ListParagraph\"/><w:ind w:left=\"\(720 + 360 * min(level, 8))\"/>", runs(spans))
                            }
                            return put([part], level + 1, "<w:pStyle w:val=\"ListParagraph\"/><w:ind w:left=\"\(720 + 360 * min(level, 8))\"/>")
                        }.joined()
                    }.joined()
                case .table(let rows, let hasHead):
                    let columns = max(rows.map(\.count).max() ?? 1, 1), width = 9026 / columns
                    return "<w:tbl><w:tblPr><w:tblStyle w:val=\"TableGrid\"/><w:tblW w:w=\"5000\" w:type=\"pct\"/><w:tblLook w:val=\"04A0\"/></w:tblPr><w:tblGrid>" + String(repeating: "<w:gridCol w:w=\"\(width)\"/>", count: columns) + "</w:tblGrid>"
                        + rows.enumerated().map { r, row in
                            "<w:tr>" + (r == 0 && hasHead ? "<w:trPr><w:tblHeader/></w:trPr>" : "") + (0..<columns).map { c in
                                let spans = (c < row.count ? row[c] : []).map { span -> Span in var span = span; if r == 0 && hasHead { span.style.insert(.bold) }; return span }
                                return "<w:tc><w:tcPr><w:tcW w:w=\"\(width)\" w:type=\"dxa\"/></w:tcPr>" + paragraph("<w:spacing w:after=\"0\"/>", runs(spans)) + "</w:tc>"
                            }.joined() + "</w:tr>"
                        }.joined() + "</w:tbl>" + paragraph("<w:spacing w:after=\"0\"/>", "")
                }
            }.joined()
        }
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", w = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\"", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", package = "http://schemas.openxmlformats.org/package/2006"
        let body = put(blocks, 0, "")
        let document = head + "<w:document \(w) xmlns:r=\"\(office)\" xmlns:wp=\"http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing\"><w:body>\(body)<w:sectPr><w:pgSz w:w=\"11906\" w:h=\"16838\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"708\" w:footer=\"708\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        func style(_ id: String, _ name: String, kind: String = "paragraph", based: String? = "Normal", next: String? = nil, isDefault: Bool = false, _ inner: String) -> String {
            "<w:style w:type=\"\(kind)\"\(isDefault ? " w:default=\"1\"" : "") w:styleId=\"\(id)\"><w:name w:val=\"\(name)\"/>" + (based.map { "<w:basedOn w:val=\"\($0)\"/>" } ?? "") + (next.map { "<w:next w:val=\"\($0)\"/>" } ?? "") + "<w:qFormat/>\(inner)</w:style>"
        }
        var styles = head + "<w:styles \(w)><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Calibri\" w:hAnsi=\"Calibri\" w:eastAsia=\"Calibri\" w:cs=\"Calibri\"/><w:sz w:val=\"22\"/><w:szCs w:val=\"22\"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after=\"160\" w:line=\"264\" w:lineRule=\"auto\"/></w:pPr></w:pPrDefault></w:docDefaults>"
        styles += style("Normal", "Normal", based: nil, isDefault: true, "")
        for (level, size, room) in [(1, 36, 360), (2, 30, 300), (3, 26, 260), (4, 24, 220), (5, 22, 200), (6, 22, 200)] {
            styles += style("Heading\(level)", "heading \(level)", next: "Normal", "<w:pPr><w:keepNext/><w:keepLines/><w:spacing w:before=\"\(room)\" w:after=\"100\"/><w:outlineLvl w:val=\"\(level - 1)\"/></w:pPr><w:rPr><w:b/><w:color w:val=\"1F2937\"/><w:sz w:val=\"\(size)\"/></w:rPr>")
        }
        styles += style("ListParagraph", "List Paragraph", "<w:pPr><w:spacing w:after=\"60\"/></w:pPr>")
        styles += style("Quote", "Quote", "<w:pPr><w:pBdr><w:left w:val=\"single\" w:sz=\"18\" w:space=\"10\" w:color=\"D1D5DB\"/></w:pBdr><w:ind w:left=\"360\"/></w:pPr><w:rPr><w:color w:val=\"4B5563\"/></w:rPr>")
        styles += style("Code", "Code", "<w:pPr><w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"F3F4F6\"/><w:spacing w:line=\"240\" w:lineRule=\"auto\"/></w:pPr><w:rPr><w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/><w:sz w:val=\"18\"/></w:rPr>")
        styles += style("CodeWords", "Code Words", kind: "character", based: nil, "<w:rPr><w:rFonts w:ascii=\"Menlo\" w:hAnsi=\"Menlo\" w:cs=\"Menlo\"/><w:sz w:val=\"20\"/></w:rPr>")
        styles += style("Hyperlink", "Hyperlink", kind: "character", based: nil, "<w:rPr><w:color w:val=\"0563C1\"/><w:u w:val=\"single\"/></w:rPr>")
        let edges = ["top", "left", "bottom", "right", "insideH", "insideV"].map { "<w:\($0) w:val=\"single\" w:sz=\"4\" w:space=\"0\" w:color=\"BFBFBF\"/>" }.joined()
        styles += "<w:style w:type=\"table\" w:styleId=\"TableGrid\"><w:name w:val=\"Table Grid\"/><w:tblPr><w:tblBorders>\(edges)</w:tblBorders><w:tblCellMar><w:top w:w=\"60\" w:type=\"dxa\"/><w:left w:w=\"108\" w:type=\"dxa\"/><w:bottom w:w=\"60\" w:type=\"dxa\"/><w:right w:w=\"108\" w:type=\"dxa\"/></w:tblCellMar></w:tblPr></w:style></w:styles>"
        func levels(_ isNumbered: Bool) -> String {
            (0..<9).map { i in
                let left = 720 + 360 * i, sign = isNumbered ? (["decimal", "lowerLetter", "lowerRoman"][i % 3], "%\(i + 1).") : ("bullet", ["•", "◦", "▪"][i % 3])
                return "<w:lvl w:ilvl=\"\(i)\"><w:start w:val=\"1\"/><w:numFmt w:val=\"\(sign.0)\"/><w:lvlText w:val=\"\(sign.1)\"/><w:lvlJc w:val=\"left\"/><w:pPr><w:ind w:left=\"\(left)\" w:hanging=\"360\"/></w:pPr></w:lvl>"
            }.joined()
        }
        var numbering = head + "<w:numbering \(w)><w:abstractNum w:abstractNumId=\"0\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(levels(false))</w:abstractNum><w:abstractNum w:abstractNumId=\"1\"><w:multiLevelType w:val=\"hybridMultilevel\"/>\(levels(true))</w:abstractNum>"
        for (i, list) in lists.enumerated() {
            // (Every list counts from its own start.)
            let starts = list.isNumbered ? (0..<9).map { "<w:lvlOverride w:ilvl=\"\($0)\"><w:startOverride w:val=\"\($0 == 0 ? list.start : 1)\"/></w:lvlOverride>" }.joined() : ""
            numbering += "<w:num w:numId=\"\(i + 1)\"><w:abstractNumId w:val=\"\(list.isNumbered ? 1 : 0)\"/>\(starts)</w:num>"
        }
        numbering += "</w:numbering>"
        let relations = head + "<Relationships xmlns=\"\(package)/relationships\">" + rels.map { "<Relationship Id=\"\($0.id)\" Type=\"\(office)/\($0.type)\" Target=\"\(Tree.escaped($0.target))\"\($0.isOutside ? " TargetMode=\"External\"" : "")/>" }.joined() + "</Relationships>"
        let types = head + "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"jpg\" ContentType=\"image/jpeg\"/><Default Extension=\"gif\" ContentType=\"image/gif\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/><Override PartName=\"/word/numbering.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml\"/><Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/></Types>"
        let core = head + "<cp:coreProperties xmlns:cp=\"\(package)/metadata/core-properties\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:title>\(Tree.escaped(named(name)))</dc:title></cp:coreProperties>"
        func file(_ name: String, _ words: String) -> MiniZip.Entry { MiniZip.Entry(name: name, data: Data(words.utf8)) }
        return MiniZip.write([
            file("[Content_Types].xml", types),
            file("_rels/.rels", head + "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"word/document.xml\"/><Relationship Id=\"rId2\" Type=\"\(package)/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/></Relationships>"),
            file("word/document.xml", document), file("word/_rels/document.xml.rels", relations), file("word/styles.xml", styles), file("word/numbering.xml", numbering), file("docProps/core.xml", core)
        ] + media)
    }
}

/// Walks through a Word file's document.xml.
private final class WordReader: NSObject, XMLParserDelegate {
    private(set) var pictures: [String: Data] = [:]
    private let files: [String: Data]
    private var headings: [String: Int] = [:], listStyles: [String: (Int, Int)] = [:], quotes: Set<String> = [], codes: Set<String> = []
    private var numbered: [Int: [Int: Bool]] = [:], starts: [Int: Int] = [:], links: [String: String] = [:], media: [String: String] = [:]

    init(_ files: [String: Data]) {
        self.files = files
        super.init()
        if let data = files["word/_rels/document.xml.rels"], let list = try? Tree(xml: data)["Relationships"]?["Relationship"] {
            for rel in list.items {
                guard let id = rel["@Id"]?.plain, let target = rel["@Target"]?.plain, let type = rel["@Type"]?.plain else { continue }
                if type.hasSuffix("/hyperlink") { links[id] = target }
                if type.hasSuffix("/image") { media[id] = target.hasPrefix("/") ? String(target.dropFirst()) : "word/" + target }
            }
        }
        if let data = files["word/styles.xml"], let list = try? Tree(xml: data)["w:styles"]?["w:style"] {
            for style in list.items {
                guard let id = style["@w:styleId"]?.plain else { continue }
                let name = style["w:name"]?["@w:val"]?.plain.lowercased() ?? ""
                if name.hasPrefix("heading "), let level = Int(name.dropFirst(8)) { headings[id] = level } else if name == "title" { headings[id] = 1 } else if name == "subtitle" { headings[id] = 2 } else if let level = style["w:pPr"]?["w:outlineLvl"]?["@w:val"].flatMap({ Int($0.plain) }), level < 6 { headings[id] = level + 1 }
                if let number = style["w:pPr"]?["w:numPr"] {
                    // "List Bullet 3" is the third level, though its number doesn't say so.
                    let deep = name.hasPrefix("list") ? (Int(name.suffix(1)) ?? 1) - 1 : 0
                    listStyles[id] = (number["w:numId"]?["@w:val"].flatMap { Int($0.plain) } ?? 0, max(number["w:ilvl"]?["@w:val"].flatMap { Int($0.plain) } ?? 0, deep))
                }
                if name.contains("quote") { quotes.insert(id) }
                if name == "code" || name == "html preformatted" || name.contains("source code") || name == "plain text" { codes.insert(id) }
            }
        }
        if let data = files["word/numbering.xml"], let root = try? Tree(xml: data)["w:numbering"] {
            var kinds: [Int: [Int: Bool]] = [:]
            for list in root["w:abstractNum"]?.items ?? [] {
                guard let id = list["@w:abstractNumId"].flatMap({ Int($0.plain) }) else { continue }
                for level in list["w:lvl"]?.items ?? [] { if let n = level["@w:ilvl"].flatMap({ Int($0.plain) }) { kinds[id, default: [:]][n] = !["bullet", "none"].contains(level["w:numFmt"]?["@w:val"]?.plain ?? "") } }
            }
            for number in root["w:num"]?.items ?? [] {
                guard let id = number["@w:numId"].flatMap({ Int($0.plain) }), let kind = number["w:abstractNumId"]?["@w:val"].flatMap({ Int($0.plain) }) else { continue }
                numbered[id] = kinds[kind]
                if let first = number["w:lvlOverride"]?.items.first, first["@w:ilvl"]?.plain == "0", let start = first["w:startOverride"]?["@w:val"].flatMap({ Int($0.plain) }) { starts[id] = start }
            }
        }
    }

    typealias Flat = (block: Prose.Block, list: (id: Int, level: Int)?, isQuote: Bool)

    // What's being read.
    private struct Paragraph { var spans: [Prose.Span] = [], style = "", list: (Int, Int)?, outline: Int? }
    private struct Table { var rows: [[[Prose.Span]]] = [], row: [[Prose.Span]] = [], cell: [Prose.Span] = [], hasHead = false, skip = 0 }
    private var flat: [Flat] = []
    private var paragraph: Paragraph?, saved: [Paragraph?] = [], tables: [Table] = [], look: Prose.Style = [], link: String?, isText = false, isDeleted = 0, isFallback = 0, inParagraphLook = false, field = "", words = "", alt = ""

    func read(_ data: Data) -> [Prose.Block] {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return Self.nested(flat, numbered, starts)
    }

    private static func isOn(_ attributes: [String: String]) -> Bool { !["0", "false", "none", "off"].contains(attributes["w:val"] ?? "1") }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        if name == "mc:Fallback" { isFallback += 1 }
        guard isFallback == 0 else { return }
        switch name {
        case "w:p": saved.append(paragraph); paragraph = Paragraph(); link = nil
        case "w:pPr": inParagraphLook = true
        case "w:pStyle": paragraph?.style = a["w:val"] ?? ""
        case "w:outlineLvl": if let level = a["w:val"].flatMap(Int.init), level < 6 { paragraph?.outline = level + 1 }
        case "w:numId", "w:ilvl":
            guard inParagraphLook, let value = a["w:val"].flatMap(Int.init) else { break }
            let now = paragraph?.list ?? (0, 0)
            paragraph?.list = name == "w:numId" ? (value, now.1) : (now.0, value)
        case "w:r": look = []
        case "w:b": if !inParagraphLook, Self.isOn(a) { look.insert(.bold) }
        case "w:i": if !inParagraphLook, Self.isOn(a) { look.insert(.italic) }
        case "w:strike", "w:dstrike": if !inParagraphLook, Self.isOn(a) { look.insert(.struck) }
        case "w:u": if !inParagraphLook, link == nil, Self.isOn(a) { look.insert(.underlined) }
        case "w:rFonts": if !inParagraphLook, let font = a["w:ascii"]?.lowercased(), ["courier", "consolas", "menlo", "monaco", "mono"].contains(where: font.contains) { look.insert(.code) }
        case "w:rStyle": if let style = a["w:val"]?.lowercased(), style.contains("code") { look.insert(.code) }
        case "w:vertAlign": if a["w:val"] == "superscript" { look.insert(.above) } else if a["w:val"] == "subscript" { look.insert(.below) }
        case "w:t": isText = isDeleted == 0; words = ""
        case "w:del", "w:moveFrom": isDeleted += 1
        case "w:br", "w:cr": if a["w:type"] == nil || a["w:type"] == "textWrapping" { add("\n") }
        case "w:tab": if !inParagraphLook { add("\t") }
        case "w:noBreakHyphen": add("\u{2011}")
        case "w:hyperlink": link = a["r:id"].flatMap { links[$0] } ?? a["w:anchor"].map { "#" + $0 }
        case "wp:docPr": alt = a["descr"] ?? ""
        case "a:blip":
            if let id = a["r:embed"], let path = media[id], let data = files[path] {
                let source = path.components(separatedBy: "/").last!
                pictures[source] = data
                paragraph?.spans.append(Prose.Span(text: alt, picture: source))
            }
        case "w:tbl": tables.append(Table())
        case "w:tblHeader": if !tables.isEmpty, tables[tables.count - 1].rows.isEmpty, Self.isOn(a) { tables[tables.count - 1].hasHead = true }
        case "w:tr": if !tables.isEmpty { tables[tables.count - 1].row = [] }
        case "w:tc": if !tables.isEmpty { tables[tables.count - 1].cell = []; tables[tables.count - 1].skip = 0 }
        case "w:gridSpan": if !tables.isEmpty { tables[tables.count - 1].skip = max(min((a["w:val"].flatMap(Int.init) ?? 1) - 1, 60), 0) }
        default: break
        }
    }

    private func add(_ text: String) { if isDeleted == 0 { paragraph?.spans.append(Prose.Span(text: text, style: look, link: link)) } }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if isText { words += string } }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "mc:Fallback" { isFallback -= 1; return }
        guard isFallback == 0 else { return }
        switch name {
        case "w:pPr": inParagraphLook = false
        case "w:t": if isText { add(words) }; isText = false
        case "w:del", "w:moveFrom": isDeleted -= 1
        case "w:hyperlink": link = nil
        case "w:p":
            let done = paragraph ?? Paragraph()
            paragraph = saved.popLast() ?? nil
            let spans = Prose.tidy(done.spans)
            if !tables.isEmpty {
                // Every paragraph of a cell is a line in it.
                if !spans.isEmpty { if !tables[tables.count - 1].cell.isEmpty { tables[tables.count - 1].cell.append(Prose.Span(text: "\n")) }; tables[tables.count - 1].cell += spans }
                return
            }
            guard !spans.isEmpty else { return }
            if let level = headings[done.style] ?? done.outline { flat.append((.heading(level, spans.map { span in var span = span; span.style.remove(.bold); return span }), nil, false)); return }
            if spans.allSatisfy({ $0.picture != nil }) { for span in spans { flat.append((.picture(span.picture!, words: span.text), nil, false)) }; return }
            if codes.contains(done.style) {
                let words = Prose.plain(done.spans) + "\n"
                if case .code(let before, _)? = flat.last?.block { flat[flat.count - 1].block = .code(before + words, language: "") } else { flat.append((.code(words, language: ""), nil, false)) }
                return
            }
            let list = done.list.map { ($0.0 == 0 ? listStyles[done.style]?.0 ?? 0 : $0.0, $0.1) } ?? listStyles[done.style]
            flat.append((.paragraph(spans), list.flatMap { $0.0 > 0 ? $0 : nil }, quotes.contains(done.style)))
        case "w:tc":
            if !tables.isEmpty { let t = tables[tables.count - 1]; tables[tables.count - 1].row += [Prose.tidy(t.cell)] + Array(repeating: [], count: t.skip) }
        case "w:tr": if !tables.isEmpty { let row = tables[tables.count - 1].row; if !row.isEmpty { tables[tables.count - 1].rows.append(row) } }
        case "w:tbl":
            guard let done = tables.popLast(), !done.rows.isEmpty else { return }
            // A table in a cell: its words, line by line.
            if !tables.isEmpty {
                var words: [Prose.Span] = []
                for row in done.rows {
                    words.append(Prose.Span(text: "\n"))
                    for (i, cell) in row.enumerated() { words.append(Prose.Span(text: i > 0 ? "  " : "")); words += cell }
                }
                tables[tables.count - 1].cell += words
            } else {
                let hasHead = done.hasHead || done.rows.count > 1
                // (The names on top are bold anyway.)
                let rows = done.rows.enumerated().map { r, row in r > 0 || !hasHead ? row : row.map { $0.map { span in var span = span; span.style.remove(.bold); return span } } }
                flat.append((.table(rows, hasHead: hasHead), nil, false))
            }
        default: break
        }
    }

    /// Word keeps lists as paragraphs with a level. Here they become lists in lists.
    private static func nested(_ flat: [Flat], _ numbered: [Int: [Int: Bool]], _ starts: [Int: Int]) -> [Prose.Block] {
        // A list that goes on after a paragraph carries on counting.
        var out: [Prose.Block] = [], at = 0, next = starts
        func list(_ level: Int, _ id: Int) -> Prose.Block {
            var items: [[Prose.Block]] = []
            while at < flat.count, let here = flat[at].list, here.level >= level {
                if here.level > level { let inner = list(here.level, here.id); if items.isEmpty { items.append([inner]) } else { items[items.count - 1].append(inner) } } else if here.id != id { break } else { items.append([flat[at].block]); at += 1 }
            }
            let isNumbered = numbered[id]?[level] ?? false, start = level == 0 && isNumbered ? next[id] ?? 1 : 1
            if level == 0 { next[id] = start + items.count }
            return .list(isNumbered: isNumbered, start: start, items: items)
        }
        while at < flat.count {
            if let here = flat[at].list { out.append(list(here.level, here.id)); continue }
            if flat[at].isQuote {
                var inner: [Prose.Block] = []
                while at < flat.count, flat[at].isQuote, flat[at].list == nil { inner.append(flat[at].block); at += 1 }
                out.append(.quote(inner))
                continue
            }
            out.append(flat[at].block)
            at += 1
        }
        return out
    }
}
