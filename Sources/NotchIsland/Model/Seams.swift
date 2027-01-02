import Foundation

/// Finds out how far a page has been scrolled between two pictures of it, to put them together into one long one.
///
/// Every row of pixels becomes a few numbers. Then the second picture is moved over the first until the rows agree.
/// What stands still (a header, a bar at the bottom) is found first and left out.
struct RowPrint: Equatable {
    /// Brightness along the row, in 16 parts.
    var parts: [UInt8]

    static let count = 16

    func distance(to other: RowPrint) -> Int {
        var sum = 0
        for i in 0..<Self.count { sum += abs(Int(parts[i]) - Int(other.parts[i])) }
        return sum
    }
    /// Rows of one colour say nothing about where you are.
    var isPlain: Bool { Int(parts.max()!) - Int(parts.min()!) < 6 }

    /// From grey pixels, one byte each.
    static func read(_ grey: [UInt8], width: Int, height: Int) -> [RowPrint] {
        guard width >= count, grey.count >= width * height else { return [] }
        return (0..<height).map { y in
            let row = y * width
            return RowPrint(parts: (0..<count).map { part in
                let from = width * part / count, to = width * (part + 1) / count
                var sum = 0
                for x in from..<to { sum += Int(grey[row + x]) }
                return UInt8(sum / (to - from))
            })
        }
    }
}

enum Seams {
    struct Match: Equatable {
        /// How many rows further down the second one is.
        var shift: Int
        /// Rows at the top and the bottom that don't move with the page.
        var header: Int
        var footer: Int
    }

    private static let close = 24

    /// Nil: they don't fit together (scrolled too far at once, or something else is on the screen now).
    static func match(_ old: [RowPrint], _ new: [RowPrint]) -> Match? {
        let high = old.count
        guard high == new.count, high >= 40 else { return nil }
        func same(_ a: Int, _ b: Int) -> Bool { old[a].distance(to: new[b]) <= close }
        if (0..<high).allSatisfy({ same($0, $0) }) { return Match(shift: 0, header: 0, footer: 0) }
        var header = 0
        while header < high / 3, same(header, header) { header += 1 }
        var footer = 0
        while footer < high / 3, same(high - 1 - footer, high - 1 - footer) { footer += 1 }
        // (Empty rows agree with one another: they aren't a header.)
        while header > 0, (0..<header).allSatisfy({ old[$0].isPlain }) { header = 0 }
        while footer > 0, (0..<footer).allSatisfy({ old[high - 1 - $0].isPlain }) { footer = 0 }
        let top = header, bottom = high - footer
        var best: (shift: Int, score: Double)?
        var second = Double.infinity
        for shift in 1..<(bottom - top - 12) {
            var sum = 0, told = 0, far = 0
            var y = top
            let count = bottom - top - shift
            let step = max(1, count / 160)
            while y < top + count {
                let a = old[y + shift], b = new[y]
                if !(a.isPlain && b.isPlain) { told += 1 }
                let distance = a.distance(to: b)
                sum += min(distance, 400)
                if distance > close * 3 { far += 1 }
                y += step
            }
            let looked = (count + step - 1) / step
            // Something to go by, and nearly all of it agrees.
            guard told >= 6, Double(far) <= Double(looked) * 0.06 else { continue }
            let score = Double(sum) / Double(looked)
            if score < (best?.score ?? .infinity) { if let best, abs(best.shift - shift) > 2 { second = best.score }; best = (shift, score) } else if abs(shift - best!.shift) > 2 { second = min(second, score) }
        }
        guard let best, best.score < 30 else { return nil }
        // Lines that repeat (an empty table) fit in several places, and then none of them can be trusted.
        if second < best.score * 1.15 + 0.4 { return nil }
        return Match(shift: best.shift, header: header, footer: footer)
    }
}
