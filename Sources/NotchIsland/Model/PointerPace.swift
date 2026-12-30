import Foundation

/// How fast the pointer goes, and which way: to tell reaching for the notch from passing by it.
struct PointerPace {
    private var point = CGPoint.zero, time: TimeInterval = 0
    /// Points per second, sideways and up or down.
    private var across: CGFloat = 0, down: CGFloat = 0

    mutating func move(to now: CGPoint, at moment: TimeInterval) {
        let passed = CGFloat(moment - time)
        if passed > 0.001 {
            let x = (now.x - point.x) / passed, y = (now.y - point.y) / passed
            // After a pause the first step covers a long wait, so its speed is already low.
            (across, down) = passed > 0.12 ? (x, y) : ((across + x) / 2, (down + y) / 2)
        }
        (point, time) = (now, moment)
    }

    /// It's on its way to something else: it's racing, or going straight along the menu bar.
    func isPassing(_ now: CGPoint, at moment: TimeInterval) -> Bool {
        // (After a busy moment its latest steps have yet to be handled.)
        if hypot(now.x - point.x, now.y - point.y) > 8 { return true }
        guard moment - time < 0.05 else { return false }
        return hypot(across, down) > 700 || (abs(across) > 350 && abs(across) > 3 * abs(down))
    }
}
