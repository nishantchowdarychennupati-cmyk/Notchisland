import AppKit
import NaturalLanguage
import PDFKit
#if canImport(Translation)
import Translation
#endif

/// A PDF in another language, with everything where it was: each paragraph is translated on this Mac and written back into its place.
enum PDFTranslator {
    static var isAvailable: Bool {
        #if canImport(Translation) && compiler(>=6.2)
        if #available(macOS 26.0, *) { return true }
        #endif
        return false
    }

    /// A paragraph on a page: its lines, how big they are, and their colour.
    private struct Part { var text: String; var box: CGRect; var size: CGFloat; var isBold: Bool; var colour: CGColor; var lines: [CGRect] }

    static func translate(_ url: URL, to target: String, result: URL, work: Work) throws {
        #if canImport(Translation) && compiler(>=6.2)
        guard #available(macOS 26.0, *) else { throw ConvertTrouble("Translating needs macOS 26") }
        let pdf = try PDFTools.open(url)
        var pages: [[Part]] = []
        for i in 0..<pdf.pageCount { try work.check(); pages.append(autoreleasepool { pdf.page(at: i).map(parts) ?? [] }) }
        let all = pages.flatMap { $0.map(\.text) }
        guard !all.isEmpty else { throw ConvertTrouble("There are no words in it. For a scan, make it searchable first") }
        let guess = NLLanguageRecognizer()
        guess.processString(all.joined(separator: "\n").prefix(6000).description)
        guard let source = guess.dominantLanguage else { throw ConvertTrouble("Its language can't be told") }
        guard source.rawValue.prefix(2) != target.prefix(2) else { throw ConvertTrouble("It's in \(Locale.current.localizedString(forLanguageCode: target) ?? "that language") already") }
        let from = Locale.Language(identifier: source.rawValue), to = Locale.Language(identifier: target)
        let answers: [Int: String] = try MovieTools.wait {
            let state = await LanguageAvailability().status(from: from, to: to)
            guard state != .unsupported else { throw ConvertTrouble("macOS can't translate this language") }
            guard state == .installed else { throw ConvertTrouble("Its languages aren't on this Mac yet: System Settings → General → Language & Region → Translation Languages") }
            let session = TranslationSession(installedSource: from, target: to)
            var made: [Int: String] = [:]
            // (Only what has words in it. Numbers, codes and addresses stay as they are.)
            let wanted = all.enumerated().filter { $0.element.contains { $0.isLetter } && $0.element.count > 1 && !$0.element.hasPrefix("http") }
            for start in stride(from: 0, to: wanted.count, by: 40) {
                try work.check()
                let batch = wanted[start..<min(start + 40, wanted.count)].map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: "\($0.offset)") }
                for answer in try await session.translations(from: batch) { if let id = answer.clientIdentifier.flatMap(Int.init) { made[id] = answer.targetText } }
                work.step(Double(start) / Double(max(wanted.count, 1)))
            }
            return made
        }
        var n = 0
        var words: [[(Part, String)]] = []
        for page in pages { words.append(page.compactMap { part in defer { n += 1 }; return answers[n].map { (part, $0) } }) }
        try PDFTools.redraw(url, to: result) { context, box, index, _ in
            for (part, text) in words[index] { write(text, part, in: context, page: box) }
        }
        #else
        throw ConvertTrouble("Translating needs macOS 26")
        #endif
    }

    private static func parts(_ page: PDFPage) -> [Part] {
        let frame = page.bounds(for: .cropBox)
        guard page.rotation % 360 == 0, let all = page.selection(for: frame) else { return [] }
        var out: [Part] = []
        for line in all.selectionsByLine() {
            guard let words = line.attributedString, !words.string.allSatisfy(\.isWhitespace) else { continue }
            let box = line.bounds(for: page).offsetBy(dx: -frame.minX, dy: -frame.minY), font = words.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, colour = (words.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)?.cgColor ?? .black
            let size = font?.pointSize ?? box.height * 0.8, isBold = font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } ?? false, text = words.string.trimmingCharacters(in: .whitespacesAndNewlines)
            // Goes on right under the last line, in the same letters: one paragraph.
            if let last = out.last, abs(last.size - size) < 0.8, last.isBold == isBold, abs(last.box.minX - box.minX) < size * 1.2, last.lines.last!.minY - box.minY < size * 1.75, last.lines.last!.minY > box.minY, last.lines.last!.width > box.width * 0.7 {
                out[out.count - 1].text += " " + text
                out[out.count - 1].box = last.box.union(box)
                out[out.count - 1].lines.append(box)
            } else { out.append(Part(text: text, box: box, size: size, isBold: isBold, colour: colour, lines: [box])) }
        }
        return out
    }

    /// Covers the old words and sets the new ones in their place, a little smaller when they need more room.
    private static func write(_ text: String, _ part: Part, in context: CGContext, page: CGRect) {
        context.setFillColor(.white)
        for line in part.lines { context.fill(line.insetBy(dx: -1, dy: -0.5)) }
        var size = part.size
        let room = CGRect(x: part.box.minX, y: part.box.minY - part.size * 0.35, width: min(max(part.box.width + 2, part.lines.count == 1 ? part.size * CGFloat(text.count) * 0.56 : 0), page.width - part.box.minX - 12), height: part.box.height + part.size * 0.5)
        while size > part.size * 0.5 {
            let look = NSMutableParagraphStyle()
            look.lineBreakMode = .byWordWrapping
            if part.lines.count > 1 { look.minimumLineHeight = part.box.height / CGFloat(part.lines.count) * size / part.size; look.maximumLineHeight = look.minimumLineHeight }
            let words = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: part.isBold ? .bold : .regular), .foregroundColor: NSColor(cgColor: part.colour) ?? .black, .paragraphStyle: look])
            let setter = CTFramesetterCreateWithAttributedString(words), frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: room, transform: nil), nil)
            if CTFrameGetVisibleStringRange(frame).length >= words.length || size <= part.size * 0.52 { context.textMatrix = .identity; CTFrameDraw(frame, context); return }
            size *= 0.94
        }
    }
}
