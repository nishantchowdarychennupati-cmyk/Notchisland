import Foundation

/// Finds your place in a script from the words you've just said, so the teleprompter keeps your pace.
/// Forgives misheard words, skipped words, and going back over a sentence.
struct ScriptFollower {
    struct Word: Equatable {
        let text: String
        /// Where it starts in the script, in UTF-16 units (what text layout works with).
        let location: Int
    }

    let words: [Word]
    /// The next word you're expected to say.
    private(set) var next = 0

    init(script: String) {
        words = Self.split(script)
    }

    private static func split(_ text: String) -> [Word] {
        var list: [Word] = [], word = "", start = 0, place = 0
        for c in text {
            if c.isLetter || c.isNumber || ((c == "'" || c == "’") && !word.isEmpty) {
                if word.isEmpty { start = place }
                word.append(c)
            } else if !word.isEmpty {
                list.append(Word(text: fold(word), location: start))
                word = ""
            }
            place += c.utf16.count
        }
        if !word.isEmpty { list.append(Word(text: fold(word), location: start)) }
        return list
    }

    mutating func reset(to index: Int = 0) { next = min(max(index, 0), words.count) }

    /// Moves to the word at (or just after) a place in the script, when it's scrolled by hand.
    mutating func jump(toLocation location: Int) { next = words.firstIndex { $0.location >= location } ?? words.count }

    /// Call with everything heard so far. Returns true if your place in the script moved.
    @discardableResult
    mutating func hear(_ transcript: String) -> Bool {
        let tail = Self.split(transcript).suffix(7).map(\.text)
        guard let last = tail.last, !words.isEmpty else { return false }

        // Look a little behind and a sentence or two ahead for the spot where the last few words fit best.
        let low = max(next - 8, 0), high = min(next + 34, words.count - 1)
        guard low <= high else { return false }
        var best = (score: 0.0, end: -1)
        for end in low...high where Self.alike(words[end].text, last) {
            var score = 0.0, i = end, misses = 0
            for heard in tail.reversed() {
                guard i >= 0 else { break }
                if Self.alike(words[i].text, heard) {
                    // Longer words say more about where you are than "the" and "a".
                    score += heard.count > 3 ? 1.4 : 0.8
                    i -= 1
                } else if i > 0, Self.alike(words[i - 1].text, heard) {
                    // One script word skipped.
                    score += 0.7
                    i -= 2
                } else {
                    misses += 1
                    if misses > 2 { break }
                }
            }
            // Prefer carrying on from where you were.
            let distance = Double(end - next)
            score -= distance >= 0 ? distance * 0.035 : -distance * 0.09
            if score > best.score { best = (score, end) }
        }
        // One word is enough for the very next one; a jump needs more evidence.
        let expected = best.end >= next && best.end <= next + 2
        guard best.end >= 0, best.score >= (expected ? 0.6 : 2.4), best.end + 1 != next else { return false }
        next = best.end + 1
        return true
    }

    private static func fold(_ word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// The same word, or near enough for a recogniser's ear ("scroll" / "scrolls", "colour" / "color").
    private static func alike(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let short = min(a.count, b.count), long = max(a.count, b.count)
        guard short >= 4, long - short <= 2 else { return false }
        if a.hasPrefix(b) || b.hasPrefix(a) { return true }
        // At most one letter different, or one missing.
        let x = Array(a), y = Array(b)
        var i = 0, j = 0, changes = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            changes += 1
            if changes > 1 { return false }
            if x.count > y.count { i += 1 } else if y.count > x.count { j += 1 } else { i += 1; j += 1 }
        }
        return changes + (x.count - i) + (y.count - j) <= 1
    }
}
