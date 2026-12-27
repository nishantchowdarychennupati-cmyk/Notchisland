// Test only: moves the real pointer, presses, drags, turns the wheel and swipes with "two fingers".
import AppKit
let a = CommandLine.arguments, src = CGEventSource(stateID: .hidSystemState)
func n(_ i: Int) -> Double { i < a.count ? Double(a[i]) ?? 0 : 0 }
var here: CGPoint { CGEvent(source: nil)?.location ?? .zero }
func post(_ t: CGEventType, _ p: CGPoint, _ b: CGMouseButton = .left) { CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: b)?.post(tap: .cghidEventTap) }
func glide(to end: CGPoint, _ seconds: Double, _ type: CGEventType) {
    let start = here, steps = max(Int(seconds * 90), 1)
    for i in 1...steps {
        let t = Double(i) / Double(steps), e = t * t * (3 - 2 * t)
        post(type, CGPoint(x: start.x + (end.x - start.x) * e, y: start.y + (end.y - start.y) * e))
        usleep(useconds_t(seconds / Double(steps) * 1_000_000))
    }
}
/// A trackpad scroll in points with its phases, as two fingers make it (positive moves the content down).
func fingers(_ dx: Double, _ dy: Double, _ seconds: Double) {
    let steps = max(Int(seconds * 60), 2)
    for i in 0...(steps + 1) {
        guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0) else { return }
        e.location = here
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: i == 0 ? 1 : (i > steps ? 4 : 2))
        if i > 0 && i <= steps {
            for (field, value) in [(CGEventField.scrollWheelEventPointDeltaAxis1, dy / Double(steps)), (.scrollWheelEventPointDeltaAxis2, dx / Double(steps))] { e.setDoubleValueField(field, value: value) }
            e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy / Double(steps) / 10); e.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx / Double(steps) / 10)
        }
        e.post(tap: .cghidEventTap); usleep(16_000)
    }
}
switch a[1] {
case "move": glide(to: CGPoint(x: n(2), y: n(3)), max(n(4), 0.02), .mouseMoved)
case "key":
    var f: CGEventFlags = []
    if CommandLine.arguments.count > 3 { let m = CommandLine.arguments[3]; if m.contains("c") { f.insert(.maskControl) }; if m.contains("o") { f.insert(.maskAlternate) }; if m.contains("m") { f.insert(.maskCommand) } }
    for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(n(2)), keyDown: down)!; e.flags = f; e.post(tap: .cghidEventTap); usleep(40_000) }
case "click": post(.leftMouseDown, here); usleep(70_000); post(.leftMouseUp, here)
case "middle": post(.otherMouseDown, here, .center); usleep(60_000); post(.otherMouseUp, here, .center)
case "drag": post(.leftMouseDown, here); usleep(60_000); glide(to: CGPoint(x: here.x + n(2), y: here.y + n(3)), max(n(4), 0.1), .leftMouseDragged); usleep(80_000); post(.leftMouseUp, here)
case "hold": post(.leftMouseDown, here); usleep(useconds_t(n(2) * 1_000_000)); post(.leftMouseUp, here)
case "wheel": for _ in 0..<max(Int(n(3)), 1) { CGEvent(scrollWheelEvent2Source: src, units: .line, wheelCount: 1, wheel1: Int32(n(2)), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); usleep(130_000) }
case "smooth":  // a mouse with smooth scrolling: many small movements, no beginning or end
    for _ in 0..<Int(max(n(3), 1)) {
        guard let e = CGEvent(scrollWheelEvent2Source: src, units: .pixel, wheelCount: 1, wheel1: Int32(n(2)), wheel2: 0, wheel3: 0) else { break }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); e.post(tap: .cghidEventTap); usleep(12_000)
    }
case "fingers": fingers(n(2), n(3), n(4))
case "bigscreen":  // the size a 15-inch MacBook Air uses, or the nearest there is
    let d = CGMainDisplayID(), all = CGDisplayCopyAllDisplayModes(d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
    print(Set(all.map { "\($0.width)x\($0.height)" }).sorted().joined(separator: " "))
    if let best = all.min(by: { abs($0.width - 1710) + abs($0.height - 1107) < abs($1.width - 1710) + abs($1.height - 1107) }) {
        var c: CGDisplayConfigRef?; CGBeginDisplayConfiguration(&c); CGConfigureDisplayWithDisplayMode(c, d, best, nil); print(best.width, best.height, CGCompleteDisplayConfiguration(c, .permanently).rawValue)
    }
case "size": let f = NSScreen.main!.frame; print(Int(f.width), Int(f.height), AXIsProcessTrusted() ? "trusted" : "untrusted")
default: break
}
usleep(30_000)
