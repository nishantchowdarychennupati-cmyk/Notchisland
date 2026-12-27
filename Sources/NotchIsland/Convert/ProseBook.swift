import Foundation

extension Prose {
    // MARK: Reading e-books

    /// An EPUB, its chapters one after the other.
    init(epub data: Data) throws {
        let files = try MiniZip.read(data)
        guard let box = files["META-INF/container.xml"], let path = (try? Tree(xml: box))?["container"]?["rootfiles"]?["rootfile"]?.items.first?["@full-path"]?.plain,
              let opf = files[path], let root = (try? Tree(xml: opf)).flatMap({ $0["package"] ?? $0["opf:package"] }) else { throw Tree.Trouble(words: "It isn't an e-book") }
        // (Locked by the shop it's from.)
        if files["META-INF/encryption.xml"].map({ String(decoding: $0, as: UTF8.self).contains("xmlenc#aes") }) == true { throw Tree.Trouble(words: "The e-book is locked by the shop it’s from") }
        let folder = path.components(separatedBy: "/").dropLast().joined(separator: "/")
        func part(_ tree: Tree?, _ name: String) -> Tree? { tree?[name] ?? tree?["opf:" + name] }
        var paths: [String: String] = [:]
        for item in part(part(root, "manifest"), "item")?.items ?? [] { if let id = item["@id"]?.plain, let href = item["@href"]?.plain { paths[id] = Self.joined(folder, href) } }
        title = part(root, "metadata")?["dc:title"]?.items.first.map { $0["#text"]?.plain ?? $0.plain } ?? ""
        for item in part(part(root, "spine"), "itemref")?.items ?? [] {
            guard let file = item["@idref"].flatMap({ paths[$0.plain] }), let page = files[file] else { continue }
            var chapter = Prose(html: DataTable.text(page))
            let here = file.components(separatedBy: "/").dropLast().joined(separator: "/")
            chapter.renamePictures { source in
                let full = Self.joined(here, source)
                guard let data = files[full] else { return nil }
                pictures[full] = data
                return full
            }
            blocks += chapter.blocks
        }
        guard !blocks.isEmpty else { throw Tree.Trouble(words: "There's nothing in the e-book") }
    }

    /// "Text" + "../Images/a.png" → "Images/a.png".
    static func joined(_ folder: String, _ path: String) -> String {
        var parts = folder.isEmpty ? [] : folder.components(separatedBy: "/")
        for piece in (path.removingPercentEncoding ?? path).components(separatedBy: "#")[0].components(separatedBy: "/") { if piece == ".." { _ = parts.popLast() } else if piece != ".", !piece.isEmpty { parts.append(piece) } }
        return parts.joined(separator: "/")
    }

    /// Gives every picture another name; those without one are left out.
    mutating func renamePictures(_ name: (String) -> String?) {
        func spans(_ all: [Span]) -> [Span] { all.compactMap { span in guard let picture = span.picture else { return span }; guard let new = name(picture) else { return nil }; var span = span; span.picture = new; return span } }
        func walk(_ blocks: [Block]) -> [Block] {
            blocks.compactMap { block in
                switch block {
                case .heading(let n, let s): return .heading(n, spans(s))
                case .paragraph(let s): let kept = spans(s); return kept.isEmpty ? nil : .paragraph(kept)
                case .list(let n, let start, let items): return .list(isNumbered: n, start: start, items: items.map(walk))
                case .quote(let inner): return .quote(walk(inner))
                case .table(let rows, let head): return .table(rows.map { $0.map(spans) }, hasHead: head)
                case .picture(let source, let words): return name(source).map { .picture($0, words: words) }
                case .code, .rule: return block
                }
            }
        }
        blocks = walk(blocks)
    }

    // MARK: Writing e-books

