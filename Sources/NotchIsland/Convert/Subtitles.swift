import Foundation

/// Words with the moment they're said: a film's subtitles, a song's lyrics, or what was heard in a recording.
struct Subtitles: Equatable {
    struct Cue: Equatable {
        var start: Double
        var end: Double
        var text: String
    }

    var cues: [Cue]

    enum Format: String, CaseIterable, Identifiable {
        case srt, vtt, ass, lrc, sbv, ttml, txt, md
        var id: Self { self }
        var title: String { rawValue.uppercased() }
    }

    static let extensions: Set<String> = ["srt", "vtt", "ass", "ssa", "lrc", "sbv", "ttml", "dfxp", "smi", "sami"]

    // MARK: Reading

    init(cues: [Cue]) { self.cues = cues }

    /// Reads any of them; nil when there's nothing with a time in it.
    init?(_ raw: String, type: String) {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var found: [Cue]
        switch type.lowercased() {
        case "ass", "ssa": found = Self.ass(text)
        case "lrc": found = Self.lrc(text)
        case "sbv": found = Self.blocks(text) { Self.range($0, separator: ",") }
        case "ttml", "dfxp", "xml": found = Self.ttml(text)
        case "smi", "sami": found = Self.sami(text)
        default: found = Self.blocks(text) { Self.range($0, separator: "-->") }
        }
        found = found.filter { !$0.text.isEmpty && $0.end >= $0.start && $0.start.isFinite && $0.end.isFinite }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        guard !found.isEmpty else { return nil }
        cues = found
    }

    /// "1:02:03,450", "02:03.45", "3.5".
    static func seconds(_ raw: String) -> Double? {
        let parts = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        var total = 0.0
        for (i, part) in parts.enumerated() {
            guard let value = Double(part), value >= 0, i == parts.count - 1 || !part.contains(".") else { return nil }
            total = total * 60 + value
        }
        return total
    }

    private static func range(_ line: String, separator: String) -> (Double, Double)? {
        guard let middle = line.range(of: separator) else { return nil }
        // (VTT writes where on the screen behind the time.)
        let after = line[middle.upperBound...].trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
        guard let start = seconds(String(line[..<middle.lowerBound])), let end = seconds(after) else { return nil }
        return (start, end)
    }

    /// SRT, VTT and SBV: a line with the times, and the words until the next empty line.
    private static func blocks(_ text: String, times: (String) -> (Double, Double)?) -> [Cue] {
        var cues: [Cue] = [], open: Cue?, lines: [String] = []
        func close() {
            guard var cue = open else { return }
            cue.text = plain(lines.joined(separator: "\n"))
            cues.append(cue)
            (open, lines) = (nil, [])
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            if let (start, end) = times(line) {
                // The number above the time belongs to this one, not to the one before.
                if open != nil, let last = lines.last, Int(last.trimmingCharacters(in: .whitespaces)) != nil { lines.removeLast() }
                close()
                open = Cue(start: start, end: end, text: "")
            } else if line.trimmingCharacters(in: .whitespaces).isEmpty { close() } else if open != nil { lines.append(line) }
        }
        close()
        return cues
    }

