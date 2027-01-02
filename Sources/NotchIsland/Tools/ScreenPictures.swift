import AppKit
import ScreenCaptureKit
import SwiftUI

/// Pictures of the screen without NotchIsland in them.
enum ScreenPicture {
    static func isAllowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        PermissionCenter.shared.ask(.screenRecording)
        Toolbox.shared.say("hand.raised.fill", "Allow Screen Recording first", for: 4)
        return false
    }

    static func filter(_ screen: CGDirectDisplayID) async throws -> SCContentFilter {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen }) ?? content.displays.first else { throw CocoaError(.featureUnsupported) }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
    }

    /// `part` counts from the screen's top left corner, in points. Nil: all of it.
    static func take(_ filter: SCContentFilter, part: CGRect?, scale: CGFloat, pointer: Bool = false) async throws -> CGImage {
        let setup = SCStreamConfiguration(), size = part?.size ?? filter.contentRect.size
        if let part { setup.sourceRect = part }
        setup.width = max(Int((size.width * scale).rounded()), 2)
        setup.height = max(Int((size.height * scale).rounded()), 2)
        setup.showsCursor = pointer
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: setup)
    }

    /// Its pixels, four bytes each: red, green, blue and nothing.
    static func pixels(_ image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return bytes
    }

    static func grey(_ image: CGImage, width: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: width * image.height)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(data: raw.baseAddress, width: width, height: image.height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.interpolationQuality = .low
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: image.height))
        }
        return bytes
    }
}

// MARK: - Measuring

/// Measures whatever is on the screen: from the pointer to the next edge on all four sides, or a box you drag. A magnifier
/// shows the pixels and the colour. The screen stands still meanwhile, so menus and films can be measured, too.
final class ScreenRuler {
    static let shared = ScreenRuler()
    private var panel: OverlayPanel?

    func toggle() {
        if panel != nil { return stop() }
        guard ScreenPicture.isAllowed(), let screen = NSScreen.underPointer else { return }
        let id = screen.number, scale = screen.backingScaleFactor
        Task { @MainActor in
            guard let filter = try? await ScreenPicture.filter(id), let image = try? await ScreenPicture.take(filter, part: nil, scale: scale) else { return Toolbox.shared.say("exclamationmark.triangle.fill", "No picture of the screen") }
            let pixels = await Task.detached { ScreenPicture.pixels(image) }.value
            self.show(image, pixels, on: screen)
        }
    }

    private func show(_ image: CGImage, _ pixels: [UInt8], on screen: NSScreen) {
        guard panel == nil else { return }
        let panel = OverlayPanel(screen.frame, clicks: true)
        panel.takesKeys = true
        panel.contentView = RulerView(image, pixels, frame: NSRect(origin: .zero, size: screen.frame.size)) { [weak self] in self?.stop() }
        panel.acceptsMouseMovedEvents = true
        self.panel = panel
        panel.fade()
        panel.makeKey()
        panel.makeFirstResponder(panel.contentView)
    }

    private func stop() {
        let old = panel
        panel = nil
        old?.fadeOut(0.14)
    }
}

private final class RulerView: NSView {
    private let image: CGImage, pixels: [UInt8], done: () -> Void
    private var at = NSPoint.zero, start: NSPoint?
    private var scale: CGFloat { CGFloat(image.width) / bounds.width }
    /// How different a pixel has to be to count as an edge.
    private var care = 12
    private let drawing = CALayer()
    private let note = CATextLayer()

