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
for edge in stride(from: 52.0, through: 420, by: 7.7) {
    var before: (Double, Double, Double)?
    for x in stride(from: -260.0, through: 260, by: 0.5) {
        guard let p = Swelling.place(CGFloat(x), on: CGFloat(edge)) else { narrow = true; continue }
        let (m, l, r) = (Double(p.x), Double(p.left), Double(p.right))
        if m - l < -edge / 2 - 0.001 || m + r > edge / 2 + 0.001 || l < 25.99 || r < 25.99 { past = true }
        if let b = before { jump = max(jump, abs(m - b.0), abs(l - b.1), abs(r - b.2)) }
        before = (m, l, r)
    }
}
check(!past && !narrow, "stays between the corners"); check(jump <= 0.501, "without a jump: \(jump)")
if let p = Swelling.place(0, on: 154.4) { check(p.x == 0 && p.left == 42 && p.right == 42, "even on both sides in the middle") }
if let p = Swelling.place(90, on: 154.4) { check(near(Double(p.x), 51.2, 0.01) && near(Double(p.right), 26, 0.01) && p.left == 42, "squeezed at the corner") }
check(Swelling.place(0, on: 51) == nil, "nothing where there's no room")
// Passing by the notch or reaching for it. The notch is `wide`, 36 high; the pointer is at `path(t)`, y from the top of the screen.
func opens(_ wide: Double, rate: Double = 90, busy: ClosedRange<Double>? = nil, _ path: (Double) -> (Double, Double)) -> Double? {
    func at(_ t: Double) -> CGPoint { let p = path((t * rate).rounded(.down) / rate); return CGPoint(x: p.0, y: max(p.1, 0)) }
    func isIn(_ p: CGPoint) -> Bool { abs(Double(p.x)) < wide / 2 && p.y < 36 }
    var pace = PointerPace(), next: Double?, left = 0, handled = 0, t = 0.0
    while t < 4 {
        t += 0.001
        if let busy, busy.contains(t) { continue }
        // What it decides comes first, as when both are waiting after a busy moment.
        if let due = next, t >= due {
            next = nil
            if isIn(at(t)) { if left > 0, pace.isPassing(at(t), at: t) { (next, left) = (t + 0.045, left - 1) } else { return t } }
        }
        while Double(handled + 1) / rate <= t {
            handled += 1; let moment = Double(handled) / rate, p = at(moment + 0.0001); pace.move(to: p, at: moment)
            if isIn(p) { if next == nil { (next, left) = (t + 0.12, 20) } } else { next = nil }
        }
    }
    return nil
}
var opened: [String] = []
for wide in [185.0, 250, 330] { for rate in [60.0, 90, 125] { for speed in stride(from: 380.0, through: 6000, by: 90) {
    if let t = opens(wide, rate: rate, { (-700 + speed * $0, 12 + 1.5 * sin($0 * 9)) }) { opened.append("\(Int(wide)) wide, \(Int(speed)) pt/s at \(Int(rate)) Hz after \(t)") }
} } }
check(opened.isEmpty, "going along the menu bar never opens it: \(opened.prefix(4))")
/// From one place to another in `s` seconds, slowing down at the end, and stays there.
func reach(_ a: (Double, Double), _ b: (Double, Double), _ s: Double) -> (Double) -> (Double, Double) { { t in let e = 1 - pow(1 - min(t / s, 1), 3); return (a.0 + (b.0 - a.0) * e, a.1 + (b.1 - a.1) * e) } }
var late = 0.0, early = 9.0, never = 0
for (a, b, s) in [((20.0, 420.0), (10.0, 14.0), 0.3), ((-500, 420), (0, -60), 0.4), ((640, 700), (30, 4), 0.5), ((-420, 10), (-20, 12), 0.35), ((300, 12), (60, 12), 0.25), ((0, 60), (0, 20), 0.2)] {
    guard let t = opens(185, reach(a, b, s)) else { never += 1; continue }; late = max(late, t - s); early = min(early, t)
}
check(never == 0 && late < 0.13, "reaching for it opens it as soon as you're there: \(late) s after, \(never) not")
check((opens(185) { (-60 + 120 * $0, 14) } ?? 9) < 0.15, "a slow pointer isn't kept waiting")
check(opens(185, busy: 0.62...0.75, { (-700 + 1000 * $0, 12) }) == nil, "nor does a busy moment make it open")
// A bubble that splits off: it grows all the way, never jumps, holds on by its neck while it's near, and has let go of it before it's at rest.
var shrinks = 0, stuck = 0, loose = 0, odd = 0, wide = 0.0
for d in stride(from: 18.0, through: 70, by: 4) { for wall in [6.0, 8, 10, 14] { for corner in [0.0, 6, 9, 15, 40] {
    let drop = Droplet(diameter: d, wall: wall, corners: (0, corner)); var before = (-99.0, 0.0), waist = 999.0
    for p in stride(from: 0.0, through: 1.0, by: 0.005) {
        let middle = Double(drop.middle(p)), radius = d / 2 * Double(drop.scale(p)), gap = middle - radius
        if middle <= before.0 || radius < before.1 { shrinks += 1 }
        if p > 0 { wide = max(wide, middle - before.0) }
        before = (middle, radius)
        let neck = drop.neck(p)
        if p >= 0.985, neck != nil { stuck += 1 }
        if gap > 0, gap < min(d / 2 * 0.62, wall - 1.6) - 0.05 {
            guard let neck else { loose += 1; continue }
            // It gets thinner and thinner, joins the drop on its edge, and starts inside what it leaves.
            let on = hypot(Double(neck.topJoin.x) - middle, Double(neck.topJoin.y)), thin = Double(neck.bottomBend.y)
            if thin > waist || abs(on - radius) > 0.01 || neck.top.x > -0.99 || neck.bottom.x > -0.99 || !neck.bottom.x.isFinite || neck.bottomJoin.y != -neck.topJoin.y { odd += 1 }
            waist = thin
        }
    }
} } }
check(shrinks == 0 && wide < 0.6, "out and larger in one go: \(shrinks), \(wide)"); check(stuck == 0, "it lets go: \(stuck)"); check(loose == 0, "not before it's far enough: \(loose)"); check(odd == 0, "a neck that thins and fits: \(odd)")
// The row of tabs: only whole ones, never too narrow to hit, and the marker is always in view.
var narrowTab = 0, tooWide = 0, lost = 0, half = 0, hop = 0.0, wrong = 0, twice = 0
for count in 1...21 { for space in stride(from: 40.0, through: 420, by: 3.5) {
    let row = TabRow(count: count, room: CGFloat(space)), last = count - row.shown
    if row.segment < 16.5 { narrowTab += 1 }
    if Double(row.segment) * Double(row.shown) > space + 0.001 || row.shown > count || row.shown < 1 { tooWide += 1 }
    var first: CGFloat = 0
    for way in [Array(0..<count), Array((0..<count).reversed()), [0, count - 1, count / 2, 0]] { for x in way {
        first = row.first(for: CGFloat(x), from: first)
        if first != first.rounded() { half += 1 }
        if CGFloat(x) < first || CGFloat(x) + 1 > first + CGFloat(row.shown) { lost += 1 }
        if row.shown > 2, (x > 0 && CGFloat(x - 1) < first) || (x < count - 1 && CGFloat(x + 2) > first + CGFloat(row.shown)) { lost += 1 }
        if row.first(for: CGFloat(x), from: first) != first { twice += 1 }
        for i in 0..<count { let seen = row.presence(of: i, first: first); if seen != (i >= Int(first) && i < Int(first) + row.shown ? 1 : 0) { half += 1 } }
        for k in 0..<row.shown where row.index(at: (CGFloat(k) + 0.5) * row.segment, first: first) != Int(first) + k { wrong += 1 }
    } }
    if row.index(at: -1, first: first) != nil || row.index(at: row.segment * CGFloat(row.shown) + 0.5, first: first) != nil { wrong += 1 }
    // Two fingers run along it and back: the row glides, it never hops.
    first = 0; var was = first
    for x in Array(stride(from: 0.0, through: Double(count - 1), by: 0.05)) + Array(stride(from: Double(count - 1), through: 0, by: -0.05)) { first = row.first(for: CGFloat(x), from: first); hop = max(hop, Double(abs(first - was))); was = first; if first < 0 || first > CGFloat(last) { lost += 1 } }
} }
check(narrowTab == 0, "every tab wide enough: \(narrowTab)"); check(tooWide == 0, "never wider than its space: \(tooWide)"); check(lost == 0, "the marker and its neighbours in view: \(lost)"); check(half == 0, "whole tabs at rest: \(half)"); check(wrong == 0, "what you hit is what you see: \(wrong)"); check(twice == 0, "asked twice, the same: \(twice)"); check(hop <= 0.0501, "glides: \(hop)")
check(TabRow(count: 9, room: 156.5).shown == 9 && TabRow(count: 11, room: 156.5).shown == 8, "nine fit beside the notch of a small island, of eleven eight do")
// To the right of the notch: never more than there's room for.
var over = 0, unnamed = 0, cut = 0
for full in [75.0, 137] { for short in [60.0, 77] { for badges in [0.0, 14, 33] { for weather in [0.0, 41, 52] { for battery in [0.0, 24] { for percent in [0.0, 38] { for room in stride(from: 104.0, through: 560, by: 0.5) {
    let w = HeaderPlan.Widths(full: CGFloat(full), short: CGFloat(short), small: CGFloat(short * 0.79), badges: CGFloat(badges), weather: CGFloat(weather), battery: CGFloat(battery), percent: CGFloat(battery == 0 ? 0 : percent)), plan = HeaderPlan.fitting(CGFloat(room), w)
    if Double(plan.width(w)) > room { over += 1 }
    // The longest name, as it's written, fits into what's left for it.
    if plan.nameRoom(CGFloat(room), w) < (plan.name == .full ? w.full : plan.name == .short ? w.short : plan.name == .small ? w.small : 0) { cut += 1 }
    if room > 430, plan.name != .full || !plan.weather || !plan.percent || !plan.search || !plan.pin { unnamed += 1 }
} } } } } } }
check(over == 0, "fits: \(over)"); check(cut == 0, "no name loses its end: \(cut)"); check(unnamed == 0, "with room for everything, everything's there: \(unnamed)")
// 600 points wide on a MacBook, with the weather and the battery.
let small = HeaderPlan.fitting(181.5, .init(full: 75, short: 60, small: 47, weather: 41, battery: 24))
check(small.name == .short && small.weather && !small.search, "a small island with the weather: \(small)")
// (As wide as macOS draws them: "Clipboard", "Dashboard" and "Screen Time", beside 28° and the battery.)
for room in [179.0, 181.5] { for name in [62.0, 69, 80] { let plan = HeaderPlan.fitting(CGFloat(room), .init(full: 137, short: CGFloat(name), small: (CGFloat(name) * 0.79).rounded(.up), weather: 44, battery: 25)); check((plan.name == .short || plan.name == .small) && plan.weather, "no page loses its name on it: \(room), \(name), \(plan)") } }
check(HeaderPlan.fitting(240, .init(full: 137, short: 80, small: 63, weather: 44, battery: 25)).name == .short, "and none is small where there's room")
let smallPercent = HeaderPlan.fitting(181.5, .init(full: 75, short: 60, small: 47, weather: 41, battery: 24, percent: 38))
check(smallPercent.name == .none && smallPercent.weather && smallPercent.percent && smallPercent.search, "and with the percentage: \(smallPercent)")
print("\(ran - bad)/\(ran) passed")
