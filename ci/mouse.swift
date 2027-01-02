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
/// Every key let go: otherwise the Mac goes on believing that ⌘ is held down, and the island lets clicks through.
func letGo() { let e = CGEvent(keyboardEventSource: src, virtualKey: 55, keyDown: false)!; e.type = .flagsChanged; e.flags = []; e.post(tap: .cghidEventTap); usleep(30_000) }
switch a[1] {
case "flags": print("held:", NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
case "front": print(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nobody")
case "bar":  // whose menus are up there, and who has the keyboard, each time one of them changes, for n(2) seconds
    let begun = Date(); var was = ""
    while Date().timeIntervalSince(begun) < n(2) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        let now = "\(NSWorkspace.shared.menuBarOwningApplication?.localizedName ?? "nobody")/\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nobody")"
        if now != was { print(String(format: "%.2f", Date().timeIntervalSince(begun)), now); fflush(stdout); was = now }
    }
case "order":  // for n(2) seconds: the windows in front, the first three, each time that changes
    let begun = Date(); var was = ""
    while Date().timeIntervalSince(begun) < n(2) {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let now = all.filter { ($0[kCGWindowLayer as String] as? Int) == 0 && (($0[kCGWindowBounds as String] as? [String: Double])?["Height"] ?? 0) > 100 }.prefix(3).map { $0[kCGWindowOwnerName as String] as? String ?? "?" }.joined(separator: ", ")
        if now != was { print(String(format: "%.3f", Date().timeIntervalSince(begun)), now); fflush(stdout); was = now }
        usleep(8_000)
    }
case "move": glide(to: CGPoint(x: n(2), y: n(3)), max(n(4), 0.02), .mouseMoved)
case "key":
    var f: CGEventFlags = []
    if CommandLine.arguments.count > 3 { let m = CommandLine.arguments[3]; if m.contains("c") { f.insert(.maskControl) }; if m.contains("o") { f.insert(.maskAlternate) }; if m.contains("m") { f.insert(.maskCommand) }; if m.contains("s") { f.insert(.maskShift) } }
    // (As a real keyboard says it of the arrows.)
    if (123...126).contains(Int(n(2))) { f.formUnion([.maskNumericPad, .maskSecondaryFn]) }
    for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(n(2)), keyDown: down)!; e.flags = f; e.post(tap: .cghidEventTap); usleep(40_000) }
    letGo()
case "holdkey":  // key n(2) held down for n(3) seconds, repeating as a real one does; with "m" ⌘ goes down before it and up after it
    let with = a.count > 4 && a[4].contains("m"), flags: CGEventFlags = with ? .maskCommand : []
    func send(_ code: CGKeyCode, _ down: Bool, _ flags: CGEventFlags, again: Bool = false, modifier: Bool = false) {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
        if modifier { e.type = .flagsChanged }; e.flags = flags; if again { e.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }; e.post(tap: .cghidEventTap)
    }
    if with { send(55, true, flags, modifier: true); usleep(40_000) }
    let end = Date().addingTimeInterval(n(3)); send(CGKeyCode(n(2)), true, flags); usleep(useconds_t(min(0.4, n(3)) * 1_000_000))
    while Date() < end { send(CGKeyCode(n(2)), true, flags, again: true); usleep(83_000) }
    send(CGKeyCode(n(2)), false, flags); usleep(20_000); if with { send(55, false, [], modifier: true) }; usleep(30_000)
case "keydown", "keyup": CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(n(2)), keyDown: a[1] == "keydown")?.post(tap: .cghidEventTap); usleep(60_000)
case "type":  // letters, whatever the keyboard's layout
    for letter in CommandLine.arguments[2] { for down in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)!; var u = Array(String(letter).utf16); e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u); e.post(tap: .cghidEventTap); usleep(18_000) } }
case "appear":  // for n(2) seconds: when windows come and go, and whose they are
    var before = Set<String>(); let begun = Date()
    while Date().timeIntervalSince(begun) < n(2) {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let now = Set(all.compactMap { w -> String? in
            guard let owner = w[kCGWindowOwnerName as String] as? String, let box = w[kCGWindowBounds as String] as? [String: Double], let wide = box["Width"], let high = box["Height"], high > 60 else { return nil }
            return "\(owner) \(Int(wide))x\(Int(high))"
        })
        let at = String(format: "%.2f", Date().timeIntervalSince(begun))
        for o in now.subtracting(before).sorted() { print("+" + at, o) }
        for o in before.subtracting(now).sorted() { print("-" + at, o) }
        before = now; usleep(40_000)
    }