    init(_ image: CGImage, _ pixels: [UInt8], frame: NSRect, done: @escaping () -> Void) {
        (self.image, self.pixels, self.done) = (image, pixels, done)
        super.init(frame: frame)
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resize
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        let words = HelpLabel("Click to copy the size · drag to measure a box · ↑↓ finer or coarser · esc when done")
        addSubview(words)
        words.frame.origin = NSPoint(x: (frame.width - words.frame.width) / 2, y: 40)
        at = window?.mouseLocationOutsideOfEventStream ?? NSPoint(x: NSEvent.mouseLocation.x - (NSScreen.underPointer?.frame.minX ?? 0), y: NSEvent.mouseLocation.y - (NSScreen.underPointer?.frame.minY ?? 0))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isFlipped: Bool { false }
    override var wantsUpdateLayer: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private func colour(_ x: Int, _ y: Int) -> (Int, Int, Int) {
        let i = (min(max(y, 0), image.height - 1) * image.width + min(max(x, 0), image.width - 1)) * 4
        return (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]))
    }
    private func place() -> (x: Int, y: Int) { (min(max(Int(at.x * scale), 0), image.width - 1), min(max(Int((bounds.height - at.y) * scale), 0), image.height - 1)) }

    /// How far it is to the next edge: left, right, up, down, in pixels.
    private func edges() -> (l: Int, r: Int, u: Int, d: Int) {
        let (x, y) = place(), here = colour(x, y)
        func same(_ x: Int, _ y: Int) -> Bool { let c = colour(x, y); return max(abs(c.0 - here.0), abs(c.1 - here.1), abs(c.2 - here.2)) <= care }
        var l = 0, r = 0, u = 0, d = 0
        while x - l - 1 >= 0, same(x - l - 1, y) { l += 1 }
        while x + r + 1 < image.width, same(x + r + 1, y) { r += 1 }
        while y - u - 1 >= 0, same(x, y - u - 1) { u += 1 }
        while y + d + 1 < image.height, same(x, y + d + 1) { d += 1 }
        return (l, r, u, d)
    }

    private static func words(_ pixels: CGFloat, _ scale: CGFloat) -> String { let v = pixels / scale; return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }

    override func draw(_ dirty: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let pink = NSColor(srgbRed: 1, green: 0.22, blue: 0.42, alpha: 1)
        var text: String
        if let start {
            let box = NSRect(x: min(start.x, at.x), y: min(start.y, at.y), width: abs(at.x - start.x), height: abs(at.y - start.y))
            pink.withAlphaComponent(0.14).setFill(); box.fill(using: .sourceOver)
            pink.setStroke(); let line = NSBezierPath(rect: box); line.lineWidth = 1; line.stroke()
            text = "\(Int(box.width.rounded())) × \(Int(box.height.rounded()))"
        } else {
            let (x, y) = place(), e = edges()
            let cx = (CGFloat(x) + 0.5) / scale, cy = bounds.height - (CGFloat(y) + 0.5) / scale
            let left = CGFloat(x - e.l) / scale, right = CGFloat(x + e.r + 1) / scale, top = bounds.height - CGFloat(y - e.u) / scale, bottom = bounds.height - CGFloat(y + e.d + 1) / scale
            context.setStrokeColor(pink.cgColor)
            context.setLineWidth(1)
            for (a, b) in [(CGPoint(x: left, y: cy), CGPoint(x: right, y: cy)), (CGPoint(x: cx, y: bottom), CGPoint(x: cx, y: top)), (CGPoint(x: left + 0.5, y: cy - 4), CGPoint(x: left + 0.5, y: cy + 4)),
                           (CGPoint(x: right - 0.5, y: cy - 4), CGPoint(x: right - 0.5, y: cy + 4)), (CGPoint(x: cx - 4, y: top - 0.5), CGPoint(x: cx + 4, y: top - 0.5)), (CGPoint(x: cx - 4, y: bottom + 0.5), CGPoint(x: cx + 4, y: bottom + 0.5))] {
                context.move(to: a); context.addLine(to: b)
            }
            context.strokePath()
            text = "\(Self.words(CGFloat(e.l + e.r + 1), scale)) × \(Self.words(CGFloat(e.u + e.d + 1), scale))"
        }
        drawLens(context, text)
    }

    private func drawLens(_ context: CGContext, _ text: String) {
        let side: CGFloat = 108, count = 13
        var origin = NSPoint(x: at.x + 22, y: at.y - side - 22 - 44)
        if origin.x + side > bounds.width - 8 { origin.x = at.x - side - 22 }
        if origin.y < 8 { origin.y = at.y + 22 }
        let whole = NSRect(x: origin.x, y: origin.y, width: side, height: side + 44), (x, y) = place()
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -3), blur: 14, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        NSColor(white: 0.07, alpha: 1).setFill()
        NSBezierPath(roundedRect: whole, xRadius: 16, yRadius: 16).fill()
        context.restoreGState()
        context.saveGState()
        NSBezierPath(roundedRect: whole, xRadius: 16, yRadius: 16).addClip()
        let cell = side / CGFloat(count), half = count / 2
        for row in 0..<count { for column in 0..<count {
            let px = x - half + column, py = y - half + row
            guard px >= 0, py >= 0, px < image.width, py < image.height else { continue }
            let c = colour(px, py)
            context.setFillColor(red: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1)
            context.fill(CGRect(x: origin.x + CGFloat(column) * cell, y: origin.y + 44 + side - CGFloat(row + 1) * cell, width: cell + 0.3, height: cell + 0.3))
        } }
        NSColor.white.setStroke()
        let middle = NSBezierPath(rect: NSRect(x: origin.x + CGFloat(half) * cell, y: origin.y + 44 + CGFloat(half) * cell, width: cell, height: cell))
        middle.lineWidth = 1.5
        middle.stroke()
        context.restoreGState()
        let c = colour(x, y), centred = NSMutableParagraphStyle()
        centred.alignment = .center
        (text as NSString).draw(in: NSRect(x: origin.x, y: origin.y + 21, width: side, height: 18), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white, .paragraphStyle: centred])
        (String(format: "#%02X%02X%02X", c.0, c.1, c.2) as NSString).draw(in: NSRect(x: origin.x, y: origin.y + 6, width: side, height: 15), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.6), .paragraphStyle: centred])
    }

    override func mouseMoved(with event: NSEvent) { at = convert(event.locationInWindow, from: nil); needsDisplay = true }
    private var pressed: NSPoint?
    override func mouseDown(with event: NSEvent) { pressed = convert(event.locationInWindow, from: nil); start = nil }
    override func mouseDragged(with event: NSEvent) {
        at = convert(event.locationInWindow, from: nil)
        if start == nil, let pressed, hypot(at.x - pressed.x, at.y - pressed.y) > 3 { start = pressed }
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        let size: String
        if let start { size = "\(Int(abs(at.x - start.x).rounded())) × \(Int(abs(at.y - start.y).rounded()))" } else { let e = edges(); size = "\(Self.words(CGFloat(e.l + e.r + 1), scale)) × \(Self.words(CGFloat(e.u + e.d + 1), scale))" }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(size, forType: .string)
        Toolbox.shared.say("ruler.fill", "\(size) copied")
        start = nil
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) { done() }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: done()
        case 126: care = max(care - 4, 0); needsDisplay = true
        case 125: care = min(care + 4, 80); needsDisplay = true
        default: break
        }
    }
}

