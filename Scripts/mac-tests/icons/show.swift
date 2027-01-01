import AppKit
// show <out.png> <side> <app or picture>…: each one on a light and a dark ground, apps in small sizes too.
let a = CommandLine.arguments, side = CGFloat(Double(a[2])!), list = Array(a[3...])
let cell = side + 24, w = cell * CGFloat(list.count) + 24, h = side + 112
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w) * 2, pixelsHigh: Int(h) * 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: w, height: h * 2)
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
for (row, ground) in [NSColor(white: 0.93, alpha: 1), NSColor(white: 0.12, alpha: 1)].enumerated() {
    let y0 = h * CGFloat(1 - row)
    ground.setFill(); NSRect(x: 0, y: y0, width: w, height: h).fill()
    for (i, path) in list.enumerated() {
        guard let image = path.hasSuffix(".app") ? NSWorkspace.shared.icon(forFile: path) : NSImage(contentsOfFile: path) else { print("no picture", path); continue }
        let x0 = 24 + cell * CGFloat(i)
        image.draw(in: NSRect(x: x0, y: y0 + 88, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
        guard path.hasSuffix(".app") else { continue }
        var x = x0
        for s: CGFloat in [64, 32, 16] { image.draw(in: NSRect(x: x, y: y0 + 12, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 1); x += s + 12 }
    }
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[1]))
