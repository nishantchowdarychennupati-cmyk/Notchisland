import Foundation

/// A line on a page: what it says, how big its letters are and where it is, in points from the top left.
struct PageLine {
    var spans: [Prose.Span]
    var size: Double
    var left: Double
    var right: Double
    var top: Double
    var bottom: Double
    var page: Int
    var pageWidth: Double
    var pageHeight: Double

    var text: String { Prose.plain(spans) }
}

extension Prose {
    /// Puts paragraphs, headings and lists together again from the lines of a page. A PDF only knows where letters go,
    /// so this reads it as you do: by gaps, sizes and indents.
    init(lines raw: [PageLine]) {
        // The size most of the letters have is the text's.
        var letters: [Double: Int] = [:]
        for line in raw { letters[(line.size * 2).rounded() / 2, default: 0] += line.text.count }
        let normal = letters.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? 11
        let lines = Self.withoutFurniture(raw)

        // How far apart lines of the same paragraph are.
        var gaps: [Double: Int] = [:]
        for (a, b) in zip(lines, lines.dropFirst()) where a.page == b.page && b.top > a.top && abs(a.size - b.size) < 1 { let gap = ((b.top - a.top) * 2).rounded() / 2; if gap < a.size * 2.6 { gaps[gap, default: 0] += 1 } }
        let step = gaps.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? normal * 1.3

        struct Part { var lines: [PageLine]; var mark: Mark? }
        var parts: [Part] = []
        for line in lines {
            let mark = Mark(line.text)
            guard let last = parts.last?.lines.last, mark == nil else { parts.append(Part(lines: [line], mark: mark)); continue }
            let open = parts[parts.count - 1], first = open.lines[0], sameSize = abs(last.size - line.size) < max(normal * 0.12, 0.8)
            let ends = ".!?:…”\"»。？！".contains(last.text.trimmingCharacters(in: .whitespaces).last ?? " ")
            let goesOn: Bool
            if last.page != line.page || line.top < last.top - 2 {
                // Over the page or into the next column: when the sentence isn't over yet.
                goesOn = sameSize && !ends && last.size < normal * 1.15 && line.text.first.map { $0.isLowercase || $0.isNumber || ",;)".contains($0) } == true
            } else {
                let gap = line.top - last.top, width = open.lines.map(\.right).max() ?? last.right
                // A short last line ends a paragraph, unless they're all short.
                let isShort = ends && last.right < width - normal * 5 && open.lines.count > 1
                let isSetIn = line.left > last.left + normal * 0.9 && open.mark == nil && open.lines.count > 1
                goesOn = sameSize && gap < step * 1.35 + 1 && gap >= 0 && !isShort && !isSetIn && line.left < first.right
            }
            if goesOn { parts[parts.count - 1].lines.append(line) } else { parts.append(Part(lines: [line], mark: nil)) }
        }

        var out: [Block] = [], bullets: [(isNumbered: Bool, start: Int, items: [[Block]])] = []
        func close() { out += bullets.map { .list(isNumbered: $0.isNumbered, start: $0.start, items: $0.items) }; bullets = [] }
        for part in parts {
            var spans = Self.joined(part.lines)
            guard !spans.isEmpty else { continue }
            if let mark = part.mark {
                spans = Self.dropping(mark.length, from: spans)
                if let last = bullets.last, last.isNumbered == mark.isNumbered, !mark.isNumbered || mark.number == last.start + last.items.count { bullets[bullets.count - 1].items.append([.paragraph(spans)]) } else { close(); bullets.append((mark.isNumbered, mark.number, [[.paragraph(spans)]])) }
                continue
            }
            close()
            let size = part.lines[0].size, words = Self.plain(spans), isBold = spans.allSatisfy { $0.style.contains(.bold) || $0.text.allSatisfy(\.isWhitespace) }
            let isShort = words.count < 140 && part.lines.count < 4 && !(words.last.map { ".,;".contains($0) } ?? false)
            if isShort, words.contains(where: \.isLetter), size > normal * 1.12 || (isBold && size > normal * 0.98 && part.lines.count == 1) {
                let level = size > normal * 1.7 ? 1 : size > normal * 1.3 ? 2 : 3
                out.append(.heading(level, spans.map { span in var span = span; span.style.remove(.bold); return span }))
            } else { out.append(.paragraph(spans)) }
        }
        close()
        blocks = out
    }