/// A line that says what to do, in a dark pill.
final class HelpLabel: NSView {
    private let label = NSTextField(labelWithString: "")
    var text: String { get { label.stringValue } set { label.stringValue = newValue; fit() } }

    init(_ text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.06, alpha: 0.94).cgColor
        layer?.cornerCurve = .continuous
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        addSubview(label)
        self.text = text
    }
    required init?(coder: NSCoder) { fatalError() }
    private var high: CGFloat = 36
    /// For keys that everyone should be able to read.
    func big() { label.font = .systemFont(ofSize: 28, weight: .semibold); high = 62 }
    private func fit() {
        label.sizeToFit()
        let old = NSPoint(x: frame.midX, y: frame.minY)
        setFrameSize(NSSize(width: label.frame.width + 32, height: high))
        if frame.minX != 0 || frame.minY != 0 { setFrameOrigin(NSPoint(x: old.x - frame.width / 2, y: old.y)) }
        label.frame.origin = NSPoint(x: 16, y: (high - label.frame.height) / 2)
        layer?.cornerRadius = high / 2
    }
}

// MARK: - A page longer than the screen

/// A picture of a whole page. You choose the part of the window that scrolls, then scroll down through it (or have it
/// scrolled for you), and the pictures are put together where they overlap.
final class ScrollShot {
    static let shared = ScrollShot()
    private let chooser = AreaSelector()
    private var panel: OverlayPanel?
    private var words: HelpLabel?
    private var escape: Any?
    private var isRunning = false
    private var isEnding = false
    private var isCancelled = false
    private var scrolls = false

    func begin() {
        guard !isRunning else { isEnding = true; return }
        guard ScreenPicture.isAllowed() else { return }
        chooser.begin("Drag over the part that scrolls") { [weak self] rect, screen in
            guard let self, let rect, let screen, rect.width > 60, rect.height > 80 else { return }
            self.start(rect.integral, on: screen)
        }
    }

