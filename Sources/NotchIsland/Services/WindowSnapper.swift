import AppKit
import ApplicationServices

/// Window snap: drag a window up to the top of the screen and layouts appear under the notch;
/// drop it on one to snap the window there. Moving other apps' windows needs Accessibility permission.
enum SnapLayout: String, CaseIterable, Identifiable {
    case leftHalf, maximize, rightHalf, leftThird, centerThird, rightThird, topHalf, bottomHalf
    case leftTwoThirds, rightTwoThirds, topLeft, topRight, bottomLeft, bottomRight
    var id: Self { self }

    var title: String {
        switch self {
        case .leftHalf: return "Left Half"
        case .maximize: return "Fill"
        case .rightHalf: return "Right Half"
        case .leftThird: return "Left Third"
        case .centerThird: return "Center Third"
        case .rightThird: return "Right Third"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .leftTwoThirds: return "Left Two Thirds"
        case .rightTwoThirds: return "Right Two Thirds"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        }
    }

    var symbol: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .maximize: return "rectangle.fill"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .leftThird: return "rectangle.leftthird.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .rightThird: return "rectangle.rightthird.inset.filled"
        case .leftTwoThirds: return "rectangle.lefthalf.inset.filled"
        case .rightTwoThirds: return "rectangle.righthalf.inset.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        }
    }

    /// Fractions of the usable screen: (x, y-from-top, width, height).
    var fractions: (CGFloat, CGFloat, CGFloat, CGFloat) {
        switch self {
        case .leftHalf: return (0, 0, 0.5, 1)
        case .maximize: return (0, 0, 1, 1)
        case .rightHalf: return (0.5, 0, 0.5, 1)
        case .leftThird: return (0, 0, 1.0 / 3, 1)
        case .centerThird: return (1.0 / 3, 0, 1.0 / 3, 1)
        case .rightThird: return (2.0 / 3, 0, 1.0 / 3, 1)
        case .topHalf: return (0, 0, 1, 0.5)
        case .bottomHalf: return (0, 0.5, 1, 0.5)
        case .leftTwoThirds: return (0, 0, 2.0 / 3, 1)
        case .rightTwoThirds: return (1.0 / 3, 0, 2.0 / 3, 1)
        case .topLeft: return (0, 0, 0.5, 0.5)
        case .topRight: return (0.5, 0, 0.5, 0.5)
        case .bottomLeft: return (0, 0.5, 0.5, 0.5)
        case .bottomRight: return (0.5, 0.5, 0.5, 0.5)
        }
    }

    static let shown: [SnapLayout] = [.leftHalf, .maximize, .rightHalf, .leftThird, .centerThird, .rightThird]
}

final class WindowSnapper: ObservableObject {
    /// True while a window is being dragged near the top: the layouts are showing.
    @Published private(set) var isShowing = false
    @Published var hovered: SnapLayout?

    private var window: AXUIElement?
    private var startPosition: CGPoint?

    static var hasPermission: Bool { AXIsProcessTrusted() }

