import Foundation

// What's drawn on a picture: where it is, what a press takes hold of, and that a hidden place can't be read any more.
var ran = 0, bad = 0
func check(_ ok: Bool, _ what: String) { ran += 1; if !ok { bad += 1; print("✗", what) } }
func near(_ a: CGPoint, _ b: CGPoint, _ by: CGFloat = 1e-9) -> Bool { abs(a.x - b.x) <= by && abs(a.y - b.y) <= by }
func P(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
let frame = CGSize(width: 1000, height: 600)

// Turning and mirroring: marks go with the picture, and come back.
let arrow = Mark(kind: .arrow, points: [P(0.1, 0.2), P(0.7, 0.4)])
var edits = PhotoEdits(); edits.crop = CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.2); edits.marks = [arrow]
let before = edits
edits.turn(right: true)
check(near(edits.marks[0].points[0], P(0.8, 0.1)) && near(edits.marks[0].points[1], P(0.6, 0.7)), "turned right: \(edits.marks[0].points)")
check(edits.crop.map { near(P(Double($0.minX), Double($0.minY)), P(0.6, 0.1)) && abs($0.maxX - 0.8) < 1e-9 && abs($0.maxY - 0.7) < 1e-9 } == true, "and the crop around it, too: \(String(describing: edits.crop))")
edits.turn(right: false); check(zip(edits.marks[0].points, before.marks[0].points).allSatisfy { near($0, $1) }, "and back")
for _ in 0..<4 { edits.turn(right: true) }; check(zip(edits.marks[0].points, before.marks[0].points).allSatisfy { near($0, $1) } && edits.turns == 0, "four times round")
for across in [true, false] {
    edits.flip(across: across); check(near(edits.marks[0].points[0], across ? P(0.9, 0.2) : P(0.1, 0.8)), "mirrored \(across)")
    edits.flip(across: across); check(zip(edits.marks[0].points, before.marks[0].points).allSatisfy { near($0, $1) }, "and back")
}
check(edits.marks[0].id == arrow.id && PhotoEdits() != edits && PhotoEdits() == PhotoEdits(), "something drawn is a change")

// How big things are: the same share of every picture, and no thinner after cropping.
check(abs(arrow.line(in: frame) - 4.8) < 1e-9 && abs(arrow.line(in: CGSize(width: 1200, height: 2000)) - 9.6) < 1e-9, "a line's width goes with the longer side")
check(Mark.reach(of: PhotoEdits.whole, in: CGSize(width: 3000, height: 2000)) == 1, "a whole picture")
check(Mark.reach(of: CGRect(x: 0, y: 0, width: 0.5, height: 0.5), in: CGSize(width: 3000, height: 2000)) == 0.5, "half of it is kept")
check(Mark.reach(of: PhotoEdits.whole, in: CGSize(width: 300, height: 80)) == 3, "a tiny one gets lines of a bigger one")
for kind in Mark.Kind.allCases { for (a, b) in [(Mark.Size.small, Mark.Size.medium), (.medium, .large)] {
    let one = Mark(kind: kind, points: [], size: a), two = Mark(kind: kind, points: [], size: b)
    check(one.line(in: frame) < two.line(in: frame) && one.letter(in: frame) < two.letter(in: frame) && one.disc(in: frame) < two.disc(in: frame), "\(kind) \(a) is smaller than \(b)")
} }