    private func start(_ rect: NSRect, on screen: NSScreen) {
        (isRunning, isEnding, isCancelled, scrolls) = (true, false, false, false)
        showPanel(rect, on: screen)
        let part = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY, width: rect.width, height: rect.height), id = screen.number, scale = screen.backingScaleFactor
        let middle = CGPoint(x: rect.midX, y: (NSScreen.screens.first?.frame.maxY ?? rect.maxY) - rect.midY)
        Task.detached(priority: .userInitiated) { [self] in
            let long = LongPicture()
            do {
                try await Task.sleep(nanoseconds: 220_000_000)
                let filter = try await ScreenPicture.filter(id)
                var still = 0
                while !isEnding, !isCancelled {
                    let image = try await ScreenPicture.take(filter, part: part, scale: scale)
                    let answer = long.add(image)
                    await MainActor.run { self.tell(long, answer, scale: scale) }
                    still = answer == .same ? still + 1 : 0
                    // At the end of the page nothing moves any more.
                    if scrolls, still >= 5 || long.height > 40_000 { break }
                    if scrolls, answer != .lost { Self.scroll(Int32(min(rect.height * 0.3, 260)), at: middle) }
                    try await Task.sleep(nanoseconds: scrolls ? 260_000_000 : 120_000_000)
                }
            } catch { await MainActor.run { Toolbox.shared.say("exclamationmark.triangle.fill", "macOS gave no picture") } }
            let picture = isCancelled ? nil : long.picture()
            await MainActor.run { self.finish(picture) }
        }
    }

    private static func scroll(_ points: Int32, at place: CGPoint) {
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -points, wheel2: 0, wheel3: 0)
        event?.location = place
        event?.post(tap: .cghidEventTap)
    }

    private func showPanel(_ rect: NSRect, on screen: NSScreen) {
        let panel = OverlayPanel(screen.frame)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        let line = CAShapeLayer(), inside = rect.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        line.path = CGPath(roundedRect: inside.insetBy(dx: -3, dy: -3), cornerWidth: 6, cornerHeight: 6, transform: nil)
        line.fillColor = nil
        line.strokeColor = NSColor.systemCyan.cgColor
        line.lineWidth = 2
        view.layer?.addSublayer(line)
        let words = HelpLabel("Scroll down slowly")
        view.addSubview(words)
        words.setFrameOrigin(NSPoint(x: inside.midX - words.frame.width / 2, y: inside.minY > 60 ? inside.minY - 48 : inside.minY + 14))
        panel.contentView = view
        panel.fade()
        (self.panel, self.words) = (panel, words)
        Toolbox.shared.card("scrollshot", "arrow.up.and.down.text.horizontal", .cyan, "Scroll down through the page", "Slowly, so the pictures overlap", ["Done", "Scroll for Me"], for: 600) { [weak self] pressed in
            guard let self, self.isRunning else { return }
            switch pressed {
            case 1:
                guard Toolbox.shared.mayReachApps() else { self.isCancelled = true; return }
                self.scrolls = true
            default: self.isEnding = true
            }
        }
        escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.isCancelled = true }
            if event.keyCode == 36 { self?.isEnding = true }
        }
    }

    private func tell(_ long: LongPicture, _ answer: LongPicture.Answer, scale: CGFloat) {
        words?.text = answer == .lost ? "Too fast: scroll back up a little" : "\(Int(CGFloat(long.height) / scale)) points high"
    }

    private func finish(_ picture: CGImage?) {
        panel?.fadeOut()
        (panel, words) = (nil, nil)
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        isRunning = false
        Toolbox.shared.model?.retract("scrollshot")
        guard let picture, let model = Toolbox.shared.model else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let folder = model.prefs.photoFolderURL, name = DateFormatter()
            name.locale = Locale(identifier: "en_US_POSIX")
            name.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("Long Screenshot \(name.string(from: Date())).png")
            guard let to = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(to, picture, nil)
            guard CGImageDestinationFinalize(to) else { return Toolbox.shared.say("exclamationmark.triangle.fill", "Couldn’t save the picture") }
            DispatchQueue.main.async { model.screenCapture.onCaptured?(file, false) }
        }
    }
}

/// Pictures of a page, one below the other.
final class LongPicture {
    enum Answer { case first, same, more, lost }
    private var last: [RowPrint] = []
    private var strips: [CGImage] = []
    private var foot: CGImage?
    private(set) var height = 0
    private var width = 0

