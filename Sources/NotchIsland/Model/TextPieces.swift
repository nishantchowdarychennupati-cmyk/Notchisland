import Foundation

/// A long text in blocks of about forty lines. Laying out thousands of lines at once takes seconds; like this only the blocks in
/// view are laid out, and while more text comes in only the last one changes.
struct TextPieces: Equatable {
    struct Piece: Identifiable, Equatable {
        let id: Int
        var text = ""
        fileprivate var lines = 1
        /// Nothing more goes in: what comes next starts on a line of its own.
        fileprivate var isFull = false
    }

    private(set) var list: [Piece] = []
    /// In bytes.
    private(set) var size = 0
    private var next = 0
    /// How long a block gets.
    static let lines = 40, bytes = 4_000

    init(_ text: String = "") { append(text) }

    var isEmpty: Bool { list.isEmpty }

    mutating func append(_ text: String) {
        var rest = text[...]
        while !rest.isEmpty {
            let end = rest.utf8.firstIndex(of: 10)
            var line = rest[..<(end ?? rest.endIndex)]
            if end != nil, line.utf8.last == 13 { line = line[..<line.utf8.index(before: line.endIndex)] }
            put(line)
            guard let end else { break }
            rest = rest[rest.utf8.index(after: end)...]
            endLine()
        }
    }

    private mutating func put(_ line: Substring) {
        var line = line
        while true {
            if list.isEmpty || list[list.count - 1].isFull { list.append(Piece(id: next)); next += 1 }
            let i = list.count - 1, room = Self.bytes - list[i].text.utf8.count
            guard line.utf8.count > max(room, 0) else { break }
            // It doesn't fit any more, and a new block starts here anyway.
            if list[i].text.hasSuffix("\n") {
                list[i].text.removeLast()
                list[i].isFull = true
                continue
            }
            guard room > 100 || list[i].text.isEmpty else {
                list[i].isFull = true
                continue
            }
            // One endless line: it's cut after a word, or at least not inside a letter.
            let letter = line.rangeOfComposedCharacterSequence(at: line.utf8.index(line.startIndex, offsetBy: room))
            let cut = line[..<letter.lowerBound].lastIndex(of: " ").map { line.index(after: $0) } ?? (letter.lowerBound > line.startIndex ? letter.lowerBound : letter.upperBound)
            add(line[..<cut], to: i)
            list[i].isFull = true
            line = line[cut...]
        }
        add(line, to: list.count - 1)
    }

    private mutating func add(_ text: Substring, to i: Int) {
        list[i].text += text
        size += text.utf8.count
    }

    private mutating func endLine() {
        let i = list.count - 1
        size += 1
        // (Never full on an empty line: a text that ends with one may be drawn without it.)
        if list[i].lines >= Self.lines, !list[i].text.hasSuffix("\n"), !list[i].text.isEmpty { list[i].isFull = true } else {
            list[i].text += "\n"
            list[i].lines += 1
        }
    }

    /// Lets go of the oldest blocks.
    mutating func keep(_ bytes: Int) {
        while size > bytes, list.count > 1 { size -= list.removeFirst().text.utf8.count + 1 }
    }
}