    private static func ass(_ text: String) -> [Cue] {
        var order = ["layer", "start", "end", "style", "name", "marginl", "marginr", "marginv", "effect", "text"], inEvents = false, cues: [Cue] = []
        for line in text.split(separator: "\n").map(String.init) {
            if line.hasPrefix("[") { inEvents = line.lowercased().hasPrefix("[events]"); continue }
            guard inEvents else { continue }
            if line.hasPrefix("Format:") {
                order = line.dropFirst(7).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            } else if line.hasPrefix("Dialogue:"), let s = order.firstIndex(of: "start"), let e = order.firstIndex(of: "end"), let t = order.firstIndex(of: "text") {
                let fields = line.dropFirst(9).split(separator: ",", maxSplits: order.count - 1, omittingEmptySubsequences: false).map(String.init)
                guard fields.count == order.count, let start = seconds(fields[s]), let end = seconds(fields[e]) else { continue }
                let words = fields[t].replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression).replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\h", with: " ")
                cues.append(Cue(start: start, end: end, text: plain(words)))
            }
        }
        return cues
    }

    private static func lrc(_ text: String) -> [Cue] {
        var shift = 0.0, starts: [(Double, String)] = []
        for line in text.split(separator: "\n").map(String.init) {
            var rest = Substring(line.trimmingCharacters(in: .whitespaces)), times: [Double] = []
            while rest.hasPrefix("["), let end = rest.firstIndex(of: "]") {
                let tag = String(rest[rest.index(after: rest.startIndex)..<end])
                if let time = seconds(tag) { times.append(time) } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) { shift = -ms / 1000 }
                rest = rest[rest.index(after: end)...]
            }
            let words = plain(String(rest).replacingOccurrences(of: #"<\d+:\d+(\.\d+)?>"#, with: "", options: .regularExpression))
            starts += times.map { ($0, words) }
        }
        // Lines of the same moment belong together: the words and their translation, or one cue in two lines.
        let sorted = starts.enumerated().sorted { $0.element.0 != $1.element.0 ? $0.element.0 < $1.element.0 : $0.offset < $1.offset }.map(\.element)
        starts = []
        for line in sorted { if let last = starts.last, last.0 == line.0, !line.1.isEmpty, !last.1.isEmpty { starts[starts.count - 1].1 += "\n" + line.1 } else { starts.append(line) } }
        return starts.enumerated().map { i, line in
            Cue(start: max(line.0 + shift, 0), end: max((i + 1 < starts.count ? starts[i + 1].0 : line.0 + 5) + shift, 0), text: line.1)
        }
    }

    private static func ttml(_ text: String) -> [Cue] {
        func time(_ raw: String) -> Double? {
            if let value = seconds(raw) { return value }
            for (unit, scale) in [("ms", 0.001), ("s", 1.0), ("m", 60.0), ("h", 3600.0)] where raw.hasSuffix(unit) { return Double(raw.dropLast(unit.count)).map { $0 * scale } }
            // Hours, minutes, seconds and frames.
            let parts = raw.split(separator: ":").compactMap { Double($0) }
            return parts.count == 4 ? parts[0] * 3600 + parts[1] * 60 + parts[2] + parts[3] / 25 : nil
        }
        return matches(#"<p\b([^>]*)>(.*?)</p>"#, in: text).compactMap { part in
            func value(_ name: String) -> Double? { matches(name + #"\s*=\s*["']([^"']+)["']"#, in: part[1]).first.flatMap { time($0[1]) } }
            guard let start = value("begin"), let end = value("end") ?? value("dur").map({ start + $0 }) else { return nil }
            return Cue(start: start, end: end, text: plain(part[2].replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression).replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])))
        }
    }

    private static func sami(_ text: String) -> [Cue] {
        let parts = matches(#"<sync\s+start\s*=\s*["']?(\d+)["']?[^>]*>(.*?)(?=<sync|</body|$)"#, in: text)
        return parts.enumerated().compactMap { i, part in
            guard let start = Double(part[1]) else { return nil }
            let end = i + 1 < parts.count ? Double(parts[i + 1][1]) ?? start + 5000 : start + 5000
            return Cue(start: start / 1000, end: end / 1000, text: plain(part[2].replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])))
        }
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        guard let search = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return [] }
        let all = text as NSString
        return search.matches(in: text, range: NSRange(location: 0, length: all.length)).map { m in (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : all.substring(with: m.range(at: $0)) } }
    }

    /// Only the words: no tags, no codes for signs, no empty lines.
    static func plain(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: #"<[^>\n]*>"#, with: "", options: .regularExpression)
        for (code, sign) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lrm;", ""), ("&rlm;", ""), ("&amp;", "&")] { text = text.replacingOccurrences(of: code, with: sign) }
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: Writing

    static func clock(_ seconds: Double, _ mark: String = ".", digits: Int = 3, hours: Int = 2) -> String {
        let scale = digits == 2 ? 100 : 1000, all = Int((max(seconds, 0) * Double(scale)).rounded()), s = all / scale
        return String(format: "%0\(hours)d:%02d:%02d%@%0\(digits)d", s / 3600, s / 60 % 60, s % 60, mark, all % scale)
    }

    func text(as format: Format, title: String = "") -> String {
        func escaped(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        switch format {
        case .srt: return cues.enumerated().map { "\($0 + 1)\n\(Self.clock($1.start, ",")) --> \(Self.clock($1.end, ","))\n\($1.text)\n" }.joined(separator: "\n")
        case .vtt: return "WEBVTT\n\n" + cues.map { "\(Self.clock($0.start)) --> \(Self.clock($0.end))\n\(escaped($0.text))\n" }.joined(separator: "\n")
        case .sbv: return cues.map { "\(Self.clock($0.start, hours: 1)),\(Self.clock($0.end, hours: 1))\n\($0.text)\n" }.joined(separator: "\n")
        case .lrc:
            return (title.isEmpty ? "" : "[ti:\(title)]\n") + cues.map { cue in
                let c = Int((cue.start * 100).rounded())
                return String(format: "[%02d:%02d.%02d]", c / 6000, c / 100 % 60, c % 100) + cue.text.replacingOccurrences(of: "\n", with: " ")
            }.joined(separator: "\n") + "\n"
        case .ass:
            return """
            [Script Info]
            Title: \(title)
            ScriptType: v4.00+
            PlayResX: 1920
            PlayResY: 1080
            WrapStyle: 0

            [V4+ Styles]
            Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
            Style: Default,Helvetica Neue,64,&H00FFFFFF,&H000000FF,&H00000000,&H80000000,-1,0,0,0,100,100,0,0,1,3,1,2,80,80,60,1

            [Events]
            Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text

            """ + cues.map { "Dialogue: 0,\(Self.clock($0.start, digits: 2, hours: 1)),\(Self.clock($0.end, digits: 2, hours: 1)),Default,,0,0,0,,\($0.text.replacingOccurrences(of: "\n", with: "\\N"))\n" }.joined()
        case .ttml:
            return "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<tt xmlns=\"http://www.w3.org/ns/ttml\" xml:lang=\"\">\n  <body>\n    <div>\n"
                + cues.map { "      <p begin=\"\(Self.clock($0.start))\" end=\"\(Self.clock($0.end))\">\(escaped($0.text).replacingOccurrences(of: "\n", with: "<br/>"))</p>\n" }.joined() + "    </div>\n  </body>\n</tt>\n"
        case .txt: return paragraphs.map(\.text).joined(separator: "\n\n") + "\n"
        case .md: return (title.isEmpty ? "" : "# \(title)\n\n") + paragraphs.map { "**[\(Self.short($0.start))]** \($0.text)" }.joined(separator: "\n\n") + "\n"
        }
    }

    static func short(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Readable paragraphs: a new one after a pause, or after a sentence once there are a few.
    var paragraphs: [Cue] {
        var out: [Cue] = []
        for cue in cues {
            let words = cue.text.replacingOccurrences(of: "\n", with: " ")
            if var last = out.last, cue.start - last.end < 2, last.text.count < 420 || !".?!…。？！".contains(last.text.last ?? " ") {
                last.text += " " + words
                last.end = cue.end
                out[out.count - 1] = last
            } else { out.append(Cue(start: cue.start, end: cue.end, text: words)) }
        }
        return out
    }

    // MARK: From speech

    /// Heard words with their times, as subtitles someone can read: a sentence at a time, cut after a comma when it's
    /// long, never more than two lines and seven seconds.
    init(words: [(text: String, start: Double, end: Double)]) {
        var cues: [Cue] = [], line: [(text: String, start: Double, end: Double)] = []
        func close() {
            guard let first = line.first, let last = line.last else { return }
            cues.append(Cue(start: first.start, end: max(last.end, first.start + 0.7), text: Self.twoLines(line.map(\.text).joined(separator: " "))))
            line = []
        }
        for word in words where !word.text.trimmingCharacters(in: .whitespaces).isEmpty {
            if let last = line.last, let first = line.first {
                let length = line.reduce(0) { $0 + $1.text.count + 1 }
                if word.start - last.end > 1.2 || length + word.text.count > 80 || word.end - first.start > 7 { close() }
            }
            line.append(word)
            let length = line.reduce(0) { $0 + $1.text.count + 1 }
            if let mark = word.text.last, ".?!…。？！".contains(mark) || (",;:、".contains(mark) && length > 42) { close() }
        }
        close()
        // Stays a little longer when there's room: easier to read.
        for i in cues.indices { cues[i].end = min(cues[i].end + 0.4, i + 1 < cues.count ? max(cues[i + 1].start, cues[i].end) : cues[i].end + 0.4) }
        self.cues = cues
    }

    static func twoLines(_ text: String) -> String {
        guard text.count > 42 else { return text }
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1 else { return text }
        var best = 1, least = Int.max
        for i in 1..<words.count {
            let a = words[..<i].joined(separator: " ").count, b = words[i...].joined(separator: " ").count
            if abs(a - b) < least { (best, least) = (i, abs(a - b)) }
        }
        return words[..<best].joined(separator: " ") + "\n" + words[best...].joined(separator: " ")
    }
}
