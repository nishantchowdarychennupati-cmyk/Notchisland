import CoreGraphics
import Foundation

/// Something drawn on a picture in the editor: an arrow, a box, words, a place nobody should see.
///
/// Where it is counts in fractions of the whole picture, like everything in `PhotoEdits`. How thick or big it is counts in fractions of
/// the longer side. So the small picture on screen and the big one that's saved look the same.
struct Mark: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case arrow, box, oval, words, pen, marker, step, hide }
    enum Ink: String, CaseIterable { case red, orange, yellow, green, blue, black, white }
    enum Size: Int, CaseIterable { case small, medium, large }

    var id = UUID()
    var kind: Kind
    /// An arrow: where from, where to. A box, an oval, a hidden place: two opposite corners. Pen and marker: the way they went.
    /// Words and steps: their middle.
    var points: [CGPoint]
    var ink = Ink.red
    var size = Size.medium
    /// A box or an oval: all of it, not just its line. Words: on a label.
    var isFilled = false
    var words = ""
    /// How big the letters were on screen when this was typed. They are always laid out at that size and then made bigger or smaller:
    /// a font is a little wider when it's small, and the words would move.
    var typedAt = 24.0
    /// For the marker: light words on something dark are lit up, dark ones on something bright are tinted. Both stay readable.
    var isOnDark = false
    /// How much of the picture's longer side counts when it comes to thickness: 1 for all of it, less if only a part was kept when
    /// this was drawn. (So nothing gets thinner or thicker by cropping later.)
    var reach = 1.0

    // MARK: How big things are

    /// Below this many pixels, lines and letters don't get any smaller with the picture: it's shown small, too.
    static let smallest = 900.0

    /// The `reach` of what's drawn on a picture of that many pixels, of which `crop` is kept.
    static func reach(of crop: CGRect, in pixels: CGSize) -> Double {
        let whole = max(Double(pixels.width), Double(pixels.height), 1)
        return max(Double(crop.width * pixels.width), Double(crop.height * pixels.height), smallest) / whole
    }

    private func share(_ three: [Double], in frame: CGSize) -> CGFloat { max(frame.width, frame.height) * CGFloat(reach * three[size.rawValue]) }
    /// How thick its line is on a picture drawn that big.
    func line(in frame: CGSize) -> CGFloat { share(kind == .marker ? [0.014, 0.022, 0.036] : [0.0028, 0.0048, 0.0085], in: frame) }
    /// How big letters are.
    func letter(in frame: CGSize) -> CGFloat { share([0.02, 0.031, 0.05], in: frame) }
    /// How wide the disc of a step is.
    func disc(in frame: CGSize) -> CGFloat { share([0.03, 0.043, 0.064], in: frame) }

    // MARK: Where it is

    var canBeFilled: Bool { [.box, .oval, .words].contains(kind) }
    var hasCorners: Bool { [.box, .oval, .hide].contains(kind) }
    /// A line or an area that other things are drawn on.
    var isFlat: Bool { [.pen, .marker, .hide].contains(kind) || hasCorners && isFilled }

    /// Whether a press on it takes hold of it while you have that tool, rather than starting something new there. What lies flat would be
    /// in the way of everything you draw on it; a click still chooses it. A number and words go where you click, whatever's there.
    func isHeld(by tool: Kind) -> Bool {
        switch tool {
        case .pen, .marker: return false
        case .step, .words: return kind == tool
        default: return !isFlat
        }
    }

    func spots(in frame: CGSize) -> [CGPoint] { points.map { CGPoint(x: $0.x * frame.width, y: $0.y * frame.height) } }

    /// What its points span.
    func span(in frame: CGSize) -> CGRect {
        let all = spots(in: frame)
        guard let first = all.first else { return .zero }
        return all.dropFirst().reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
    }

    /// Whether a press there takes hold of it. `room`: how much its words need. `slack`: how far beside it still counts.
    func isHit(_ p: CGPoint, in frame: CGSize, room: CGSize = .zero, slack: CGFloat = 6) -> Bool {
        let at = spots(in: frame), line = line(in: frame)
        guard let first = at.first else { return false }
        func around(_ size: CGSize) -> Bool { abs(p.x - first.x) <= size.width / 2 + slack && abs(p.y - first.y) <= size.height / 2 + slack }
        switch kind {
        case .arrow: return at.count > 1 && Self.distance(p, at[0], at[1]) <= line * 1.6 + slack
        case .pen, .marker: return at.count == 1 ? hypot(p.x - first.x, p.y - first.y) <= line / 2 + slack : zip(at, at.dropFirst()).contains { Self.distance(p, $0, $1) <= line / 2 + slack }
        case .box:
            // (Inside an empty box there's room for something else.)
            let box = span(in: frame), reach = line / 2 + slack
            return Self.holds(box, p, reach) && (isFilled || !Self.holds(box, p, -reach))
        case .oval:
            let box = span(in: frame), reach = line / 2 + slack
            func holds(_ by: CGFloat) -> Bool {
                let a = box.width / 2 + by, b = box.height / 2 + by
                guard a > 0, b > 0 else { return false }
                return pow((p.x - box.midX) / a, 2) + pow((p.y - box.midY) / b, 2) <= 1
            }
            return holds(reach) && (isFilled || !holds(-reach))
        case .hide: return Self.holds(span(in: frame), p, slack)
        case .words: return around(room)
        case .step: return hypot(p.x - first.x, p.y - first.y) <= disc(in: frame) / 2 + slack
        }
    }

    private static func holds(_ box: CGRect, _ p: CGPoint, _ more: CGFloat) -> Bool {
        p.x >= box.minX - more && p.x <= box.maxX + more && p.y >= box.minY - more && p.y <= box.maxY + more
    }

    /// From a point to the nearest place on a line between two others.
    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let x = b.x - a.x, y = b.y - a.y, length = x * x + y * y
        let t = length == 0 ? 0 : min(max(((p.x - a.x) * x + (p.y - a.y) * y) / length, 0), 1)
        return hypot(p.x - a.x - t * x, p.y - a.y - t * y)
    }

    // MARK: Moving and pulling

    /// Where it can be pulled: the ends of an arrow, the corners of a box.
    func handles(in frame: CGSize) -> [CGPoint] {
        let at = spots(in: frame)
        guard at.count > 1 else { return [] }
        if kind == .arrow { return [at[0], at[1]] }
        return hasCorners ? [at[0], CGPoint(x: at[1].x, y: at[0].y), at[1], CGPoint(x: at[0].x, y: at[1].y)] : []
    }

    /// What stays where it is when that handle is pulled.
    func opposite(_ handle: Int, in frame: CGSize) -> CGPoint { let all = handles(in: frame); return all[(handle + all.count / 2) % all.count] }

    /// One of its handles, pulled to there (in fractions).
    mutating func pull(_ handle: Int, to p: CGPoint) {
        guard points.count > 1 else { return }
        switch (kind == .arrow, handle) {
        case (_, 0): points[0] = p
        case (true, _), (false, 2): points[1] = p
        case (false, 1): points[1].x = p.x; points[0].y = p.y
        default: points[0].x = p.x; points[1].y = p.y
        }
    }

    /// Moved that far (in fractions), but never so far that its middle leaves the picture.
    func moved(_ x: CGFloat, _ y: CGFloat) -> Mark {
        let box = span(in: CGSize(width: 1, height: 1))
        let dx = min(max(x, min(-box.midX, 0)), max(1 - box.midX, 0)), dy = min(max(y, min(-box.midY, 0)), max(1 - box.midY, 0))
        var new = self
        new.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
        return new
    }

    /// With ⇧: an arrow goes up, across or exactly between, and a box has four equal sides.
    static func straight(_ kind: Kind, from a: CGPoint, to b: CGPoint) -> CGPoint {
        let x = b.x - a.x, y = b.y - a.y
        guard kind == .arrow else {
            let side = max(abs(x), abs(y))
            return CGPoint(x: a.x + (x < 0 ? -side : side), y: a.y + (y < 0 ? -side : side))
        }
        let eighth = CGFloat.pi / 4, angle = (atan2(y, x) / eighth).rounded() * eighth, length = x * cos(angle) + y * sin(angle)
        return CGPoint(x: a.x + cos(angle) * length, y: a.y + sin(angle) * length)
    }

    // MARK: Turning the picture

    enum Change { case right, left, across, down }
    func after(_ change: Change) -> Mark {
        var new = self
        new.points = points.map { p in
            switch change {
            case .right: return CGPoint(x: 1 - p.y, y: p.x)
            case .left: return CGPoint(x: p.y, y: 1 - p.x)
            case .across: return CGPoint(x: 1 - p.x, y: p.y)
            case .down: return CGPoint(x: p.x, y: 1 - p.y)
            }
        }
        return new
    }

    // MARK: The arrow

    /// Its outline, from the thin end to the tip and back, with how round each corner is. (The corner at the tip lies a little beyond
    /// `to`: being round, it ends just there.)
    static func arrow(from a: CGPoint, to b: CGPoint, line: CGFloat) -> [(point: CGPoint, round: CGFloat)] {
        let length = hypot(b.x - a.x, b.y - a.y)
        guard length > 0 else { return [] }
        // A short one is smaller all over, and not just a head.
        let w = min(line, length / 7), along = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length), head = w * 4.4, half = w * 2.05
        func at(_ back: CGFloat, _ side: CGFloat) -> CGPoint { CGPoint(x: b.x - along.x * back - along.y * side, y: b.y - along.y * back + along.x * side) }
        let end = w * 0.3, neck = w * 0.56
        return [(at(length, end), end * 0.95), (at(head * 0.86, neck), w * 0.25), (at(head, half), w * 0.42), (at(-w * 0.66, 0), w * 0.4),
                (at(head, -half), w * 0.42), (at(head * 0.86, -neck), w * 0.25), (at(length, -end), end * 0.95)]
    }
}