    /// Mouse went down: remember the front window if the click was in its title bar.
    func mouseDown(at point: NSPoint) {
        window = nil
        startPosition = nil
        guard Self.hasPermission, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        // Never wait long for an app that's busy: this runs on every click.
        AXUIElementSetMessagingTimeout(appElement, 0.1)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return }
        let element = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let frame = Self.frame(of: element) else { return }
        // Title bar ≈ top 40 points of the window (AX uses top-left coordinates).
        let axPoint = Self.toAX(point)
        guard axPoint.x >= frame.minX, axPoint.x <= frame.maxX, axPoint.y >= frame.minY, axPoint.y <= frame.minY + 40 else { return }
        window = element
        startPosition = frame.origin
    }

    /// While dragging: show the layouts when a window is being dragged to the top of its screen.
    func mouseDragged(to point: NSPoint, screen: NSScreen) {
        guard let window, let start = startPosition else { return }
        let nearTop = point.y > screen.frame.maxY - 60
        // Where the window is only matters up here. Asking for it with every movement of every drag slowed them down.
        guard nearTop || isShowing else { return }
        guard let frame = Self.frame(of: window) else { return }
        let moved = abs(frame.origin.x - start.x) + abs(frame.origin.y - start.y) > 4
        if moved && nearTop != isShowing { isShowing = nearTop }
        if !nearTop { hovered = nil }
    }

    /// Mouse released: snap if it was over a layout.
    func mouseUp() {
        defer {
            isShowing = false
            hovered = nil
            window = nil
            startPosition = nil
        }
        guard isShowing, let layout = hovered, let window else { return }
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let screen else { return }
        apply(layout, to: window, on: screen)
    }

    // MARK: Keyboard

    enum Arrow { case left, right, up, down }

    /// Where a window was before the first arrow key, to go back to.
    private var before: (window: AXUIElement, frame: CGRect)?
    private var last: (window: AXUIElement, arrow: Arrow, step: Int, places: [CGRect])?

    private static let steps: [Arrow: [SnapLayout]] = [
        .left: [.leftHalf, .leftThird, .leftTwoThirds], .right: [.rightHalf, .rightThird, .rightTwoThirds],
        .up: [.maximize, .topHalf, .bottomHalf], .down: [.bottomHalf]
    ]

    /// ⌃⌥ with an arrow: to the left, to the right, or filling the screen, in another size each time you press it
    /// again. Down puts the window back where it was. Returns what to say about it, or nil when there's no window.
    func press(_ arrow: Arrow) -> (symbol: String, text: String)? {
        guard let (window, frame, screen) = Self.frontWindow() else { return nil }
        // Moved by hand since: that's the place to go back to now, and the sizes start over.
        let isWhereWeLeftIt = last.map { last in CFEqual(last.window, window) && last.places.contains { Self.near($0, frame) } } ?? false
        if !isWhereWeLeftIt { before = (window, frame) }
        if arrow == .down, isWhereWeLeftIt, let before, CFEqual(before.window, window) {
            last = nil
            Self.move(window, to: before.frame)
            return ("arrow.uturn.backward", "Back in Place")
        }
        let sizes = Self.steps[arrow] ?? [.maximize]
        let step = isWhereWeLeftIt && last?.arrow == arrow ? ((last?.step ?? -1) + 1) % sizes.count : 0
        let layout = sizes[step], place = Self.place(layout, on: screen)
        Self.move(window, to: place)
        // Both where it was sent and where it ended up: some apps only take certain sizes, others take their time.
        last = (window, arrow, step, [place, Self.frame(of: window) ?? place])
        return (layout.symbol, layout.title)
    }

    private static func near(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 6 && abs(a.minY - b.minY) < 6 && abs(a.width - b.width) < 6 && abs(a.height - b.height) < 6
    }

    /// Another app that moves windows with the same keys. They're left to that one.
    static var otherManager: String? {
        let known = ["com.knollsoft.Rectangle": "Rectangle", "com.knollsoft.Hookshot": "Rectangle Pro", "com.crowdcafe.windowmagnet": "Magnet",
                     "com.hegenberg.BetterSnapTool": "BetterSnapTool", "com.manytricks.Moom": "Moom", "com.amethyst.Amethyst": "Amethyst",
                     "com.divisiblebyzero.Spectacle": "Spectacle"]
        return NSWorkspace.shared.runningApplications.lazy.compactMap { $0.bundleIdentifier.flatMap { known[$0] } }.first
    }

    /// Moves the window you're working in. False when there isn't one.
    @discardableResult
    func snapFrontWindow(to layout: SnapLayout) -> Bool {
        guard let (window, _, screen) = Self.frontWindow() else { return false }
        apply(layout, to: window, on: screen)
        return true
    }

    /// The window you're working in, where it is, and on which screen.
    private static func frontWindow() -> (AXUIElement, CGRect, NSScreen)? {
        guard hasPermission, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let window = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(window, 0.3)
        guard let frame = frame(of: window) else { return nil }
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let middle = NSPoint(x: frame.midX, y: primary - frame.midY)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(middle, $0.frame, false) }) ?? NSScreen.main else { return nil }
        return (window, frame, screen)
    }

    func apply(_ layout: SnapLayout, to window: AXUIElement, on screen: NSScreen) {
        let place = Self.place(layout, on: screen)
        // Wait a moment for the drag to finish.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Self.move(window, to: place) }
    }

    /// Where a layout is on a screen, in Accessibility's own coordinates (from the top left).
    private static func place(_ layout: SnapLayout, on screen: NSScreen) -> CGRect {
        let visible = screen.visibleFrame
        let (fx, fy, fw, fh) = layout.fractions
        // Convert the target (bottom-left based) into AX's top-left coordinates.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? visible.maxY
        let x = visible.minX + visible.width * fx
        let width = visible.width * fw
        let height = visible.height * fh
        return CGRect(x: x, y: primaryHeight - visible.maxY + visible.height * fy, width: width, height: height)
    }

    /// (Twice: some apps don't take the first size while they're still in the old place.)
    private static func move(_ window: AXUIElement, to frame: CGRect) {
        var position = frame.origin, size = frame.size
        for _ in 0..<2 {
            if let value = AXValueCreate(.cgPoint, &position) {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
            }
            if let value = AXValueCreate(.cgSize, &size) {
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
            }
        }
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var positionRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(positionRef as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return CGRect(origin: position, size: size)
    }

    /// Cocoa (bottom-left) point → AX (top-left) point.
    private static func toAX(_ point: NSPoint) -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }
}