    /// An EPUB 3 that Books, Kobo and Kindle take, with a chapter for every big heading.
    func epub(name: String, language: String = "en", id: String = UUID().uuidString) -> Data {
        let title = named(name), head = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        // Pictures get plain names of their own.
        var names: [String: String] = [:], images: [(String, String, Data)] = []
        for (i, picture) in pictures.sorted(by: { $0.key < $1.key }).enumerated() {
            let type = Self.mediaType(picture.key, picture.value), file = "image\(i + 1).\(type.components(separatedBy: "/")[1].replacingOccurrences(of: "jpeg", with: "jpg").replacingOccurrences(of: "svg+xml", with: "svg"))"
            names[picture.key] = file
            images.append((file, type, picture.value))
        }
        var book = self
        book.renamePictures { names[$0] }
        // A new chapter at every heading of the highest level there's more than one of.
        let levels = book.blocks.compactMap { block -> Int? in if case .heading(let n, _) = block { return n } else { return nil } }
        let level = (1...3).first { n in levels.filter { $0 == n }.count > 1 } ?? 1
        var chapters: [(title: String, blocks: [Block])] = []
        for block in book.blocks {
            if case .heading(let n, let spans) = block, n <= level { chapters.append((Self.plain(spans), [block])) } else if chapters.isEmpty { chapters.append((title, [block])) } else { chapters[chapters.count - 1].blocks.append(block) }
        }
        // (A lone title goes with the chapter that follows.)
        var i = 0
        while i + 1 < chapters.count { if chapters[i].blocks.count == 1, case .heading = chapters[i].blocks[0] { chapters[i + 1].blocks.insert(contentsOf: chapters[i].blocks, at: 0); chapters.remove(at: i) } else { i += 1 } }
        if chapters.isEmpty { chapters = [(title, [])] }
        func page(_ title: String, _ body: String, _ more: String = "") -> String {
            head + "<!DOCTYPE html>\n<html xmlns=\"http://www.w3.org/1999/xhtml\"\(more) lang=\"\(language)\" xml:lang=\"\(language)\">\n<head><title>\(Tree.escaped(title))</title><link rel=\"stylesheet\" type=\"text/css\" href=\"style.css\"/></head>\n<body>\n\(body)\n</body>\n</html>\n"
        }
        func file(_ name: String, _ words: String) -> MiniZip.Entry { MiniZip.Entry(name: name, data: Data(words.utf8)) }
        let stamp = ISO8601DateFormatter().string(from: Date())
        var opf = head + "<package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\"><dc:identifier id=\"id\">urn:uuid:\(id)</dc:identifier><dc:title>\(Tree.escaped(title))</dc:title><dc:language>\(language)</dc:language><meta property=\"dcterms:modified\">\(stamp)</meta></metadata><manifest><item id=\"nav\" href=\"nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/><item id=\"ncx\" href=\"toc.ncx\" media-type=\"application/x-dtbncx+xml\"/><item id=\"css\" href=\"style.css\" media-type=\"text/css\"/>"
        for i in chapters.indices { opf += "<item id=\"c\(i + 1)\" href=\"chapter\(i + 1).xhtml\" media-type=\"application/xhtml+xml\"/>" }
        for (i, image) in images.enumerated() { opf += "<item id=\"i\(i + 1)\" href=\"\(image.0)\" media-type=\"\(image.1)\"/>" }
        opf += "</manifest><spine toc=\"ncx\">" + chapters.indices.map { "<itemref idref=\"c\($0 + 1)\"/>" }.joined() + "</spine></package>"
        let nav = page(title, "<nav epub:type=\"toc\" id=\"toc\"><h1>Contents</h1><ol>" + chapters.enumerated().map { "<li><a href=\"chapter\($0 + 1).xhtml\">\(Tree.escaped($1.title.isEmpty ? "Chapter \($0 + 1)" : $1.title))</a></li>" }.joined() + "</ol></nav>", " xmlns:epub=\"http://www.idpf.org/2007/ops\"")
        let ncx = head + "<ncx xmlns=\"http://www.daisy.org/z3986/2005/ncx/\" version=\"2005-1\"><head><meta name=\"dtb:uid\" content=\"urn:uuid:\(id)\"/></head><docTitle><text>\(Tree.escaped(title))</text></docTitle><navMap>" + chapters.enumerated().map { "<navPoint id=\"n\($0 + 1)\" playOrder=\"\($0 + 1)\"><navLabel><text>\(Tree.escaped($1.title.isEmpty ? "Chapter \($0 + 1)" : $1.title))</text></navLabel><content src=\"chapter\($0 + 1).xhtml\"/></navPoint>" }.joined() + "</navMap></ncx>"
        let css = "body{line-height:1.5;margin:0 5%}h1,h2,h3{line-height:1.2;margin:1.4em 0 .6em}p{margin:0 0 .7em}img{max-width:100%}blockquote{margin:0 0 .8em 1em;padding-left:.8em;border-left:2px solid #999}pre{white-space:pre-wrap;font-size:.85em}table{border-collapse:collapse}th,td{border:1px solid #bbb;padding:.3em .6em;text-align:left}\n"
        return MiniZip.write([
            MiniZip.Entry(name: "mimetype", data: Data("application/epub+zip".utf8), isStored: true),
            file("META-INF/container.xml", head + "<container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OEBPS/content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"),
            file("OEBPS/content.opf", opf), file("OEBPS/nav.xhtml", nav), file("OEBPS/toc.ncx", ncx), file("OEBPS/style.css", css)
        ] + chapters.enumerated().map { file("OEBPS/chapter\($0 + 1).xhtml", page($1.title.isEmpty ? title : $1.title, Prose(blocks: $1.blocks).htmlBody())) } + images.map { MiniZip.Entry(name: "OEBPS/" + $0.0, data: $0.2, isStored: true) })
    }

    /// FictionBook, the e-book format from Russia.
    init(fb2 data: Data) throws {
        guard String(decoding: data.prefix(4000), as: UTF8.self).contains("FictionBook") else { throw Tree.Trouble(words: "It isn't an e-book") }
        // Close enough to a web page to be read as one, once its own names are changed.
        var html = DataTable.text(data)
        for (from, to) in [("section", "div"), ("emphasis", "em"), ("strikethrough", "s"), ("empty-line", "br"), ("cite", "blockquote"), ("epigraph", "blockquote"), ("poem", "blockquote"), ("stanza", "p"), ("subtitle", "h3"), ("text-author", "p")] {
            html = html.replacingOccurrences(of: "<\(from)>", with: "<\(to)>").replacingOccurrences(of: "<\(from) ", with: "<\(to) ").replacingOccurrences(of: "</\(from)>", with: "</\(to)>").replacingOccurrences(of: "<\(from)/>", with: "<\(to)/>")
        }
        html = html.replacingOccurrences(of: "<v>", with: "").replacingOccurrences(of: "</v>", with: "<br/>").replacingOccurrences(of: "<title>", with: "<h2>").replacingOccurrences(of: "</title>", with: "</h2>")
        for part in ["description", "binary"] { while let start = html.range(of: "<\(part)"), let end = html.range(of: "</\(part)>", range: start.upperBound..<html.endIndex) { if part == "description", let name = html.range(of: "<book-title>", range: start.upperBound..<end.lowerBound), let stop = html.range(of: "</book-title>", range: name.upperBound..<end.lowerBound) { title = HTMLWords.decoded(String(html[name.upperBound..<stop.lowerBound])) }; html.removeSubrange(start.lowerBound..<end.upperBound) } }
        blocks = Prose(html: html).blocks
    }
}
