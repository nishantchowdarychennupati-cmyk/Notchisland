import AppKit
import PDFKit
import WebKit

/// Documents of every kind, with what each Mac has: Quick Look draws Office files, `textutil` knows Word, RTF and
/// OpenDocument, and WebKit puts it all on pages.
enum DocumentTools {
    // MARK: Reading

    /// Any document as text with its structure.
    static func prose(_ url: URL) throws -> Prose {
        let ending = url.pathExtension.lowercased()
        func data() throws -> Data { try Data(contentsOf: url) }
        var text: Prose
        switch ending {
        case "md", "markdown": text = Prose(markdown: DataTable.text(try data()))
        case "html", "htm", "xhtml": text = Prose(html: DataTable.text(try data()))
        case "docx", "docm", "dotx": return try checked(Prose(docx: try data()))
        case "epub": return try checked(Prose(epub: try data()))
        case "fb2": return try checked(Prose(fb2: try data()))
        case "txt", "text", "log": return try checked(Prose(plain: DataTable.text(try data())))
        case "pptx", "ppt", "pptm", "ppsx", "pps", "potx", "pot":
            text = Prose(html: DataTable.text(try Data(contentsOf: try quickLook(url))))
            text.gatherBullets()
            return try checked(text)
        default:
            let folder = try temporaryFolder(), page = folder.appendingPathComponent("page.html")
            defer { try? FileManager.default.removeItem(at: folder) }
            guard Shell.run("/usr/bin/textutil", ["-convert", "html", url.path, "-output", page.path]) else { throw ConvertTrouble("The document can't be read") }
            text = Prose(html: DataTable.text(try Data(contentsOf: page)))
        }
        // Pictures that lie beside the page. Nothing from elsewhere: a page could point at any file.
        let home = url.deletingLastPathComponent().standardizedFileURL.path + "/"
        var found: [String: Data] = [:]
        text.renamePictures { source in
            if found[source] != nil { return source }
            if source.hasPrefix("data:"), let comma = source.firstIndex(of: ","), let data = Data(base64Encoded: String(source[source.index(after: comma)...]), options: .ignoreUnknownCharacters) { let name = "picture\(found.count + 1)"; found[name] = data; return name }
            guard !source.contains("://"), let path = source.removingPercentEncoding, case let file = url.deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL, file.path.hasPrefix(home),
                  FileKind(file) == .photo, let data = try? Data(contentsOf: file) else { return nil }
            found[source] = data
            return source
        }
        text.pictures = found
        return try checked(text)
    }

    private static func checked(_ text: Prose) throws -> Prose {
        guard !text.blocks.isEmpty else { throw ConvertTrouble("There are no words in it") }
        return text
    }

    static func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Writing

    static func write(_ text: Prose, as format: String, name: String, to url: URL) throws {
        switch format {
        case "txt": try text.text().write(to: url, atomically: true, encoding: .utf8)
        case "html": try text.html(name: name).write(to: url, atomically: true, encoding: .utf8)
        case "epub": try text.epub(name: name, language: Locale.current.language.languageCode?.identifier ?? "en").write(to: url)
        case "docx": try text.docx(name: name, size: pixels).write(to: url)
        case "md":
            var text = text
            // The pictures go into a folder beside it.
            if !text.pictures.isEmpty {
                let folder = url.deletingPathExtension().lastPathComponent + " pictures", home = url.deletingLastPathComponent().appendingPathComponent(folder)
                try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
                var names: [String: String] = [:]
                for (i, picture) in text.pictures.sorted(by: { $0.key < $1.key }).enumerated() {
                    let file = "\(i + 1)." + Prose.mediaType(picture.key, picture.value).components(separatedBy: "/")[1].replacingOccurrences(of: "jpeg", with: "jpg").replacingOccurrences(of: "+xml", with: "")
                    try picture.value.write(to: home.appendingPathComponent(file))
                    names[picture.key] = folder + "/" + file
                }
                text.renamePictures { names[$0] }
            }
            try text.markdown().write(to: url, atomically: true, encoding: .utf8)
        case "rtf", "odt":
            let folder = try temporaryFolder(), page = folder.appendingPathComponent("page.html")
            defer { try? FileManager.default.removeItem(at: folder) }
            try text.html(name: name).write(to: page, atomically: true, encoding: .utf8)
            guard Shell.run("/usr/bin/textutil", ["-convert", format, page.path, "-output", url.path]) else { throw ConvertTrouble("The document can't be written") }
        default: throw ConvertTrouble("It can't become \(format.uppercased())")
        }
    }