    func add(_ image: CGImage) -> Answer {
        let small = 128, rows = RowPrint.read(ScreenPicture.grey(image, width: small), width: small, height: image.height)
        guard !strips.isEmpty else {
            last = rows; strips = [image]; (width, height) = (image.width, image.height)
            return .first
        }
        guard image.width == width, let match = Seams.match(last, rows) else { return .lost }
        guard match.shift > 0 else { return .same }
        // Its last rows are new. What stands still at the bottom comes once, at the very end.
        if foot == nil, match.footer > 0, let first = strips.first, strips.count == 1 {
            if let cut = first.cropping(to: CGRect(x: 0, y: 0, width: width, height: first.height - match.footer)) { strips = [cut]; height = cut.height }
        }
        let bottom = image.height - match.footer
        guard let new = image.cropping(to: CGRect(x: 0, y: bottom - match.shift, width: width, height: match.shift)) else { return .lost }
        // (A cropped picture keeps the whole one in memory, so it's drawn anew.)
        strips.append(Self.copy(new) ?? new)
        height += new.height
        foot = match.footer > 0 ? image.cropping(to: CGRect(x: 0, y: bottom, width: width, height: match.footer)) : nil
        last = rows
        return .more
    }

    private static func copy(_ image: CGImage) -> CGImage? {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context?.makeImage()
    }

    func picture() -> CGImage? {
        let all = strips + [foot].compactMap { $0 }, high = all.reduce(0) { $0 + $1.height }
        guard let first = all.first, let context = CGContext(data: nil, width: width, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: first.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        var y = high
        for strip in all { y -= strip.height; context.draw(strip, in: CGRect(x: 0, y: y, width: width, height: strip.height)) }
        return context.makeImage()
    }
}

// MARK: - A window that stays on top

/// A living picture of another app's window, above everything. macOS doesn't let one app lift another's windows, so the
/// window itself stays where it is: a click on the picture brings it to the front.
final class FloatingWindows {
    static let shared = FloatingWindows()
    private var open: [FloatingCopy] = []

    func floatFront() {
        guard ScreenPicture.isAllowed() else { return }
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.processIdentifier != ProcessInfo.processInfo.processIdentifier, let window = FrontWindow.find(of: front) else { return Toolbox.shared.say("macwindow.on.rectangle", "No window to keep on top") }
        if let known = open.first(where: { $0.window.id == window.id }) { return known.close() }
        let copy = FloatingCopy(window)
        copy.onClose = { [weak self, weak copy] in self?.open.removeAll { $0 === copy } }
        open.append(copy)
        copy.start()
    }
    func closeAll() { open.forEach { $0.close() } }
}

final class FloatingCopy: NSObject, SCStreamOutput, SCStreamDelegate {
    let window: FrontWindow.Info
    var onClose: (() -> Void)?
    private let panel: FloatingPanel
    private var stream: SCStream?
    private var isClosed = false
    private let queue = DispatchQueue(label: "notchisland.floating", qos: .userInteractive)

    init(_ window: FrontWindow.Info) {
        self.window = window
        let frame = FrontWindow.flipped(window.frame), room = NSScreen.underPointer?.visibleFrame ?? frame
        let scale = min(1, room.width * 0.38 / frame.width, room.height * 0.5 / frame.height), size = NSSize(width: (frame.width * scale).rounded(), height: (frame.height * scale).rounded())
        panel = FloatingPanel(NSRect(x: room.maxX - size.width - 24, y: room.maxY - size.height - 24, width: size.width, height: size.height), ratio: frame.size)
        super.init()
        panel.title = window.title.isEmpty ? window.app : window.title
        panel.onClose = { [weak self] in self?.close() }
        panel.onFront = { [weak self] in self?.bring() }
    }

    func start() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                guard let target = content.windows.first(where: { $0.windowID == window.id }) else { throw CocoaError(.fileNoSuchFile) }
                let filter = SCContentFilter(desktopIndependentWindow: target), setup = SCStreamConfiguration()
                let scale = CGFloat(filter.pointPixelScale)
                setup.width = Int(filter.contentRect.width * scale)
                setup.height = Int(filter.contentRect.height * scale)
                setup.minimumFrameInterval = CMTime(value: 1, timescale: 30)
                setup.showsCursor = false
                setup.queueDepth = 4
                // A still first, so that it's there at once and never as a black box: a window where nothing moves can be slow to
                // send its first picture.
                if let still = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: setup) { await MainActor.run { if !self.isClosed { self.panel.show(still) } } }
                let stream = SCStream(filter: filter, configuration: setup, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await stream.startCapture()
                // (It may have been closed meanwhile.)
                await MainActor.run { if self.isClosed { stream.stopCapture { _ in } } else { self.stream = stream } }
            } catch {
                await MainActor.run { Toolbox.shared.say("exclamationmark.triangle.fill", "That window can’t be shown twice"); self.close() }
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let picture = CMSampleBufferGetImageBuffer(buffer), let surface = CVPixelBufferGetIOSurface(picture)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { [weak self] in if let self, !self.isClosed { self.panel.show(surface) } }
    }