extension Array where Element == Mark {
    /// The number on a step. Nobody has to keep count: take one away, and those after it move up.
    func number(of id: UUID) -> Int { (firstIndex { $0.id == id }.map { self[..<$0] } ?? self[...]).filter { $0.kind == .step }.count + 1 }

    /// A new one, or what has become of it.
    mutating func put(_ mark: Mark) { if let i = firstIndex(where: { $0.id == mark.id }) { self[i] = mark } else { append(mark) } }

    /// In the order they're drawn: what's hidden lies under everything else.
    var layered: [Mark] { filter { $0.kind == .hide } + filter { $0.kind != .hide } }
}

/// A picture as a few big squares, for places nobody should see.
///
/// Exact averages could give words away again: whoever knows the font can try letters until the squares match. So every square takes the
/// colour of one beside it. Which one depends only on where it is, so nothing flickers, and the file looks like the screen.
struct Squares: Equatable {
    let columns, rows: Int
    /// Red, green, blue, alpha (the colours multiplied with it), row by row from the top left.
    let bytes: [UInt8]

    /// `side` in pixels of this picture.
    init(_ pixels: UnsafePointer<UInt8>, width: Int, height: Int, rowBytes: Int, side: Double) {
        let side = Swift.max(side, 1), columns = Swift.max(Int((Double(width) / side).rounded(.up)), 1), rows = Swift.max(Int((Double(height) / side).rounded(.up)), 1)
        var mean = [UInt8](repeating: 0, count: columns * rows * 4)
        for r in 0..<rows {
            let top = Swift.min(Int(Double(r) * side), height - 1), bottom = Swift.min(Swift.max(Int(Double(r + 1) * side), top + 1), height)
            for c in 0..<columns {
                let left = Swift.min(Int(Double(c) * side), width - 1), right = Swift.min(Swift.max(Int(Double(c + 1) * side), left + 1), width)
                var sum = (0, 0, 0, 0)
                for y in top..<bottom {
                    var p = pixels + y * rowBytes + left * 4
                    for _ in left..<right { sum.0 += Int(p[0]); sum.1 += Int(p[1]); sum.2 += Int(p[2]); sum.3 += Int(p[3]); p += 4 }
                }
                let n = (bottom - top) * (right - left), i = (r * columns + c) * 4
                mean[i] = UInt8((sum.0 + n / 2) / n); mean[i + 1] = UInt8((sum.1 + n / 2) / n); mean[i + 2] = UInt8((sum.2 + n / 2) / n); mean[i + 3] = UInt8((sum.3 + n / 2) / n)
            }
        }
        var mixed = mean
        for r in 0..<rows {
            for c in 0..<columns {
                let (x, y) = Self.neighbour(c, r), from = (Swift.min(Swift.max(r + y, 0), rows - 1) * columns + Swift.min(Swift.max(c + x, 0), columns - 1)) * 4, to = (r * columns + c) * 4
                for k in 0..<4 { mixed[to + k] = mean[from + k] }
            }
        }
        (self.columns, self.rows, bytes) = (columns, rows, mixed)
    }

