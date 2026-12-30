import Foundation
var ran = 0, bad = 0; func check(_ ok: Bool, _ what: String) { ran += 1; if !ok { bad += 1; print("✗ \(what)") } }
let bar = BarView(frame: .zero); func width() -> Double { Double(bar.fill.presentation()!.bounds.width) }
func near(_ a: Double, _ b: Double, _ e: Double = 0.6) -> Bool { abs(a - b) <= e }
// Told before it has a size, as SwiftUI does; then laid out.
bar.show(50, of: 200, isMoving: true, color: "pink"); bar.bounds = CGRect(x: 0, y: 0, width: 400, height: 4); bar.layout()
check(near(width(), 100), "starts in the right place: \(width())"); check(bar.fill.cornerRadius == 2 && bar.fill.position.y == 2, "a pill in the middle")
let adds = bar.fill.adds; var worst = 0.0
for tick in 1...120 { clock += 0.5; bar.show(50 + Double(tick) * 0.5 + (tick % 7 == 0 ? 0.2 : 0), of: 200, isMoving: true, color: "pink"); worst = max(worst, abs(width() - (50 + Double(tick) * 0.5) * 2)) }
check(bar.fill.adds == adds, "a minute of ordinary ticks starts nothing again: \(bar.fill.adds - adds)"); check(worst < 0.5, "never off by half a point: \(worst)")
// Between two ticks it has moved.
let w = width(); clock += 0.1; check(width() > w && near(width() - w, 0.2, 0.01), "moves between the ticks")
// Hovering makes it thicker: same place, nothing restarted.
let n = bar.fill.adds; bar.bounds.size.height = 7; bar.layout(); check(bar.fill.adds == n && bar.fill.bounds.height == 7 && near(width(), w + 0.2), "thicker, undisturbed")
// Skipping ahead slides there
clock += 0.4; let old = width(); bar.show(150, of: 200, isMoving: true, color: "pink"); check(near(width(), old), "begins where it was"); clock += 0.14; check(width() > old + 30 && width() < 299, "on its way"); clock += 0.14; check(near(width(), 300.56, 0.8), "there after 0.28 s: \(width())"); clock += 5; check(near(width(), 310.56, 0.8), "and carries on")
// Pause and play
bar.show(155.28, of: 200, isMoving: false, color: "pink"); let p = width(); clock += 30; check(near(p, 310.56) && width() == p, "stands still when paused"); bar.show(155.28, of: 200, isMoving: true, color: "pink"); clock += 1; check(near(width(), 312.56), "goes on from there")
// Dragging follows at once
for f in stride(from: 20.0, to: 180, by: 7) { bar.show(f, of: 200, isMoving: false, color: "pink"); check(near(width(), f * 2, 0.01), "under the finger") }
// The island gets wider, the window goes away and comes back
bar.show(100, of: 200, isMoving: true, color: "pink"); clock += 10; bar.bounds.size.width = 600; bar.layout(); check(near(width(), 330), "wider: \(width())"); bar.fill.anim = nil; clock += 10; bar.viewDidMoveToWindow(); check(near(width(), 360), "back in its window")
// The end, another song, and no length at all
clock += 200; check(near(width(), 600), "full at the end"); bar.show(200, of: 200, isMoving: true, color: "pink"); check(near(width(), 600), "stays full"); bar.show(0, of: 180, isMoving: true, color: "blue"); check(near(width(), 0) && bar.fill.backgroundColor == "blue", "next song from the start, without sliding back"); bar.show(5, of: 0, isMoving: true, color: "blue"); check(width() == 0, "no length, no bar")
// The swelling that shows where the pointer is behind the camera: never past the straight part of the edge, and it goes along without a jump.
var past = false, jump = 0.0, narrow = false
for edge in stride(from: 32.0, through: 420, by: 7.7) {
    var before: (Double, Double, Double)?
    for x in stride(from: -260.0, through: 260, by: 0.5) {
        guard let p = Swelling.place(CGFloat(x), on: CGFloat(edge)) else { narrow = true; continue }
        let (m, l, r) = (Double(p.x), Double(p.left), Double(p.right))
        if m - l < -edge / 2 - 0.001 || m + r > edge / 2 + 0.001 || l < 15.99 || r < 15.99 { past = true }
        if let b = before { jump = max(jump, abs(m - b.0), abs(l - b.1), abs(r - b.2)) }
        before = (m, l, r)
    }
}
check(!past && !narrow, "stays between the corners"); check(jump <= 0.501, "without a jump: \(jump)")
if let p = Swelling.place(0, on: 154.4) { check(p.x == 0 && p.left == 42 && p.right == 42, "even on both sides in the middle") }
if let p = Swelling.place(90, on: 154.4) { check(near(Double(p.x), 61.2, 0.01) && p.right == 16 && p.left == 42, "squeezed at the corner") }
check(Swelling.place(0, on: 31) == nil, "nothing where there's no room")
print("\(ran - bad)/\(ran) passed")