// What a press takes hold of.
func hit(_ mark: Mark, _ x: Double, _ y: Double, room: CGSize = .zero) -> Bool { mark.isHit(P(x, y), in: frame, room: room) }
check(hit(arrow, 400, 180) && hit(arrow, 400, 190) && !hit(arrow, 400, 220) && !hit(arrow, 60, 110) && hit(arrow, 700, 240), "an arrow: along it, not past its end")
var box = Mark(kind: .box, points: [P(0.5, 0.5), P(0.2, 0.1)])
check(hit(box, 200, 150) && hit(box, 350, 60) && hit(box, 504, 200) && !hit(box, 350, 180) && !hit(box, 520, 200), "a box by its line, from whichever corner it was drawn")
box.isFilled = true; check(hit(box, 350, 180) && !hit(box, 520, 200), "a filled one anywhere")
var oval = Mark(kind: .oval, points: [P(0.2, 0.1), P(0.6, 0.5)])
check(hit(oval, 200, 180) && hit(oval, 400, 60) && !hit(oval, 400, 180) && !hit(oval, 205, 65), "an oval by its line, not in its corners")
oval.isFilled = true; check(hit(oval, 400, 180) && !hit(oval, 205, 65), "a filled one inside")
check(hit(Mark(kind: .oval, points: [P(0.3, 0.3), P(0.3, 0.3)]), 300, 180) && hit(Mark(kind: .box, points: [P(0.3, 0.3), P(0.3, 0.3)]), 300, 180), "nothing divides by nothing")
check(hit(Mark(kind: .hide, points: [P(0.2, 0.1), P(0.6, 0.5)]), 400, 180), "a hidden place anywhere")
let words = Mark(kind: .words, points: [P(0.5, 0.5)], words: "Hello")
check(hit(words, 540, 300, room: CGSize(width: 100, height: 30)) && !hit(words, 570, 300, room: CGSize(width: 100, height: 30)) && !hit(words, 540, 330, room: CGSize(width: 100, height: 30)), "words, as much room as they take")
let step = Mark(kind: .step, points: [P(0.5, 0.5)]); check(hit(step, 520, 310) && !hit(step, 530, 330), "a step")
let pen = Mark(kind: .pen, points: [P(0.1, 0.1), P(0.2, 0.1), P(0.2, 0.5)]); check(hit(pen, 200, 200) && !hit(pen, 150, 200) && hit(Mark(kind: .pen, points: [P(0.1, 0.1)]), 102, 61), "a pen's way, and a dot")
check(!hit(Mark(kind: .arrow, points: [P(0.1, 0.1)]), 100, 60) && !hit(Mark(kind: .pen, points: []), 0, 0), "half a thing is nothing")

// With a tool in hand: what's taken hold of, and what's only drawn on.
var fill = Mark(kind: .box, points: [P(0.2, 0.1), P(0.6, 0.5)]); fill.isFilled = true
let hidden = Mark(kind: .hide, points: [P(0.2, 0.1), P(0.6, 0.5)]), line = Mark(kind: .marker, points: [P(0.1, 0.1), P(0.5, 0.1)]), outline = Mark(kind: .oval, points: [P(0.2, 0.1), P(0.6, 0.5)])
for tool in [Mark.Kind.arrow, .box, .oval, .hide] {
    check([arrow, outline, words, step].allSatisfy { $0.isHeld(by: tool) }, "\(tool): an arrow, a line round something, words and numbers can be moved at once")
    check([fill, hidden, line, pen].allSatisfy { !$0.isHeld(by: tool) }, "\(tool): but one can begin on an area or on a line drawn by hand")
}
for tool in [Mark.Kind.pen, .marker] { check([arrow, outline, words, step, fill, hidden, line, pen].allSatisfy { !$0.isHeld(by: tool) }, "\(tool) draws over everything") }
check(step.isHeld(by: .step) && [arrow, outline, words, fill, hidden, line, pen].allSatisfy { !$0.isHeld(by: .step) }, "a number goes where you click, and only numbers are moved then")
check(words.isHeld(by: .words) && [arrow, outline, step, fill, hidden, line, pen].allSatisfy { !$0.isHeld(by: .words) }, "so do words")

