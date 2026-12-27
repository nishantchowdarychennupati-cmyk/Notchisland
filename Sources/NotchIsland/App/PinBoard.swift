import AppKit
import ImageIO

/// Pictures that stay on the screen above everything else: an error message to look up, a design to copy, a table to
/// type over.
///
/// Drag one to move it, scroll or pinch on it to change its size, double-click to put it away, right-click for the rest.
final class PinBoard {
    static let shared = PinBoard()
    private var pins: [PinnedPicture] = []

    var isEmpty: Bool { pins.isEmpty }

    /// `place`: where it was cut out of the screen, so that it lifts off right there.
    func pin(_ url: URL, at place: NSRect? = nil, isTemporary: Bool = false) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Read and unpacked here, not at the moment it's drawn for the first time.
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 3600]
            let picture = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }
            if isTemporary { try? FileManager.default.removeItem(at: url) }
            DispatchQueue.main.async {
                guard let picture else { return NSSound.beep() }
                self.show(picture, file: isTemporary ? nil : url, at: place)
            }
        }
    }

    private func show(_ picture: CGImage, file: URL?, at place: NSRect?) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let natural = NSSize(width: CGFloat(picture.width) / screen.backingScaleFactor, height: CGFloat(picture.height) / screen.backingScaleFactor)
        var frame = place ?? .zero
        if place == nil {
            // Big photos start at a size that leaves room to work; each next one a little lower and to the right.
            let room = screen.visibleFrame, scale = min(1, room.width * 0.4 / natural.width, room.height * 0.55 / natural.height)
            let step = CGFloat(pins.count % 6) * 26
            frame.size = NSSize(width: max(natural.width * scale, 60), height: max(natural.height * scale, 40))
            frame.origin = NSPoint(x: room.midX - frame.width / 2 + step, y: room.midY - frame.height / 2 - step)
        }
        let pin = PinnedPicture(picture, file: file, natural: natural, frame: frame)
        pin.onClose = { [weak self, weak pin] in self?.pins.removeAll { $0 === pin } }
        pins.append(pin)
        pin.appear()
    }

    func closeAll() { pins.forEach { $0.leave() } }
}

final class PinnedPicture: NSPanel {
    var onClose: (() -> Void)?
    fileprivate let picture: CGImage
    fileprivate let file: URL?
    private let natural: NSSize
    private var isLeaving = false

    init(_ picture: CGImage, file: URL?, natural: NSSize, frame: NSRect) {
        self.picture = picture
        self.file = file
        self.natural = natural
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = PinnedPictureView(self)
        title = file?.lastPathComponent ?? "Pinned picture"
    }

    override var canBecomeKey: Bool { false }

    func appear() {
        let place = frame, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        alphaValue = 0
        if !still { setFrame(place.insetBy(dx: place.width * -0.025, dy: place.height * -0.025), display: false) }
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            animator().alphaValue = 1
            animator().setFrame(place, display: true)
        } completionHandler: { [weak self] in self?.invalidateShadow() }
    }

    func leave() {
        guard !isLeaving else { return }
        isLeaving = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            animator().alphaValue = 0
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { animator().setFrame(frame.insetBy(dx: frame.width * 0.04, dy: frame.height * 0.04), display: true) }
        } completionHandler: { [weak self] in
            self?.orderOut(nil)
            self?.onClose?()
        }
    }

    /// Grows or shrinks around the pointer, so what you're looking at stays under it.
    fileprivate func zoom(by factor: CGFloat, around point: NSPoint) {
        guard !isLeaving, factor.isFinite, factor > 0, natural.width > 0 else { return }
        let width = min(max(frame.width * factor, 70), 4000), scale = width / frame.width
        guard abs(scale - 1) > 0.0005 else { return }
        setFrame(NSRect(x: frame.minX + point.x * (1 - scale), y: frame.minY + point.y * (1 - scale),
                        width: width, height: width * natural.height / natural.width), display: true)
        invalidateShadow()
    }

    @objc fileprivate func actualSize() { zoom(by: natural.width / max(frame.width, 1), around: NSPoint(x: frame.width / 2, y: frame.height / 2)) }

    @objc fileprivate func copyPicture() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([NSImage(cgImage: picture, size: natural)])
    }

    @objc fileprivate func showFile() { if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) } }
    @objc fileprivate func seeThrough(_ item: NSMenuItem) { animator().alphaValue = CGFloat(item.tag) / 100 }
    @objc fileprivate func putAway() { leave() }
    @objc fileprivate func putAllAway() { PinBoard.shared.closeAll() }
}

private final class PinnedPictureView: NSView {
    private unowned let pin: PinnedPicture
    private let close = CloseButton()

    init(_ pin: PinnedPicture) {
        self.pin = pin
        super.init(frame: NSRect(origin: .zero, size: pin.frame.size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        needsDisplay = true
        layer?.contentsGravity = .resize
        layer?.minificationFilter = .trilinear
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
        close.target = pin
        close.action = #selector(PinnedPicture.putAway)
        close.alphaValue = 0
        close.autoresizingMask = [.maxXMargin, .minYMargin]
        close.frame = NSRect(x: 7, y: bounds.height - 29, width: 22, height: 22)
        addSubview(close)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        toolTip = "Drag to move · scroll to resize · double-click to close"
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = pin.picture }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { close.animator().alphaValue = 1 }
    override func mouseExited(with event: NSEvent) { close.animator().alphaValue = 0 }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { pin.leave() } else { pin.performDrag(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        // Coasting on after the fingers have left would make it overshoot.
        guard event.momentumPhase == [] else { return }
        let turn = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 260 : event.scrollingDeltaY / 14
        pin.zoom(by: 1 + min(max(turn, -0.2), 0.2), around: event.locationInWindow)
    }

    override func magnify(with event: NSEvent) { pin.zoom(by: 1 + event.magnification, around: event.locationInWindow) }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, to menu: NSMenu, tag: Int = 0, on: Bool = false) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            (item.target, item.tag, item.state) = (pin, tag, on ? .on : .off)
            menu.addItem(item)
        }
        add("Copy", #selector(PinnedPicture.copyPicture), to: menu)
        if pin.file != nil { add("Show in Finder", #selector(PinnedPicture.showFile), to: menu) }
        add("Actual Size", #selector(PinnedPicture.actualSize), to: menu)
        let strengths = NSMenu(), item = NSMenuItem(title: "See Through", action: nil, keyEquivalent: "")
        for percent in [100, 80, 60, 40, 25] {
            add(percent == 100 ? "Solid" : "\(percent)%", #selector(PinnedPicture.seeThrough(_:)), to: strengths, tag: percent, on: Int((pin.alphaValue * 100).rounded()) == percent)
        }
        item.submenu = strengths
        menu.addItem(item)
        menu.addItem(.separator())
        add("Close", #selector(PinnedPicture.putAway), to: menu)
        add("Close All Pinned Pictures", #selector(PinnedPicture.putAllAway), to: menu)
        return menu
    }

    private final class CloseButton: NSButton {
        init() {
            super.init(frame: .zero)
            isBordered = false
            imagePosition = .imageOnly
            image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")?
                .withSymbolConfiguration(.init(pointSize: 18, weight: .semibold).applying(.init(paletteColors: [.white, NSColor.black.withAlphaComponent(0.65)])))
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