    /// Which one a square takes its colour from: -1, 0 or 1 to the side and down, as good as random.
    static func neighbour(_ column: Int, _ row: Int) -> (Int, Int) {
        var h = UInt64(truncatingIfNeeded: column) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(truncatingIfNeeded: row) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29
        h = h &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 32
        return (Int(h % 3) - 1, Int((h >> 16) % 3) - 1)
    }

    /// How big the squares are on a picture of that many pixels: never smaller than a letter of ordinary text, and bigger where bigger
    /// letters are likely. In steps, so that they don't swim while the box is being drawn.
    static func side(for mark: Mark, in pixels: CGSize) -> Double {
        let box = mark.span(in: pixels), short = Double(min(box.width, box.height)), parts = [9.0, 6, 4][mark.size.rawValue]
        var side = Swift.max(Double(Swift.max(pixels.width, pixels.height)) * mark.reach * [0.01, 0.015, 0.024][mark.size.rawValue], [16, 20, 26][mark.size.rawValue])
        for _ in 0..<2 where side < short / parts { side *= 2 }
        return side
    }

    /// How bright it is there, from 0 to 1. In fractions of the picture.
    func light(at p: CGPoint) -> Double {
        let c = Swift.min(Swift.max(Int(Double(p.x) * Double(columns)), 0), columns - 1), r = Swift.min(Swift.max(Int(Double(p.y) * Double(rows)), 0), rows - 1), i = (r * columns + c) * 4
        return (0.2126 * Double(bytes[i]) + 0.7152 * Double(bytes[i + 1]) + 0.0722 * Double(bytes[i + 2])) / 255
    }

    /// Whether what lies under these points is rather dark.
    func isDark(under points: [CGPoint]) -> Bool { !points.isEmpty && points.reduce(0) { $0 + light(at: $1) } / Double(points.count) < 0.4 }
}