    private static func pixels(_ data: Data) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (width, height)
    }

    /// Word, RTF and OpenDocument among themselves: fonts and colours come along.
    static func convert(_ url: URL, to format: String, result: URL) throws {
        let rich: Set<String> = ["doc", "docx", "rtf", "rtfd", "odt", "wordml", "webarchive"]
        if rich.contains(url.pathExtension.lowercased()), ["rtf", "odt", "docx"].contains(format) {
            guard Shell.run("/usr/bin/textutil", ["-convert", format, url.path, "-output", result.path]) else { throw ConvertTrouble("The document can't be converted") }
        } else { try write(try prose(url), as: format, name: url.deletingPathExtension().lastPathComponent, to: result) }
    }

    // MARK: On pages

    static let paper: CGSize = Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)

    static func pdf(_ url: URL, to result: URL) throws {
        let ending = url.pathExtension.lowercased(), isOffice = ["docx", "docm", "dotx", "doc", "dot", "pptx", "ppt", "pptm", "ppsx", "pps", "potx", "pot", "odt", "rtf"].contains(ending)
        // LibreOffice lays them out best, for those who have it.
        if isOffice, let office = Shell.libreOffice, (try? libreOffice(office, url, to: result)) != nil { return }
        switch ending {
        case "pptx", "ppt", "pptm", "ppsx", "pps", "potx", "pot": try PagePrinter.slides(try officePage(url), to: result)
        case "docx", "docm", "dotx", "doc", "dot": try PagePrinter.print(try officePage(url), as: .word, paper: paper, to: result)
        case "html", "htm", "xhtml": try PagePrinter.print(url, as: .page, paper: paper, to: result)
        case "rtf", "rtfd", "odt", "webarchive", "wordml":
            let folder = try temporaryFolder(), page = folder.appendingPathComponent("page.html")
            defer { try? FileManager.default.removeItem(at: folder) }
            guard Shell.run("/usr/bin/textutil", ["-convert", "html", url.path, "-output", page.path]) else { throw ConvertTrouble("The document can't be read") }
            try PagePrinter.print(page, as: .page, paper: paper, to: result)
        default: try pdf(try prose(url).html(name: url.deletingPathExtension().lastPathComponent), to: result)
        }
    }

    /// A page that only exists as words.
    static func pdf(_ html: String, isWide: Bool = false, to result: URL) throws {
        let folder = try temporaryFolder(), page = folder.appendingPathComponent("page.html")
        defer { try? FileManager.default.removeItem(at: folder) }
        try html.write(to: page, atomically: true, encoding: .utf8)
        try PagePrinter.print(page, as: .page, paper: isWide ? CGSize(width: paper.height, height: paper.width) : paper, to: result)
    }

    /// Tables as a PDF, wide ones on their side.
    static func pdf(_ tables: [DataTable], to result: URL) throws {
        let widest = tables.map(\.columns.count).max() ?? 1, size = widest > 14 ? 6.5 : widest > 9 ? 8 : 9.5
        // (In small steps: long sums of texts are more than some versions of the compiler can take.)
        func shown(_ cell: Tree) -> String { if case .number(let n) = cell { return "<td class=\"n\">\(n)</td>" } else { return "<td>\(Tree.escaped(cell.plain))</td>" } }
        func page(_ table: DataTable) -> String {
            let title: String = tables.count > 1 ? "<h2>\(Tree.escaped(table.name))</h2>" : ""
            let head: String = table.columns.map { "<th>\(Tree.escaped($0))</th>" }.joined()
            let rows: String = table.rows.map { (row: [Tree]) -> String in "<tr>\(row.map(shown).joined())</tr>" }.joined()
            return "\(title)<table><thead><tr>\(head)</tr></thead><tbody>\(rows)</tbody></table>"
        }
        let body: String = tables.map(page).joined(separator: "\n")
        try pdf("<!doctype html><html><head><meta charset=\"utf-8\"><style>\(Prose.look)body{font-size:\(size)pt!important}td.n{text-align:right;font-variant-numeric:tabular-nums}h2{margin-top:1.4em}</style></head><body>\(body)</body></html>", isWide: widest > 6, to: result)
    }

    private static func libreOffice(_ office: URL, _ url: URL, to result: URL) throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // (With a profile of its own: the one you use may be open.)
        guard Shell.run(office.path, ["-env:UserInstallation=file://\(folder.path)/profile", "--headless", "--convert-to", "pdf", "--outdir", folder.path, url.path], limit: 150) else { throw ConvertTrouble("LibreOffice couldn't read it") }
        try FileManager.default.moveItem(at: folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".pdf"), to: result)
    }

    /// The web page Quick Look makes of an Office file, in a folder of its own.
    static func quickLook(_ url: URL) throws -> URL {
        let folder = try temporaryFolder()
        cleanUp(folder)
        guard Shell.run("/usr/bin/qlmanage", ["-p", "-o", folder.path, url.path], limit: 90) else { throw ConvertTrouble("The document can't be read") }
        let page = folder.appendingPathComponent(url.lastPathComponent + ".qlpreview").appendingPathComponent("Preview.html")
        guard FileManager.default.fileExists(atPath: page.path) else { throw ConvertTrouble("The document can't be read") }
        return page
    }

    /// The same, made to look the way Office shows it.
    private static func officePage(_ url: URL) throws -> URL {
        let page = try quickLook(url), fonts = Set(CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])
        if let html = try? String(contentsOf: page, encoding: .utf8) {
            try? OfficePage.mended(html, font: (try? Data(contentsOf: url)).flatMap(OfficePage.font), isInstalled: fonts.contains).write(to: page, atomically: true, encoding: .utf8)
        }
        return page
    }

    /// Removed once whoever asked for it is long done.
    private static func cleanUp(_ folder: URL) { DispatchQueue.global().asyncAfter(deadline: .now() + 900) { try? FileManager.default.removeItem(at: folder) } }

    /// The sheets of an old Excel file (.xls), as Quick Look sees them.
    static func oldSheets(_ url: URL) throws -> [DataTable] {
        let page = try quickLook(url), pages = ((try? FileManager.default.contentsOfDirectory(at: page.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []).filter { ["html", "htm"].contains($0.pathExtension.lowercased()) }
        let tables = pages.sorted { $0.lastPathComponent < $1.lastPathComponent }.flatMap { page -> [DataTable] in
            Prose(html: DataTable.text((try? Data(contentsOf: page)) ?? Data())).blocks.compactMap { block in
                guard case .table(let rows, _) = block else { return nil }
                return DataTable(name: "Sheet", cells: rows.map { $0.map { DataTable.cell(Prose.plain($0)) } })
            }
        }
        guard !tables.isEmpty else { throw ConvertTrouble("There's nothing in it") }
        return tables.enumerated().map { i, table in var table = table; table.name = tables.count > 1 ? "Sheet \(i + 1)" : url.deletingPathExtension().lastPathComponent; return table }
    }
}

/// Tools that come with macOS, or that you've installed.
enum Shell {
    /// Runs one and waits, at most `limit` seconds. Never on the main queue.
    @discardableResult
    static func run(_ path: String, _ arguments: [String], in folder: URL? = nil, limit: TimeInterval = 600, isCancelled: () -> Bool = { false }, says: ((String) -> Void)? = nil) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.currentDirectoryURL = folder ?? FileManager.default.temporaryDirectory
        // (Without the hidden twins macOS adds to files in archives.)
        process.environment = ProcessInfo.processInfo.environment.merging(["COPYFILE_DISABLE": "1", "LC_ALL": "en_US.UTF-8"]) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        var pipe: Pipe?
        if let says {
            let p = Pipe()
            p.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil } else { says(String(decoding: data, as: UTF8.self)) }
            }
            process.standardError = p
            pipe = p
        } else { process.standardError = FileHandle.nullDevice }
        let ended = DispatchSemaphore(value: 0), start = Date()
        process.terminationHandler = { _ in ended.signal() }
        guard (try? process.run()) != nil else { return false }
        while ended.wait(timeout: .now() + 0.2) == .timedOut {
            if isCancelled() || Date().timeIntervalSince(start) > limit { process.terminate(); _ = ended.wait(timeout: .now() + 3); pipe?.fileHandleForReading.readabilityHandler = nil; return false }
        }
        return process.terminationStatus == 0
    }

    private static func first(_ paths: [String]) -> URL? { paths.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) } }
    static var ffmpeg: URL? { first(["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg", NSHomeDirectory() + "/bin/ffmpeg", NSHomeDirectory() + "/.local/bin/ffmpeg"]) }
    static var libreOffice: URL? { first(["/Applications/LibreOffice.app/Contents/MacOS/soffice", NSHomeDirectory() + "/Applications/LibreOffice.app/Contents/MacOS/soffice"]) }
}