case "click": post(.leftMouseDown, here); usleep(70_000); post(.leftMouseUp, here)
case "escape": for d in [true, false] { CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: d)?.post(tap: .cghidEventTap); usleep(30_000) }
case "paste": for d in [true, false] { let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: d)!; e.flags = .maskCommand; e.post(tap: .cghidEventTap); usleep(30_000) }; letGo()
case "taps":  // how many keyboard taps the process n(2) has, and whether they're on
    var count: UInt32 = 0; CGGetEventTapList(0, nil, &count); var list = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count) + 4); CGGetEventTapList(UInt32(list.count), &list, &count)
    print(list.prefix(Int(count)).filter { $0.tappingProcess == pid_t(n(2)) }.map { "tap \($0.eventsOfInterest) \($0.enabled ? "on" : "off")" }.joined(separator: ", "), "·")
case "calm": print("reduce motion", NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "reduce transparency", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
case "ua":  // macOS's own display settings (more contrast, less transparency), by the names of its functions: on or off
    let kit = dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess", RTLD_NOW)
    for name in a[2].split(separator: ",") where a[2] != "-" {
        if let function = dlsym(kit, String(name)) { unsafeBitCast(function, to: (@convention(c) (Bool) -> Void).self)(a[3] == "1"); print("called", name, a[3]) } else { print("no", name) }
    }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
    print("contrast", NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, "less transparency", NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
case "down": post(.leftMouseDown, here); usleep(120_000)
case "dragto": glide(to: CGPoint(x: n(2), y: n(3)), max(n(4), 0.1), .leftMouseDragged)
case "up": post(.leftMouseUp, here); usleep(60_000)
case "right": post(.rightMouseDown, here, .right); usleep(70_000); post(.rightMouseUp, here, .right)
case "option": let e = CGEvent(keyboardEventSource: src, virtualKey: 58, keyDown: a[2] == "down")!; e.type = .flagsChanged; e.flags = a[2] == "down" ? .maskAlternate : []; e.post(tap: .cghidEventTap)
case "shift": let e = CGEvent(keyboardEventSource: src, virtualKey: 56, keyDown: a[2] == "down")!; e.type = .flagsChanged; e.flags = a[2] == "down" ? .maskShift : []; e.post(tap: .cghidEventTap); usleep(60_000)
case "clip":  // the picture on the clipboard, written to a file
    if let d = NSPasteboard.general.data(forType: .png) { try? d.write(to: URL(fileURLWithPath: a[2])); print("a picture,", d.count / 1024, "KB,", NSPasteboard.general.types?.map(\.rawValue) ?? []) } else { print("no picture:", NSPasteboard.general.types?.map(\.rawValue) ?? []) }
case "setclip": NSPasteboard.general.clearContents(); print(NSPasteboard.general.setData(try! Data(contentsOf: URL(fileURLWithPath: a[2])), forType: .png))
case "double": for i in 1...2 { for t in [CGEventType.leftMouseDown, .leftMouseUp] { let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: here, mouseButton: .left)!; e.setIntegerValueField(.mouseEventClickState, value: Int64(i)); e.post(tap: .cghidEventTap); usleep(45_000) } }
case "rows":  // how bright every row of a picture is between x = n(3) and n(4), rows n(5) to n(6): who draws a line there?
    let r = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))!
    print((Int(n(5))..<min(Int(n(6)), r.pixelsHigh)).map { y in let all = (Int(n(3))..<Int(n(4))).map { x -> CGFloat in let c = r.colorAt(x: x, y: y)!; return (c.redComponent + c.greenComponent + c.blueComponent) * 85 }; return String(format: "%.0f", all.reduce(0, +) / CGFloat(all.count)) }.joined(separator: " "))
