import AppKit
import ApplicationServices

/// The few questions the tools have for other apps, asked through Accessibility.
enum AX {
    static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
    static func text(_ element: AXUIElement, _ name: String) -> String? { value(element, name) as? String }
    static func list(_ element: AXUIElement, _ name: String) -> [AXUIElement] { value(element, name) as? [AXUIElement] ?? [] }
    static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        guard let found = value(element, name), CFGetTypeID(found) == AXUIElementGetTypeID() else { return nil }
        return (found as! AXUIElement)
    }
    static func ask(_ element: AXUIElement, _ name: String, _ about: CFTypeRef) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyParameterizedAttributeValue(element, name as CFString, about, &value) == .success ? value : nil
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let at = value(element, kAXPositionAttribute), let big = value(element, kAXSizeAttribute), CFGetTypeID(at) == AXValueGetTypeID(), CFGetTypeID(big) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(at as! AXValue, .cgPoint, &point), AXValueGetValue(big as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
    static func place(_ window: AXUIElement, _ frame: CGRect) {
        var point = frame.origin, size = frame.size
        // (Size, place, size: a window that would reach past the screen's edge is cut down otherwise.)
        for step in 0..<3 {
            if step == 1 { if let value = AXValueCreate(.cgPoint, &point) { AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) } }
            else if let value = AXValueCreate(.cgSize, &size) { AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) }
        }
    }
    static func app(_ pid: pid_t, patience: Float = 0.5) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, patience)
        return element
    }
}