/// Puts web pages on paper, unseen. WebKit only works on the main queue, so whoever asks waits on their own.
final class PagePrinter: NSObject, WKNavigationDelegate {
    enum Kind { case page, word }

    private let web: WKWebView
    private let window: NSWindow
    private var done: ((Error?) -> Void)?
    private var loaded: (() -> Void)?

    private init(width: CGFloat, height: CGFloat) {
        let setup = WKWebViewConfiguration()
        // What's printed are words and pictures. Scripts in them don't run, and nothing is kept.
        setup.defaultWebpagePreferences.allowsContentJavaScript = false
        setup.websiteDataStore = .nonPersistent()
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: height), configuration: setup)
        window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: width, height: height), styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.contentView = web
        web.navigationDelegate = self
    }

    private static func wait(_ work: @escaping (@escaping (Error?) -> Void) -> Void) throws {
        precondition(!Thread.isMainThread)
        let ended = DispatchSemaphore(value: 0)
        var trouble: Error?, isOver = false
        DispatchQueue.main.async {
            work { error in
                guard !isOver else { return }
                isOver = true
                trouble = error
                ended.signal()
            }
        }
        guard ended.wait(timeout: .now() + 120) == .success else { throw ConvertTrouble("It took too long") }
        if let trouble { throw trouble }
    }

    private func load(_ page: URL, then next: @escaping () -> Void) {
        loaded = next
        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // (Letters and pictures need a moment to be in place.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.loaded?(); self?.loaded = nil }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { done?(ConvertTrouble("The page can't be read")) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { done?(ConvertTrouble("The page can't be read")) }
    /// Only the page itself: nothing it links to.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) { decisionHandler(action.request.url?.isFileURL == true || action.request.url?.scheme == "about" ? .allow : .cancel) }

    // MARK: Pages

    /// Where a page may end: under a line, never through one, and not right after a heading. Measured in the page itself.
    private static let measure = """
    (function(kind){
      var b=document.body, room=[54,54,54,54], width=null;
      if(kind==='word'){
        var d=b.querySelector('body > div'); if(d){ var c=getComputedStyle(d); room=[c.paddingTop,c.paddingRight,c.paddingBottom,c.paddingLeft].map(parseFloat);
          d.style.cssText+=';padding:0!important;min-height:0!important;margin:0!important;overflow:visible!important;box-shadow:none!important'; }
        b.style.cssText+=';margin:0!important;padding:0!important;background:#fff!important';
      }
      return room;
    })
    """
    private static let boxes = """
    (function(){
      var out=[], top=window.scrollY, w=document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT|NodeFilter.SHOW_ELEMENT), n, r=document.createRange();
      while(n=w.nextNode()){
        if(n.nodeType===3){ if(!n.data.trim()) continue; r.selectNodeContents(n); var head=n.parentElement.closest('h1,h2,h3,h4,h5,h6')?1:0; for(var q of r.getClientRects()) if(q.height>0) out.push([q.top+top,q.bottom+top,head]); }
        else if(/^(IMG|TR|SVG|CANVAS|HR)$/i.test(n.tagName)){ var q=n.getBoundingClientRect(); if(q.height>0) out.push([q.top+top,q.bottom+top,0]); }
        else { var s=getComputedStyle(n); if(s.breakBefore==='page'||s.pageBreakBefore==='always'){ var q=n.getBoundingClientRect(); out.push([q.top+top,q.top+top,2]); } }
      }
      return [Math.max(document.documentElement.scrollHeight, document.body.scrollHeight), out];
    })()
    """

    static func print(_ page: URL, as kind: Kind, paper: CGSize, to result: URL) throws {
        var pages: [Data] = [], sheet = paper, room: [CGFloat] = [54, 54, 54, 54]
        try wait { done in
            // Office files say how wide their paper is.
            let printer = PagePrinter(width: paper.width - 108, height: paper.height - 108)
            printer.done = { error in printer.window.close(); printer.done = nil; done(error) }
            printer.load(page) {
                printer.web.evaluateJavaScript(measure + "('\(kind == .word ? "word" : "page")')") { value, _ in
                    if let all = value as? [Double], all.count == 4, kind == .word { room = all.map { min(max(CGFloat($0), 24), 160) } }
                    let width = paper.width - room[1] - room[3], height = sheet.height - room[0] - room[2]
                    printer.window.setContentSize(CGSize(width: width, height: height))
                    printer.web.frame = CGRect(x: 0, y: 0, width: width, height: height)
                    printer.web.evaluateJavaScript("document.documentElement.style.cssText+=';margin:0;padding:0';document.body.style.cssText+=';max-width:none!important;margin:0!important;padding:0!important';0") { _, _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            printer.web.evaluateJavaScript(boxes) { value, _ in
                                guard let all = value as? [Any], all.count == 2, let total = (all[0] as? NSNumber)?.doubleValue, let raw = all[1] as? [[NSNumber]] else { return printer.done!(ConvertTrouble("The page can't be measured")) }
                                let cuts = PageBreaks.find(boxes: raw.map { ($0[0].doubleValue, $0[1].doubleValue, $0[2].intValue) }, total: total, height: Double(height))
                                func next(_ i: Int) {
                                    guard i + 1 < cuts.count else { return printer.done!(nil) }
                                    let setup = WKPDFConfiguration()
                                    setup.rect = CGRect(x: 0, y: cuts[i], width: Double(width), height: cuts[i + 1] - cuts[i])
                                    printer.web.createPDF(configuration: setup) { answer in
                                        switch answer {
                                        case .success(let data): pages.append(data); next(i + 1)
                                        case .failure: printer.done!(ConvertTrouble("The page can't be printed"))
                                        }
                                    }
                                }
                                next(0)
                            }
                        }
                    }
                }
            }
        }
        sheet = paper
        try assemble(pages, sheet: sheet, room: room, to: result)
    }

    /// Every strip on a sheet of its own, with room around it.
    private static func assemble(_ strips: [Data], sheet: CGSize, room: [CGFloat], to result: URL) throws {
        var box = CGRect(origin: .zero, size: sheet)
        guard !strips.isEmpty, let context = CGContext(result as CFURL, mediaBox: &box, nil) else { throw ConvertTrouble("The PDF can't be written") }
        for strip in strips {
            guard let provider = CGDataProvider(data: strip as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { continue }
            let size = page.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &box)
            context.translateBy(x: room[3] - size.minX, y: sheet.height - room[0] - size.height - size.minY)
            context.clip(to: size)
            context.drawPDFPage(page)
            context.endPage()
        }
        context.closePDF()
    }

    // MARK: Slides

    /// Every slide a page of just its size.
    static func slides(_ page: URL, to result: URL) throws {
        var pages: [Data] = []
        try wait { done in
            let printer = PagePrinter(width: 1000, height: 800)
            printer.done = { error in printer.window.close(); printer.done = nil; done(error) }
            printer.load(page) {
                printer.web.evaluateJavaScript("document.body.style.cssText+=';margin:0!important;background:#fff!important';document.querySelectorAll('div.loading-slide').forEach(e=>e.remove());var a=[...document.querySelectorAll('div.slide')];a.forEach(e=>{e.style.cssText+=';box-shadow:none!important;-webkit-box-shadow:none!important;margin:0!important'});a.map(e=>{var q=e.getBoundingClientRect();return [q.left+scrollX,q.top+scrollY,q.width,q.height]})") { value, _ in
                    guard let boxes = value as? [[NSNumber]], !boxes.isEmpty else { return printer.done!(ConvertTrouble("There are no slides in it")) }
                    func next(_ i: Int) {
                        guard i < boxes.count else { return printer.done!(nil) }
                        let b = boxes[i].map(\.doubleValue), setup = WKPDFConfiguration()
                        setup.rect = CGRect(x: b[0], y: b[1], width: b[2], height: b[3])
                        printer.web.createPDF(configuration: setup) { answer in
                            switch answer {
                            case .success(let data): pages.append(data); next(i + 1)
                            case .failure: printer.done!(ConvertTrouble("The slides can't be printed"))
                            }
                        }
                    }
                    next(0)
                }
            }
        }
        let whole = PDFDocument()
        for data in pages { if let page = PDFDocument(data: data)?.page(at: 0) { whole.insert(page, at: whole.pageCount) } }
        guard whole.pageCount > 0, whole.write(to: result) else { throw ConvertTrouble("The PDF can't be written") }
    }
}