case "wallpaper":
    let light = CommandLine.arguments.count > 2
    let size = NSSize(width: 1920, height: 1200), image = NSImage(size: size, flipped: false) { box in
        if light {  // like a plastered wall
            NSColor(red: 0.80, green: 0.77, blue: 0.69, alpha: 1).setFill(); box.fill(); srand48(3)
            for _ in 0..<9000 { NSColor(white: drand48() < 0.5 ? 0 : 1, alpha: 0.035).setFill(); NSRect(x: drand48() * 1920, y: drand48() * 1200, width: 3 + drand48() * 14, height: 2 + drand48() * 5).fill() }
            return true }
        NSGradient(colorsAndLocations: (NSColor(red: 0.99, green: 0.62, blue: 0.42, alpha: 1), 0), (NSColor(red: 0.93, green: 0.33, blue: 0.5, alpha: 1), 0.35), (NSColor(red: 0.42, green: 0.3, blue: 0.85, alpha: 1), 0.7), (NSColor(red: 0.16, green: 0.45, blue: 0.95, alpha: 1), 1))!.draw(in: box, angle: 62)
        for i in 0..<7 { NSColor(white: 1, alpha: 0.07).setFill(); NSBezierPath(ovalIn: NSRect(x: CGFloat(i * 290 - 120), y: CGFloat((i * 397) % 900), width: 520, height: 520)).fill() }
        return true }
    let file = URL(fileURLWithPath: NSHomeDirectory() + (light ? "/Pictures/wall-light.png" : "/Pictures/wall.png")); try? NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: file)
    for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(file, for: s) }; print("wallpaper")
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
case "mode":  // the nth resolution the display has, by width; without a number: how many there are
    let id = CGMainDisplayID(), all = (CGDisplayCopyAllDisplayModes(id, nil) as! [CGDisplayMode]).filter { $0.isUsableForDesktopGUI() && $0.width >= 1024 }.sorted { ($0.width, $0.height) < ($1.width, $1.height) }
    if CommandLine.arguments.count < 3 { print(all.count, all.map { "\($0.width)x\($0.height)" }.joined(separator: " ")) } else { let m = all[min(Int(n(2)), all.count - 1)]; print(CGDisplaySetDisplayMode(id, m, nil).rawValue, m.width, m.height) }
case "wiggle":  // into the notch and out of it, n(2) times, at uneven speeds
    let f = NSScreen.main!.frame, mid = f.width / 2; srand48(7)
    for i in 0..<Int(n(2)) { glide(to: CGPoint(x: mid + CGFloat(drand48() * 120 - 60), y: 6), 0.03 + drand48() * 0.12, .mouseMoved); usleep(UInt32(20_000 + drand48() * 220_000)); glide(to: CGPoint(x: mid + CGFloat(i % 2 == 0 ? 420 : -420), y: 260), 0.03 + drand48() * 0.1, .mouseMoved); usleep(UInt32(drand48() * 160_000)) }
case "storm":  // n(2) quick clicks where the pointer is
    for _ in 0..<Int(n(2)) { post(.leftMouseDown, here); usleep(18_000); post(.leftMouseUp, here); usleep(45_000) }
case "service":  // as if it had been chosen from the Services menu, for the files that follow
    let board = NSPasteboard(name: NSPasteboard.Name("notchisland-test")); board.clearContents(); board.writeObjects(CommandLine.arguments.dropFirst(3).map { NSURL(fileURLWithPath: $0) })
    print(NSPerformService(CommandLine.arguments[2], board))
case "pane":  // a plain window of the test's own: level, x, y from the top, width, height, filled, with a shadow, seconds. Does macOS draw its line for it?
    NSApplication.shared.setActivationPolicy(.accessory)
    let all = NSScreen.screens[0].frame, p = NSPanel(contentRect: NSRect(x: n(3), y: all.maxY - n(4) - n(6), width: n(5), height: n(6)), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isOpaque = n(7) == 1; p.backgroundColor = n(7) == 1 ? NSColor(white: 0.2, alpha: 1) : .clear; p.hasShadow = n(8) == 1; p.level = NSWindow.Level(rawValue: Int(n(2))); p.collectionBehavior = [.canJoinAllSpaces, .stationary]; p.ignoresMouseEvents = true
    p.setFrameOrigin(NSPoint(x: n(3), y: all.maxY - n(4) - n(6))); p.orderFrontRegardless(); print("pane", Int(all.maxY - p.frame.maxY), p.level.rawValue); fflush(stdout)
    RunLoop.main.run(until: Date(timeIntervalSinceNow: n(9)))
case "tops":  // every window at the top of the screen, whoever's it is: name, level, place, how see-through
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
        let b = w[kCGWindowBounds as String] as! [String: Double]; guard b["Y"]! < 50, b["Width"]! > 300 else { continue }
        print("\(w[kCGWindowLayer as String]!) \(w[kCGWindowOwnerName as String] ?? "") '\(w[kCGWindowName as String] ?? "")' \(Int(b["X"]!)),\(b["Y"]!) \(Int(b["Width"]!))x\(b["Height"]!) alpha \(w[kCGWindowAlpha as String] ?? "")")
    }
case "size": let f = NSScreen.screens[0].frame; print(Int(f.width), Int(f.height), AXIsProcessTrusted() ? "trusted" : "untrusted")
default: break
}
usleep(30_000)
