import Foundation

/// What can be said about a text by counting: how long it is, how hard to read, and what changed since the last one.
enum TextSense {
    struct Stats: Equatable {
        var words = 0, letters = 0, sentences = 0, lines = 0, syllables = 0

        /// At 230 words a minute.
        var readingSeconds: Int { Int((Double(words) / 230 * 60).rounded(.up)) }
        var readingTime: String { readingSeconds < 60 ? "\(readingSeconds) s" : readingSeconds < 3600 ? "\(Int((Double(readingSeconds) / 60).rounded())) min" : "\(readingSeconds / 3600) h \(readingSeconds / 60 % 60) min" }

        /// Flesch's reading ease, 0 (hard) to 100 (easy). Made for English.
        var ease: Double? {
            guard words >= 5, sentences > 0 else { return nil }
            return min(max(206.835 - 1.015 * Double(words) / Double(sentences) - 84.6 * Double(syllables) / Double(words), 0), 100)
        }
        /// The school year (US) it suits.
        var grade: Double? {
            guard words >= 5, sentences > 0 else { return nil }
            return max(0.39 * Double(words) / Double(sentences) + 11.8 * Double(syllables) / Double(words) - 15.59, 0)
        }
        var verdict: String? {
            ease.map { $0 >= 80 ? "Very easy" : $0 >= 65 ? "Easy" : $0 >= 50 ? "Fairly hard" : $0 >= 30 ? "Hard" : "Very hard" }
        }
        var short: String { "\(words) \(words == 1 ? "word" : "words") · \(letters) \(letters == 1 ? "character" : "characters") · \(readingTime) to read" }
    }

    static func stats(_ text: String) -> Stats {
        var stats = Stats()
        stats.letters = text.count
        stats.lines = text.isEmpty ? 0 : text.split(separator: "\n", omittingEmptySubsequences: false).count
        var pending = false
        for word in text.split(whereSeparator: \.isWhitespace) {
            if word.contains(where: { $0.isLetter || $0.isNumber }) { stats.words += 1; stats.syllables += syllables(String(word)); pending = true }
            let end = word.reversed().first { !"\"'”’)]".contains($0) }
            if let end, ".!?…。！？".contains(end), pending { stats.sentences += 1; pending = false }
        }
        if pending { stats.sentences += 1 }
        return stats
    }

    /// Groups of vowels, less a silent e.
    static func syllables(_ word: String) -> Int {
        let letters = word.lowercased().filter(\.isLetter)
        guard !letters.isEmpty else { return 1 }
        var count = 0, before = false
        for letter in letters { let vowel = "aeiouyäöüáéíóúàèìòùâêîôû".contains(letter); if vowel && !before { count += 1 }; before = vowel }
        if count > 1, letters.hasSuffix("e"), !(letters.hasSuffix("le") && letters.count > 2 && !"aeiouy".contains(letters.dropLast(2).last!)) { count -= 1 }
        if count > 1, letters.hasSuffix("ed"), !letters.hasSuffix("ted"), !letters.hasSuffix("ded") { count -= 1 }
        return max(count, 1)
    }

    // MARK: What changed

    struct Piece: Equatable {
        enum Kind { case same, gone, new }
        var kind: Kind
        var text: String
    }

    /// Word by word, or line by line where that would take too long.
    static func difference(from old: String, to new: String) -> [Piece] {
        let a = split(old), b = split(new)
        let (from, to) = a.count * b.count > 4_000_000 ? (old.linesKept, new.linesKept) : (a, b)
        guard from.count * to.count <= 25_000_000 else { return [Piece(kind: .gone, text: old), Piece(kind: .new, text: new)] }
        var start = 0
        while start < from.count, start < to.count, from[start] == to[start] { start += 1 }
        var end = 0
        while end < from.count - start, end < to.count - start, from[from.count - 1 - end] == to[to.count - 1 - end] { end += 1 }
        let x = Array(from[start..<(from.count - end)]), y = Array(to[start..<(to.count - end)])
        // How much the two still have in common from each place on.
        var table = [Int32](repeating: 0, count: (x.count + 1) * (y.count + 1))
        let wide = y.count + 1
        for i in stride(from: x.count - 1, through: 0, by: -1) {
            for j in stride(from: y.count - 1, through: 0, by: -1) {
                table[i * wide + j] = x[i] == y[j] ? table[(i + 1) * wide + j + 1] + 1 : max(table[(i + 1) * wide + j], table[i * wide + j + 1])
            }
        }
        var list: [Piece] = []
        func add(_ kind: Piece.Kind, _ text: String) {
            guard !text.isEmpty else { return }
            if list.last?.kind == kind { list[list.count - 1].text += text } else { list.append(Piece(kind: kind, text: text)) }
        }
        add(.same, from[..<start].joined())
        var i = 0, j = 0
        while i < x.count || j < y.count {
            if i < x.count, j < y.count, x[i] == y[j] { add(.same, x[i]); i += 1; j += 1 }
            else if i < x.count, j == y.count || table[(i + 1) * wide + j] >= table[i * wide + j + 1] { add(.gone, x[i]); i += 1 }
            else { add(.new, y[j]); j += 1 }
        }
        add(.same, from[(from.count - end)...].joined())
        return list
    }

    /// Words, and what's between them.
    private static func split(_ text: String) -> [String] {
        var list: [String] = [], word = ""
        for letter in text {
            if letter.isLetter || letter.isNumber { word.append(letter); continue }
            if !word.isEmpty { list.append(word); word = "" }
            list.append(String(letter))
        }
        if !word.isEmpty { list.append(word) }
        return list
    }
}

private extension String {
    var linesKept: [String] { split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { $0.offset == 0 ? String($0.element) : "\n" + $0.element } }
}