    /// The window was closed, or you stopped sharing in the menu bar.
    func stream(_ stream: SCStream, didStopWithError error: Error) { DispatchQueue.main.async { [weak self] in self?.close() } }

    private func bring() {
        guard let app = NSRunningApplication(processIdentifier: window.pid) else { return }
        Front.bring(app)
        guard OtherApps.areAllowed else { return }
        let element = AXUIElementCreateApplication(window.pid)
        AXUIElementSetMessagingTimeout(element, 0.5)
        for item in AX.list(element, kAXWindowsAttribute) where AX.text(item, kAXTitleAttribute) == window.title { AXUIElementPerformAction(item, kAXRaiseAction as CFString); break }
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        stream?.stopCapture { _ in }
        stream = nil
        panel.fadeOut()
        onClose?()
        onClose = nil
    }
}

private final class FloatingPanel: NSPanel {
    var onClose: () -> Void = {}, onFront: () -> Void = {}
    private let picture = CALayer()
    private let closer = NSButton()

    init(_ frame: NSRect, ratio: NSSize) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        stays()
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentAspectRatio = ratio
        minSize = NSSize(width: 160, height: 90)
        isMovableByWindowBackground = true
        let view = FloatingView(self)
        view.wantsLayer = true
        view.layer?.cornerRadius = 12
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        picture.contentsGravity = .resizeAspect
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        picture.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        contentView = view
        picture.frame = view.bounds
        view.layer?.addSublayer(picture)
        closer.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")?.withSymbolConfiguration(.init(pointSize: 11, weight: .bold))
        closer.isBordered = false
        closer.wantsLayer = true
        closer.contentTintColor = .white
        closer.layer?.backgroundColor = NSColor(white: 0, alpha: 0.65).cgColor
        closer.layer?.cornerRadius = 12
        closer.frame = NSRect(x: 8, y: view.bounds.height - 32, width: 24, height: 24)
        closer.autoresizingMask = [.maxXMargin, .minYMargin]
        closer.target = self
        closer.action = #selector(shut)
        closer.alphaValue = 0
        view.addSubview(closer)
        view.closer = closer
    }
    override var canBecomeKey: Bool { false }
    func show(_ surface: Any) {
        let isFirst = picture.contents == nil
        picture.contents = surface
        if isFirst { fade() }
    }
    func fade() { alphaValue = 0; orderFrontRegardless(); NSAnimationContext.runAnimationGroup { $0.duration = 0.2; animator().alphaValue = 1 } }
    func fadeOut() { NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; animator().alphaValue = 0 }) { self.orderOut(nil) } }
    @objc func shut() { onClose() }
    @objc func front() { onFront() }
    @objc func seeThrough(_ item: NSMenuItem) { animator().alphaValue = CGFloat(item.tag) / 100 }
    @objc func letThrough() { ignoresMouseEvents = true; Toolbox.shared.say("cursorarrow.rays", "Clicks go through. Float it again to close it", for: 4) }
}

private final class FloatingView: NSView {
    weak var closer: NSView?
    private unowned let panel: FloatingPanel
    init(_ panel: FloatingPanel) {
        self.panel = panel
        super.init(frame: NSRect(origin: .zero, size: panel.frame.size))
        autoresizingMask = [.width, .height]
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { closer?.animator().alphaValue = 1 }
    override func mouseExited(with event: NSEvent) { closer?.animator().alphaValue = 0 }
    override func mouseUp(with event: NSEvent) { if event.clickCount == 2 { panel.front() } }
    override func scrollWheel(with event: NSEvent) { panel.alphaValue = min(max(panel.alphaValue + event.scrollingDeltaY * 0.004, 0.2), 1) }
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ tag: Int = 0, _ on: Bool = false) { let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = panel; item.tag = tag; item.state = on ? .on : .off; menu.addItem(item) }
        add("Go to the Window", #selector(FloatingPanel.front))
        menu.addItem(.separator())
        for level in [100, 80, 60, 40] { add(level == 100 ? "Solid" : "\(level) %", #selector(FloatingPanel.seeThrough(_:)), level, abs(panel.alphaValue * 100 - CGFloat(level)) < 5) }
        add("Let Clicks Through", #selector(FloatingPanel.letThrough))
        menu.addItem(.separator())
        add("Close", #selector(FloatingPanel.shut))
        return menu
    }
}