// Pulling: the other end stays.
var pulled = arrow; pulled.pull(1, to: P(0.9, 0.9)); check(pulled.points == [P(0.1, 0.2), P(0.9, 0.9)], "an arrow's tip"); pulled.pull(0, to: P(0, 0)); check(pulled.points[0] == P(0, 0) && arrow.opposite(0, in: frame) == P(700, 240), "its other end")
for i in 0..<4 {
    var box = Mark(kind: .hide, points: [P(0.2, 0.1), P(0.6, 0.5)]); let stays = box.opposite(i, in: frame)
    check(near(box.handles(in: frame)[i], P(Double(i == 0 || i == 3 ? 200 : 600), i < 2 ? 60 : 300)), "corner \(i) is where it's drawn")
    box.pull(i, to: P(0.9, 0.05)); let now = box.span(in: frame)
    check(near(box.handles(in: frame)[i], P(900, 30)) && near(box.opposite(i, in: frame), stays) && now.maxX == 900 && abs(now.minY - 30) < 1e-9, "corner \(i) pulled, even past the others: \(now)")
}
let far = arrow.moved(5, -5), middle = far.span(in: CGSize(width: 1, height: 1)); check(abs(middle.midX - 1) < 1e-9 && abs(middle.midY) < 1e-9 && abs(middle.width - 0.6) < 1e-9, "nothing can be pushed out of the picture")
check(near(arrow.moved(0.1, 0.1).points[0], P(0.2, 0.3)), "moved a little")

// With ⇧
check(near(Mark.straight(.arrow, from: P(0, 0), to: P(100, 8)), P(100, 0), 1e-6) && near(Mark.straight(.arrow, from: P(0, 0), to: P(-50, -56)), P(-53, -53), 1e-6), "straight across, and exactly between")
check(near(Mark.straight(.box, from: P(10, 10), to: P(-90, 30)), P(-90, 110)) && near(Mark.straight(.oval, from: P(10, 10), to: P(30, -40)), P(60, -40)), "four equal sides, whichever way")

// The arrow: as long as it was drawn, the same on both sides, and nothing odd when it's tiny.
for (a, b) in [(P(100, 100), P(500, 100)), (P(300, 300), P(120, 40)), (P(10, 10), P(13, 14))] {
    let line = Mark.arrow(from: a, to: b, line: 6), length = hypot(b.x - a.x, b.y - a.y), along = P(Double((b.x - a.x) / length), Double((b.y - a.y) / length))
    func back(_ p: CGPoint) -> (CGFloat, CGFloat) { let x = p.x - a.x, y = p.y - a.y; return (x * along.x + y * along.y, -x * along.y + y * along.x) }
    let all = line.map { back($0.point) }, w = min(6, length / 7)
    // Where the round tip ends: as far behind its corner as the circle in it leaves free.
    let half = atan2(all[4].1, all[3].0 - all[4].0), tip = all[3].0 - line[3].round * (1 / abs(sin(half)) - 1)
    check(line.count == 7 && zip(all, all.reversed()).allSatisfy { abs($0.0 - $1.0) < 1e-6 && abs($0.1 + $1.1) < 1e-6 }, "the same on both sides")
    check(abs(tip - length) < w * 0.02 && abs(all[3].1) < 1e-6 && all.map(\.0).min()! > -1e-6, "from where it starts to what it points at (its round tip ends there)")
    check(line.allSatisfy { $0.round > 0 && $0.point.x.isFinite }, "round corners")
}
check(Mark.arrow(from: P(1, 1), to: P(1, 1), line: 6).isEmpty, "no way, no arrow")

// Steps count themselves, and what's hidden lies under everything.
var all: [Mark] = [Mark(kind: .step, points: [P(0, 0)]), arrow, Mark(kind: .step, points: [P(0, 0)]), Mark(kind: .hide, points: [P(0, 0), P(1, 1)]), Mark(kind: .step, points: [P(0, 0)])]
let steps = all.filter { $0.kind == .step }.map(\.id)
check(steps.map { all.number(of: $0) } == [1, 2, 3] && all.number(of: UUID()) == 4, "1, 2, 3, and the next is 4")
check(all.layered.map(\.kind) == [.hide, .step, .arrow, .step, .step], "the hidden place first"); all.removeFirst(); check(steps.dropFirst().map { all.number(of: $0) } == [1, 2], "one less")
var other = arrow; other.ink = .blue; all.put(other); check(all.count == 4 && all.first { $0.id == arrow.id }?.ink == .blue, "changed in its place"); all.put(Mark(kind: .pen, points: [])); check(all.count == 5 && all.last?.kind == .pen, "a new one on top")

