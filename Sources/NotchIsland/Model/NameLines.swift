import Foundation

/// A name that's too long for one line, in two.
enum NameLines {
    /// As even as its words allow, the first line rather fuller than the second. (A word is never broken, so a single one
    /// stays in its line.)
    static func split(_ name: String, width: (String) -> CGFloat) -> String {
        let words = name.split(separator: " ")
        var best = name, narrowest = CGFloat.infinity
        for end in words.indices.dropFirst() {
            let lines = [words[..<end], words[end...]].map { $0.joined(separator: " ") }
            let wide = max(width(lines[0]), width(lines[1]))
            if wide <= narrowest { (best, narrowest) = (lines.joined(separator: "\n"), wide) }
        }
        return best
    }
}
