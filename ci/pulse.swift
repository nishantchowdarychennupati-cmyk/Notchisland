// Test only. pulse <x> <y> <width> <height> <seconds>: a strip (from the top left of the screen) with a black dot that goes along it, moved
// 60 times a second. Filmed beside something of NotchIsland's: when both stand still, it's the test Mac that can't keep up.
import AppKit
let a = CommandLine.arguments.dropFirst().compactMap(Double.init), app = NSApplication.shared; app.setActivationPolicy(.accessory)
let top = NSScreen.screens[0].frame.height, box = NSRect(x: a[0], y: top - a[1] - a[3], width: a[2], height: a[3])
let window = NSWindow(contentRect: box, styleMask: .borderless, backing: .buffered, defer: false); window.level = .init(1000); window.backgroundColor = .white; window.ignoresMouseEvents = true; window.hasShadow = false
let view = NSView(frame: NSRect(origin: .zero, size: box.size)); view.wantsLayer = true; window.contentView = view
let dot = CALayer(); dot.backgroundColor = .black; dot.frame = CGRect(x: 0, y: 0, width: 6, height: a[3]); view.layer!.addSublayer(dot); window.orderFrontRegardless()
let start = CACurrentMediaTime()
let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in
    let t = CACurrentMediaTime() - start; if t > a[4] { exit(0) }
    CATransaction.begin(); CATransaction.setDisableActions(true); dot.frame.origin.x = (t * 60).truncatingRemainder(dividingBy: a[2] - 6); CATransaction.commit()
}
RunLoop.main.add(timer, forMode: .common); app.run()