/// Where one page ends and the next begins.
enum PageBreaks {
    /// `boxes`: top, bottom and what it is (1 a heading, 2 "a new page starts here"). Gives the edges, from 0 to the end.
    static func find(boxes: [(Double, Double, Int)], total: Double, height: Double) -> [Double] {
        let lines = boxes.filter { $0.2 != 2 }.sorted { $0.0 < $1.0 }, forced = boxes.filter { $0.2 == 2 }.map(\.0).sorted()
        // What's after the last line is empty.
        let end = min(total, max((lines.map(\.1).max() ?? total) + 2, 1))
        var cuts = [0.0]
        while let start = cuts.last, start < end - 1, cuts.count < 5000 {
            if let stop = forced.first(where: { $0 > start + 4 && $0 < min(start + height, end) }) { cuts.append(stop); continue }
            guard start + height < end else { cuts.append(end); break }
            var cut = start + height
            // Up, until it goes through nothing and no heading is left alone at the bottom.
            while true {
                if let through = lines.last(where: { $0.0 < cut - 0.5 && $0.1 > cut + 0.5 && $0.1 - $0.0 < height * 0.9 }) { cut = through.0; continue }
                if let last = lines.last(where: { $0.1 <= cut + 0.5 && $0.0 > start }), last.2 == 1 { cut = last.0; continue }
                break
            }
            if cut < start + height * 0.25 { cut = start + height }
            cuts.append(cut)
        }
        return cuts
    }
}
