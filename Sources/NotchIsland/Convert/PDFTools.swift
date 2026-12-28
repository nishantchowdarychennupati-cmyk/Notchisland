import AppKit
import PDFKit
import Quartz
import Vision

/// Everything the ring does with PDFs, with the frameworks Preview uses.
enum PDFTools {
    static func open(_ url: URL) throws -> PDFDocument {
        guard let pdf = PDFDocument(url: url) else { throw ConvertTrouble("The PDF can't be read") }
        guard !pdf.isLocked else { throw ConvertTrouble("It needs a password. Tools → Unlock makes a copy without one") }
        guard pdf.pageCount > 0 else { throw ConvertTrouble("The PDF is empty") }
        return pdf
    }

    private static func write(_ pdf: PDFDocument, to url: URL) throws {
        guard pdf.write(to: url) else { throw ConvertTrouble("The PDF can't be written") }
    }

    // MARK: Pages as pictures

    /// The page as you see it, turned and cropped.
    static func picture(of page: PDFPage, dpi: Double = 200, longSide: Int? = nil) -> CGImage? {
        let box = page.bounds(for: .cropBox), isTurned = page.rotation % 180 != 0, size = isTurned ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width > 0, size.height > 0 else { return nil }
        // (A poster at 200 dots per inch would fill the memory.)
        let scale = min(dpi / 72, Double(longSide ?? 12_000) / Double(max(size.width, size.height)))
        return PictureTools.draw(width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded()), alpha: false) { context, _ in
            context.scaleBy(x: scale, y: scale)
            page.draw(with: .cropBox, to: context)
        }
    }

    // MARK: Putting together and taking apart

    /// PDFs and pictures, one after the other. Each file gets a bookmark; the bookmarks it had go under it.
    static func merge(_ urls: [URL], to url: URL) throws {
        let result = PDFDocument(), outline = PDFOutline()
        // Pictures get pages as wide as the pages around them.
        let width = urls.lazy.compactMap { $0.pathExtension.lowercased() == "pdf" ? PDFDocument(url: $0)?.page(at: 0).map { $0.bounds(for: .cropBox).width } : nil }.first
        for source in urls {
            try autoreleasepool {
                let start = result.pageCount
                if source.pathExtension.lowercased() == "pdf" {
                    let pdf = try open(source)
                    for i in 0..<pdf.pageCount { if let page = pdf.page(at: i) { result.insert(page, at: result.pageCount) } }
                    guard let first = result.page(at: start) else { return }
                    let entry = bookmark(source.deletingPathExtension().lastPathComponent, first)
                    if let root = pdf.outlineRoot { copy(root, into: entry) { index in result.page(at: start + index) } from: { page in pdf.index(for: page) } }
                    outline.insertChild(entry, at: outline.numberOfChildren)
                } else {
                    guard let page = try page(of: source, width: width) else { return }
                    result.insert(page, at: result.pageCount)
                    if let first = result.page(at: start) { outline.insertChild(bookmark(source.deletingPathExtension().lastPathComponent, first), at: outline.numberOfChildren) }
                }
            }
        }
        guard result.pageCount > 0 else { throw ConvertTrouble("There's nothing to put together") }
        if urls.count > 1 { result.outlineRoot = outline }
        try write(result, to: url)
    }

    /// A page with a picture on it, about as big as a sheet of paper whatever its pixels.
    static func page(of picture: URL, width: CGFloat? = nil) throws -> PDFPage? {
        let image = try PictureTools.load(picture), size = CGSize(width: image.width, height: image.height)
        let scale = width.map { $0 / size.width } ?? min(1, 842 / max(size.width, size.height)), box = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        return PDFPage(image: NSImage(cgImage: PictureTools.isSeeThrough(image) ? PictureTools.flattened(image) : image, size: size), options: [.mediaBox: box, .compressionQuality: 0.88, .upscaleIfSmaller: true])
    }

    private static func bookmark(_ name: String, _ page: PDFPage) -> PDFOutline {
        let entry = PDFOutline()
        entry.label = name
        entry.destination = PDFDestination(page: page, at: CGPoint(x: kPDFDestinationUnspecifiedValue, y: kPDFDestinationUnspecifiedValue))
        return entry
    }

    private static func copy(_ old: PDFOutline, into new: PDFOutline, to page: (Int) -> PDFPage?, from index: (PDFPage) -> Int, _ depth: Int = 0) {
        guard depth < 12 else { return }
        for i in 0..<old.numberOfChildren {
            guard let child = old.child(at: i), let there = child.destination?.page, let here = page(index(there)) else { continue }
            let entry = bookmark(child.label ?? "", here)
            copy(child, into: entry, to: page, from: index, depth + 1)
            new.insertChild(entry, at: new.numberOfChildren)
        }
    }

    static func split(_ url: URL, into folder: URL) throws -> [URL] {
        let pdf = try open(url), digits = max(String(pdf.pageCount).count, 2), name = url.deletingPathExtension().lastPathComponent
        return try (0..<pdf.pageCount).compactMap { i in
            try autoreleasepool {
                guard let page = pdf.page(at: i)?.copy() as? PDFPage else { return nil }
                let single = PDFDocument(), file = folder.appendingPathComponent("\(name) \(String(format: "%0\(digits)d", i + 1)).pdf")
                single.insert(page, at: 0)
                try write(single, to: file)
                return file
            }
        }
    }

    static func turn(_ url: URL, by degrees: Int, to result: URL) throws {
        let pdf = try open(url)
        for i in 0..<pdf.pageCount { if let page = pdf.page(at: i) { page.rotation = (page.rotation + degrees + 360) % 360 } }
        try write(pdf, to: result)
    }

    // MARK: Drawn on

    /// Copies every page as it is and lets something be drawn on it. Links, forms and bookmarks come along.
    static func redraw(_ url: URL, _ opened: PDFDocument? = nil, to result: URL, _ paint: (CGContext, CGRect, Int, Int) -> Void) throws {
        let pdf = try opened ?? open(url), out = NSMutableData()
        guard let consumer = CGDataConsumer(data: out), let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw ConvertTrouble("The PDF can't be written") }
        for i in 0..<pdf.pageCount {
            try autoreleasepool {
                guard let page = pdf.page(at: i), let old = page.pageRef else { throw ConvertTrouble("Page \(i + 1) can't be read") }
                var box = old.getBoxRect(.mediaBox)
                context.beginPage(mediaBox: &box)
                context.saveGState()
                context.drawPDFPage(old)
                context.restoreGState()
                // Upright for the reader, however the page is turned in the file.
                let visible = page.bounds(for: .cropBox), turn = ((page.rotation % 360) + 360) % 360
                context.saveGState()
                switch turn {
                case 90: context.translateBy(x: visible.maxX, y: visible.minY); context.rotate(by: .pi / 2)
                case 180: context.translateBy(x: visible.maxX, y: visible.maxY); context.rotate(by: .pi)
                case 270: context.translateBy(x: visible.minX, y: visible.maxY); context.rotate(by: -.pi / 2)
                default: context.translateBy(x: visible.minX, y: visible.minY)
                }
                paint(context, CGRect(origin: .zero, size: turn % 180 == 0 ? visible.size : CGSize(width: visible.height, height: visible.width)), i, pdf.pageCount)
                context.restoreGState()
                context.endPage()
            }
        }
        context.closePDF()
        guard let new = PDFDocument(data: out as Data) else { throw ConvertTrouble("The PDF can't be written") }
        carryOver(from: pdf, to: new)
        try write(new, to: result)
    }

    private static func carryOver(from old: PDFDocument, to new: PDFDocument) {
        for i in 0..<min(old.pageCount, new.pageCount) {
            guard let before = old.page(at: i), let page = new.page(at: i) else { continue }
            page.setBounds(before.bounds(for: .cropBox), for: .cropBox)
            page.rotation = before.rotation
            for note in before.annotations {
                guard let copy = note.copy() as? PDFAnnotation else { continue }
                // A link to another page points into the old file.
                if let there = (note.action as? PDFActionGoTo)?.destination ?? note.destination, let target = there.page, let here = new.page(at: old.index(for: target)) {
                    copy.action = PDFActionGoTo(destination: PDFDestination(page: here, at: there.point))
                }
                page.addAnnotation(copy)
            }
        }
        if let root = old.outlineRoot, root.numberOfChildren > 0 {
            let outline = PDFOutline()
            copy(root, into: outline) { new.page(at: $0) } from: { old.index(for: $0) }
            new.outlineRoot = outline
        }
        new.documentAttributes = old.documentAttributes
    }

    static func number(_ url: URL, to result: URL) throws {
        try redraw(url, to: result) { context, box, index, _ in
            let size = max(min(box.width / 60, 11), 7)
            draw("\(index + 1)", size: size, color: NSColor(white: 0.25, alpha: 1), in: context) { width, _ in CGPoint(x: (box.width - width) / 2, y: max(box.height * 0.028, 14)) }
        }
    }

    static func stamp(_ url: URL, words: String, to result: URL) throws {
        try redraw(url, to: result) { context, box, _, _ in
            let diagonal = hypot(box.width, box.height), angle = atan2(box.height, box.width)
            // As long as three quarters of the way across.
            let probe = width(of: words, size: 100), size = min(diagonal * 0.72 / probe * 100, box.height / 5)
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: angle)
            draw(words, size: size, color: NSColor(white: 0.45, alpha: 0.2), isBold: true, in: context) { width, height in CGPoint(x: -width / 2, y: -height * 0.35) }
        }
    }

    private static func font(_ size: CGFloat, _ isBold: Bool) -> NSFont { .systemFont(ofSize: size, weight: isBold ? .bold : .medium) }
    private static func width(of words: String, size: CGFloat) -> CGFloat {
        CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font(size, true)])), nil, nil, nil))
    }
    private static func draw(_ words: String, size: CGFloat, color: NSColor, isBold: Bool = false, in context: CGContext, at place: (CGFloat, CGFloat) -> CGPoint) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font(size, isBold), .foregroundColor: color]))
        context.textMatrix = .identity
        context.textPosition = place(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), size)
        CTLineDraw(line, context)
    }

    /// Without "no printing" and "no copying". A password to open it can't be got around, and shouldn't be.
    /// A copy that anyone can open, print and copy from. If it needs a password, you're asked for it.
    static func unlock(_ url: URL, to result: URL, password: (Bool) -> String?) throws {
        guard let pdf = PDFDocument(url: url) else { throw ConvertTrouble("The PDF can't be read") }
        guard pdf.isEncrypted else { throw ConvertTrouble("Nothing is forbidden in it") }
        for attempt in 0..<3 where pdf.isLocked {
            guard let words = password(attempt > 0) else { throw CancellationError() }
            _ = pdf.unlock(withPassword: words)
        }
        guard !pdf.isLocked else { throw ConvertTrouble("That isn't the password") }
        try redraw(url, pdf, to: result) { _, _, _, _ in }
    }

    // MARK: Smaller

    /// Only the pictures inside get smaller; words and drawings stay sharp.
    static func squeeze(_ url: URL, level: String) throws -> Data {
        let (dpi, quality): (Int, Double) = ["squeeze.light": (200, 0.8), "squeeze.balanced": (150, 0.7), "squeeze.strong": (110, 0.55)][level] ?? (72, 0.4)
        let pdf = try open(url)
        let filter = QuartzFilter(properties: [
            "Name": "NotchIsland", "FilterType": 1, "Domains": ["Applications": true, "Printing": true],
            "FilterData": ["ColorSettings": ["ImageSettings": [
                "ImageCompression": "ImageJPEGCompress", "Compression Quality": quality,
                "ImageScaleSettings": ["ImageResolution": dpi, "ImageScaleFactor": 0, "ImageScaleInterpolate": 3, "ImageSizeMax": 0, "ImageSizeMin": 0]
            ]]]
        ])
        guard let filter else { throw ConvertTrouble("The PDF can't be made smaller") }
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("notch-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: place) }
        guard pdf.write(to: place, withOptions: [PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter]) else { throw ConvertTrouble("The PDF can't be made smaller") }
        return try Data(contentsOf: place)
    }

    // MARK: Pictures inside

    /// Photos come out exactly as they're stored, everything else as PNG. A logo that's on every page comes once.
    static func pictures(in url: URL, into folder: URL) throws -> [URL] {
        guard let pdf = CGPDFDocument(url as CFURL), pdf.isUnlocked else { throw ConvertTrouble("The PDF can't be read") }
        let name = url.deletingPathExtension().lastPathComponent
        var seen: Set<CGPDFStreamRef> = [], made: [URL] = []
        func look(_ resources: CGPDFDictionaryRef, _ depth: Int) {
            var objects: CGPDFDictionaryRef?
            guard depth < 6, CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return }
            CGPDFDictionaryApplyBlock(objects, { _, object, _ in
                var stream: CGPDFStreamRef?
                guard CGPDFObjectGetValue(object, .stream, &stream), let stream, seen.insert(stream).inserted, let info = CGPDFStreamGetDictionary(stream) else { return true }
                var kind: UnsafePointer<CChar>?
                guard CGPDFDictionaryGetName(info, "Subtype", &kind), let kind else { return true }
                if String(cString: kind) == "Form" {
                    var inner: CGPDFDictionaryRef?
                    if CGPDFDictionaryGetDictionary(info, "Resources", &inner), let inner { look(inner, depth + 1) }
                } else if String(cString: kind) == "Image", let (data, ending) = picture(stream, info) {
                    let file = folder.appendingPathComponent("\(name) \(String(format: "%02d", made.count + 1)).\(ending)")
                    if (try? data.write(to: file)) != nil { made.append(file) }
                }
                return true
            }, nil)
        }
        for i in 1...max(pdf.numberOfPages, 1) {
            autoreleasepool {
                var resources: CGPDFDictionaryRef?
                if let page = pdf.page(at: i)?.dictionary, CGPDFDictionaryGetDictionary(page, "Resources", &resources), let resources { look(resources, 0) }
            }
        }
        guard !made.isEmpty else { throw ConvertTrouble("There are no pictures in it") }
        return made
    }

    private static func picture(_ stream: CGPDFStreamRef, _ info: CGPDFDictionaryRef) -> (Data, String)? {
        var width: CGPDFInteger = 0, height: CGPDFInteger = 0, bits: CGPDFInteger = 8, isMask: CGPDFBoolean = 0
        CGPDFDictionaryGetInteger(info, "Width", &width)
        CGPDFDictionaryGetInteger(info, "Height", &height)
        CGPDFDictionaryGetBoolean(info, "ImageMask", &isMask)
        CGPDFDictionaryGetInteger(info, "BitsPerComponent", &bits)
        // (Lines and dots drawn as tiny pictures aren't pictures.)
        guard isMask == 0, width > 15, height > 15 else { return nil }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &format) as Data? else { return nil }
        if format == .jpegEncoded { return (data, "jpg") }
        if format == .JPEG2000 { return (data, "jp2") }
        var space: CGColorSpace?, table: Data?, object: CGPDFObjectRef?
        func named(_ name: String) -> CGColorSpace? { ["DeviceRGB": PictureTools.sRGB, "CalRGB": PictureTools.sRGB, "RGB": PictureTools.sRGB, "DeviceGray": CGColorSpaceCreateDeviceGray(), "CalGray": CGColorSpaceCreateDeviceGray(), "G": CGColorSpaceCreateDeviceGray(), "DeviceCMYK": CGColorSpaceCreateDeviceCMYK()][name] }
        func read(_ object: CGPDFObjectRef) -> CGColorSpace? {
            var name: UnsafePointer<CChar>?, list: CGPDFArrayRef?
            if CGPDFObjectGetValue(object, .name, &name), let name { return named(String(cString: name)) }
            guard CGPDFObjectGetValue(object, .array, &list), let list, CGPDFArrayGetName(list, 0, &name), let name else { return nil }
            switch String(cString: name) {
            case "ICCBased":
                var profile: CGPDFStreamRef?, parts: CGPDFInteger = 3
                guard CGPDFArrayGetStream(list, 1, &profile), let profile, let about = CGPDFStreamGetDictionary(profile) else { return nil }
                CGPDFDictionaryGetInteger(about, "N", &parts)
                var plain = CGPDFDataFormat.raw
                return CGPDFStreamCopyData(profile, &plain).flatMap { CGColorSpace(iccData: $0) } ?? named(parts == 1 ? "DeviceGray" : parts == 4 ? "DeviceCMYK" : "DeviceRGB")
            case "Indexed", "I":
                var base: CGPDFObjectRef?, last: CGPDFInteger = 255, words: CGPDFStringRef?, stream: CGPDFStreamRef?
                guard CGPDFArrayGetObject(list, 1, &base), let base, let under = read(base) else { return nil }
                CGPDFArrayGetInteger(list, 2, &last)
                if CGPDFArrayGetString(list, 3, &words), let words, let bytes = CGPDFStringGetBytePtr(words) { table = Data(bytes: bytes, count: CGPDFStringGetLength(words)) } else if CGPDFArrayGetStream(list, 3, &stream), let stream { var plain = CGPDFDataFormat.raw; table = CGPDFStreamCopyData(stream, &plain) as Data? }
                return table.flatMap { table in [UInt8](table).withUnsafeBufferPointer { $0.baseAddress.flatMap { CGColorSpace(indexedBaseSpace: under, last: last, colorTable: $0) } } }
            default: return named(String(cString: name))
            }
        }
        if CGPDFDictionaryGetObject(info, "ColorSpace", &object), let object { space = read(object) }
        guard let space, let provider = CGDataProvider(data: data as CFData) else { return nil }
        let row = (width * bits * space.numberOfComponents + 7) / 8
        guard data.count >= row * height, let image = CGImage(width: width, height: height, bitsPerComponent: bits, bitsPerPixel: bits * space.numberOfComponents, bytesPerRow: row, space: space, bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              let png = try? PictureTools.data(image, as: "png", quality: 1) else { return nil }
        return (png, "png")
    }

    // MARK: Reading scans

    struct Line { var text: String; var box: CGRect }

    /// The words in a picture, line by line from top to bottom, with where they are (0…1, from the bottom left).
    static func read(_ image: CGImage) throws -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { found in found.topCandidates(1).first.map { Line(text: $0.string, box: found.boundingBox) } }
    }

    /// Writes what was read over a picture or page, unseen: it can be searched, selected and copied then.
    private static func write(_ lines: [Line], in box: CGRect, _ context: CGContext) {
        for line in lines {
            let words = CTLineCreateWithAttributedString(NSAttributedString(string: line.text, attributes: [.font: NSFont(name: "Helvetica", size: 10) ?? .systemFont(ofSize: 10)]))
            var above: CGFloat = 0, below: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(words, &above, &below, nil)), place = CGRect(x: box.minX + line.box.minX * box.width, y: box.minY + line.box.minY * box.height, width: line.box.width * box.width, height: line.box.height * box.height)
            guard width > 0, place.width > 0, place.height > 0 else { continue }
            context.saveGState()
            context.setTextDrawingMode(.invisible)
            context.translateBy(x: place.minX, y: place.minY)
            context.scaleBy(x: place.width / width, y: place.height / (above + below))
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: 0, y: below)
            CTLineDraw(words, context)
            context.restoreGState()
        }
    }

    /// A scan whose words can be found. Pages that have words already stay as they are.
    static func searchable(_ url: URL, to result: URL, step: (Double) -> Void) throws {
        if url.pathExtension.lowercased() != "pdf" {
            let image = try PictureTools.load(url), lines = try read(image), scale = min(1, 842 / CGFloat(max(image.width, image.height)))
            guard !lines.isEmpty else { throw ConvertTrouble("No words were found in it") }
            var box = CGRect(x: 0, y: 0, width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            // (As a JPG inside: a photo kept without loss would be ten times as big.)
            let small = (try? PictureTools.data(image, as: "jpg", quality: 0.85)).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } ?? image
            guard let context = CGContext(result as CFURL, mediaBox: &box, nil) else { throw ConvertTrouble("The PDF can't be written") }
            context.beginPage(mediaBox: &box)
            context.draw(small, in: box)
            write(lines, in: box, context)
            context.endPage()
            context.closePDF()
            return
        }
        let pdf = try open(url)
        var found: [Int: [Line]] = [:]
        for i in 0..<pdf.pageCount {
            try autoreleasepool {
                guard let page = pdf.page(at: i), (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count < 12, let image = picture(of: page, dpi: 220, longSide: 4000) else { return }
                found[i] = try read(image)
            }
            step(Double(i + 1) / Double(pdf.pageCount))
        }
        guard found.values.contains(where: { !$0.isEmpty }) else { throw ConvertTrouble(found.isEmpty ? "Its words can be searched already" : "No words were found in it") }
        try redraw(url, to: result) { context, box, index, _ in if let lines = found[index] { write(lines, in: box, context) } }
    }

    // MARK: Words

    /// The text with its structure: paragraphs put together again from lines, headings by their size, scans read.
    static func prose(_ url: URL, step: (Double) -> Void) throws -> Prose {
        let pdf = try open(url)
        var lines: [PageLine] = []
        for i in 0..<pdf.pageCount {
            try autoreleasepool {
                guard let page = pdf.page(at: i) else { return }
                let box = page.bounds(for: .cropBox)
                if (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count >= 12, let all = page.selection(for: box) {
                    for line in all.selectionsByLine() {
                        guard let words = line.attributedString, !words.string.allSatisfy(\.isWhitespace) else { continue }
                        var spans: [Prose.Span] = [], sizes: [Double: Int] = [:]
                        words.enumerateAttributes(in: NSRange(location: 0, length: words.length)) { look, range, _ in
                            let font = look[.font] as? NSFont, traits = font.map { NSFontManager.shared.traits(of: $0) } ?? []
                            var style: Prose.Style = []
                            if traits.contains(.boldFontMask) { style.insert(.bold) }
                            if traits.contains(.italicFontMask) { style.insert(.italic) }
                            if traits.contains(.fixedPitchFontMask) { style.insert(.code) }
                            spans.append(Prose.Span(text: (words.string as NSString).substring(with: range).replacingOccurrences(of: "\n", with: ""), style: style, link: (look[.link] as? URL)?.absoluteString))
                            if let font { let half: CGFloat = (font.pointSize * 2).rounded(), size: CGFloat = half / 2; sizes[size, default: 0] += range.length }
                        }
                        let place = line.bounds(for: page)
                        lines.append(PageLine(spans: spans, size: sizes.max { $0.value < $1.value }?.key ?? Double(place.height * 0.8), left: Double(place.minX - box.minX), right: Double(place.maxX - box.minX), top: Double(box.maxY - place.maxY), bottom: Double(box.maxY - place.minY), page: i, pageWidth: Double(box.width), pageHeight: Double(box.height)))
                    }
                } else if let image = picture(of: page, dpi: 220, longSide: 4000) {
                    let turned = page.rotation % 180 != 0, width = Double(turned ? box.height : box.width), height = Double(turned ? box.width : box.height)
                    lines += try read(image).map { PageLine(read: $0, page: i, width: width, height: height) }
                }
            }
            step(Double(i + 1) / Double(pdf.pageCount))
        }
        guard !lines.isEmpty else { throw ConvertTrouble("There are no words in it") }
        var result = Prose(lines: lines)
        result.title = (pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return result
    }

    static func prose(ofPicture url: URL) throws -> Prose {
        let image = try PictureTools.load(url), scale = 842 / Double(max(image.width, image.height)), lines = try read(image)
        guard !lines.isEmpty else { throw ConvertTrouble("No words were found in it") }
        return Prose(lines: lines.map { PageLine(read: $0, page: 0, width: Double(image.width) * scale, height: Double(image.height) * scale) })
    }
}

extension PageLine {
    init(read line: PDFTools.Line, page: Int, width: Double, height: Double) {
        self.init(spans: [Prose.Span(text: line.text)], size: Double(line.box.height) * height * 0.78, left: Double(line.box.minX) * width, right: Double(line.box.maxX) * width, top: Double(1 - line.box.maxY) * height, bottom: Double(1 - line.box.minY) * height, page: page, pageWidth: width, pageHeight: height)
    }
}
