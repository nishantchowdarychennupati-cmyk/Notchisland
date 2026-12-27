import AppKit
import ApplicationServices

/// Window snap: drag a window up to the top of the screen and layouts appear under the notch;
/// drop it on one to snap the window there. Moving other apps' windows needs Accessibility permission.
enum SnapLayout: String, CaseIterable, Identifiable {
    case leftHalf, maximize, rightHalf, leftThird, centerThird, rightThird, topHalf, bottomHalf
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

    /// Moves the window you're working in. False when there isn't one.
    @discardableResult
    func snapFrontWindow(to layout: SnapLayout) -> Bool {
        guard Self.hasPermission, let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return false }
        let window = focused as! AXUIElement
        guard let frame = Self.frame(of: window) else { return false }
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let middle = NSPoint(x: frame.midX, y: primary - frame.midY)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(middle, $0.frame, false) }) ?? NSScreen.main else { return false }
        apply(layout, to: window, on: screen)
        return true
    }

    func apply(_ layout: SnapLayout, to window: AXUIElement, on screen: NSScreen) {
        let visible = screen.visibleFrame
        let (fx, fy, fw, fh) = layout.fractions
        // Convert the target (bottom-left based) into AX's top-left coordinates.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? visible.maxY
        let x = visible.minX + visible.width * fx
        let width = visible.width * fw
        let height = visible.height * fh
        let topY = primaryHeight - visible.maxY + visible.height * fy
        var position = CGPoint(x: x, y: topY)
        var size = CGSize(width: width, height: height)
        // Wait a moment for the drag to finish, then position (twice: some apps clamp the first resize).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            for _ in 0..<2 {
                if let value = AXValueCreate(.cgPoint, &position) {
                    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
                }
                if let value = AXValueCreate(.cgSize, &size) {
                    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
                }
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