    /// What starts an item of a list.
    private struct Mark {
        let isNumbered: Bool, number: Int, length: Int
        init?(_ text: String) {
            let lead = text.prefix { $0 == " " }.count, s = text.dropFirst(lead)
            guard let first = s.first else { return nil }
            if "•◦▪‣·●○■–".contains(first), s.dropFirst().first == " " || s.dropFirst().first == "\t" || s.dropFirst().first?.isLetter == true { (isNumbered, number, length) = (false, 1, lead + 1 + s.dropFirst().prefix { $0 == " " || $0 == "\t" }.count); return }
            let digits = s.prefix { $0.isASCII && $0.isNumber }
            guard (1...2).contains(digits.count), let sign = s.dropFirst(digits.count).first, sign == "." || sign == ")", let gap = s.dropFirst(digits.count + 1).first, gap == " " || gap == "\t" else { return nil }
            (isNumbered, number, length) = (true, Int(digits) ?? 1, lead + digits.count + 1 + s.dropFirst(digits.count + 1).prefix { $0 == " " || $0 == "\t" }.count)
        }
    }

    /// Bullets that are only letters in the text, as slides have them, become real lists.
    mutating func gatherBullets() {
        var out: [Block] = []
        for block in blocks {
            guard case .paragraph(let spans) = block, let mark = Mark(spans.map(\.text).joined()), !mark.isNumbered else { out.append(block); continue }
            let item = [Block.paragraph(Self.dropping(mark.length, from: spans))]
            if case .list(isNumbered: false, let start, var items)? = out.last { items.append(item); out[out.count - 1] = .list(isNumbered: false, start: start, items: items) } else { out.append(.list(isNumbered: false, start: 1, items: [item])) }
        }
        blocks = out
    }

    private static func dropping(_ count: Int, from spans: [Span]) -> [Span] {
        var left = count, out: [Span] = []
        for span in spans { let n = min(left, span.text.count); left -= n; var span = span; span.text = String(span.text.dropFirst(n)); if !span.text.isEmpty { out.append(span) } }
        return tidy(out)
    }

    /// Lines as one text: a word cut by a hyphen is whole again.
    private static func joined(_ lines: [PageLine]) -> [Span] {
        var out: [Span] = []
        for line in lines {
            var spans = line.spans
            if let last = out.last {
                let before = last.text.last, next = line.text.first { !$0.isWhitespace }
                if before == "-" || before == "\u{AD}", last.text.dropLast().last?.isLetter == true, next?.isLowercase == true { out[out.count - 1].text.removeLast(); if let first = spans.first { spans[0].text = String(first.text.drop(while: \.isWhitespace)) } } else if before?.isWhitespace != true { out[out.count - 1].text += " " }
            }
            out += spans
        }
        // Runs of spaces are only there to line things up.
        for i in out.indices { while out[i].text.contains("  ") { out[i].text = out[i].text.replacingOccurrences(of: "  ", with: " ") } }
        return tidy(out)
    }

    /// Page numbers and what's repeated at the top or bottom of the pages aren't part of the text.
    private static func withoutFurniture(_ lines: [PageLine]) -> [PageLine] {
        let pages = Set(lines.map(\.page)).count
        func isEdge(_ line: PageLine) -> Bool { line.top < line.pageHeight * 0.075 || line.bottom > line.pageHeight * 0.925 }
        func bare(_ line: PageLine) -> String { String(line.text.filter { !$0.isNumber && !$0.isWhitespace }) }
        var seen: [String: Set<Int>] = [:]
        for line in lines where isEdge(line) { seen[bare(line), default: []].insert(line.page) }
        return lines.filter { line in
            guard isEdge(line), pages > 1 else { return true }
            let name = bare(line)
            return !(name.count < 3 && line.text.contains(where: \.isNumber)) && (seen[name]?.count ?? 0) <= max(pages / 3, 1)
        }
    }
}
