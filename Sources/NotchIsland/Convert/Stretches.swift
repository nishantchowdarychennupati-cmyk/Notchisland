import Foundation

/// Apple's recogniser begins anew whenever you pause, and forgets what came before. This keeps every stretch.
struct Stretches<Said> {
    private var done: [Said] = [], now: Said?, text = "", isOver = false

    var all: [Said] { done + (now.map { [$0] } ?? []) }

    /// `text`: what it hears in this stretch so far. `isOver`: it says the stretch has ended.
    mutating func hear(_ said: Said, text next: String, isOver nextIsOver: Bool) {
        // (Its last answer is often empty.)
        guard !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if let now, Self.isAnew(next, after: text, isOver: isOver) { done.append(now) }
        (now, text, isOver) = (said, next, nextIsOver)
    }

    /// It also changes its mind about words it has already heard, and that isn't a new beginning.
    private static func isAnew(_ next: String, after last: String, isOver: Bool) -> Bool {
        func letters(_ s: String) -> [Character] { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let a = letters(last), b = letters(next), same = zip(a, b).prefix { $0 == $1 }.count
        guard !a.isEmpty, !b.isEmpty else { return false }
        // As long as before and beginning the same way: it's the same stretch.
        if b.count >= a.count, same * 2 >= a.count { return false }
        if isOver { return b.count < a.count || same * 2 < a.count }
        // In the middle of a stretch it may take back a word or two, never half of it.
        return b.count * 2 < a.count && (same < b.count || b.count * 4 < a.count)
    }
}