// Hidden places. Black letters (stripes) on white, as sharp as a screenshot.
func picture(_ width: Int, _ height: Int, _ light: (Int, Int) -> UInt8) -> [UInt8] { var p = [UInt8](repeating: 255, count: width * height * 4); for y in 0..<height { for x in 0..<width { for k in 0..<3 { p[(y * width + x) * 4 + k] = light(x, y) } } }; return p }
let sharp = picture(800, 400) { x, y in (y / 10) % 2 == 0 && (x / 7) % 3 != 0 ? 0 : 255 }
let squares = Squares(sharp, width: 800, height: 400, rowBytes: 3200, side: 20)
check(squares.columns == 40 && squares.rows == 20 && squares.bytes.count == 3200, "one for every 20 pixels")
let lights = stride(from: 0, to: 3200, by: 4).map { squares.bytes[$0] }; check(lights.allSatisfy { $0 > 90 && $0 < 245 } && squares.bytes.indices.allSatisfy { $0 % 4 != 3 || squares.bytes[$0] == 255 }, "no letter's edge is left, and nothing see-through: \(lights.min()!)…\(lights.max()!)")
check(squares == Squares(sharp, width: 800, height: 400, rowBytes: 3200, side: 20), "the same every time")
let plain = Squares(picture(805, 403) { _, _ in 77 }, width: 805, height: 403, rowBytes: 805 * 4, side: 20); check(plain.columns == 41 && plain.rows == 21 && stride(from: 0, to: plain.bytes.count, by: 4).allSatisfy { plain.bytes[$0] == 77 }, "a plain wall stays one, and the last, narrower ones are right")
var ways: [String: Int] = [:], moved = 0; for r in 0..<100 { for c in 0..<100 { let (x, y) = Squares.neighbour(c, r); ways["\(x),\(y)", default: 0] += 1; if x != 0 || y != 0 { moved += 1 } } }
check(ways.count == 9 && ways.values.allSatisfy { $0 > 900 && $0 < 1350 } && moved > 8500, "every direction about as often: \(ways)")
let half = Squares(picture(400, 200) { x, _ in x < 200 ? 30 : 220 }, width: 400, height: 200, rowBytes: 1600, side: 10)
check(half.isDark(under: [P(0.1, 0.5), P(0.3, 0.2)]) && !half.isDark(under: [P(0.7, 0.5), P(1, 1), P(3, -2)]) && !half.isDark(under: []), "what's dark and what isn't")
check(Squares(sharp, width: 800, height: 400, rowBytes: 3200, side: 5000).bytes.count == 4, "one square for everything")
let wide = CGSize(width: 3024, height: 1964)
func side(_ w: Double, _ h: Double, _ size: Mark.Size = .medium, in pixels: CGSize = wide) -> Double { Squares.side(for: Mark(kind: .hide, points: [P(0, 0), P(w / Double(pixels.width), h / Double(pixels.height))], size: size, reach: Mark.reach(of: PhotoEdits.whole, in: pixels)), in: pixels) }
check(side(600, 40) > 40 && side(600, 40) < 50, "a line of text: \(side(600, 40))"); check(side(900, 900) == side(600, 40) * 4, "a big place, big squares: \(side(900, 900))")
check(side(200, 30, .small) < side(200, 30) && side(200, 30) < side(200, 30, .large), "three sizes"); check(side(100, 20, .small, in: CGSize(width: 300, height: 80)) == 16, "never finer than letters")

print(bad == 0 ? "\(ran) checks" : "\(bad) of \(ran) failed"); exit(bad == 0 ? 0 : 1)
