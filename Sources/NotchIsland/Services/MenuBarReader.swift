import AppKit
import ApplicationServices

/// The icons at the right end of the menu bar, by way of Accessibility.
///
/// A Mac with a notch has no room for many of them, and macOS simply leaves out those that don't fit, without a word. Here
/// all of them are listed, and pressing one opens its menu as if you'd clicked it.
final class MenuBarReader: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: String
        let app: String
        /// The app's own words for it, if it says more than its name.
        let title: String
        let path: String?
        /// It's behind the notch, or was pushed off the menu bar.
        let isHidden: Bool
        let place: CGFloat
        fileprivate let element: AXUIElement

        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.title == b.title && a.isHidden == b.isHidden && a.path == b.path }
    }

    @Published private(set) var items: [Item] = []
    /// Read at least once.
    @Published private(set) var isRead = false
    private let queue = DispatchQueue(label: "notchisland.menubar", qos: .userInitiated)
    private var isReading = false

    /// Asks every app that's running. (In the background: one that's busy takes its time.)
    func read() {
        guard AXIsProcessTrusted(), !isReading else { return }
        isReading = true
        let own = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter { $0.processIdentifier != own && $0.processIdentifier > 0 }
            .map { (pid: $0.processIdentifier, name: $0.localizedName ?? "", id: $0.bundleIdentifier ?? "", path: $0.bundleURL?.path) }
        // The part of the menu bar the camera sits in, from the left edge of the main display as Accessibility counts.
        let main = NSScreen.screens.first
        let notch = main.flatMap { screen -> ClosedRange<CGFloat>? in
            guard screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return nil }
            return (left.maxX - screen.frame.minX)...(right.minX - screen.frame.minX)
        }
        queue.async { [weak self] in
            var found: [Item] = []
            for app in apps {
                let element = AXUIElementCreateApplication(app.pid)
                AXUIElementSetMessagingTimeout(element, 0.25)
                guard let bar = Self.value(element, "AXExtrasMenuBar"), CFGetTypeID(bar) == AXUIElementGetTypeID() else { continue }
                for (i, icon) in ((Self.value(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement]) ?? []).enumerated() {
                    let kind = Self.value(icon, kAXIdentifierAttribute) as? String ?? ""
                    // Apple's own row of clock, Wi-Fi and the like is always there.
                    if app.id == "com.apple.controlcenter" || app.id == "com.apple.Spotlight" || app.id == "com.apple.systemuiserver" || app.id == "com.apple.TextInputMenuAgent" { continue }
                    let title = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].lazy.compactMap { Self.value(icon, $0) as? String }.first { !$0.isEmpty } ?? ""
                    let box = Self.frame(icon), middle = box.midX
                    let isHidden = box.width < 1 || middle < 0 || (notch.map { $0.contains(middle) || middle < $0.lowerBound } ?? false)
                    found.append(Item(id: "\(app.pid)-\(kind)-\(i)", app: app.name, title: title == app.name ? "" : String(title.prefix(40)), path: app.path, isHidden: isHidden, place: box.minX, element: icon))
                }
            }
            // Hidden ones first, they're what you came for; then as they stand in the menu bar.
            found.sort { (a, b) -> Bool in a.isHidden != b.isHidden ? a.isHidden : a.place < b.place }
            let list = found
            DispatchQueue.main.async {
                guard let self else { return }
                self.isReading = false
                if self.items != list { self.items = list }
                if !self.isRead { self.isRead = true }
            }
        }
    }

    /// Opens its menu. (An app answers only once its menu has closed again, so nobody waits for that.)
    func press(_ item: Item) {
        queue.async {
            AXUIElementSetMessagingTimeout(item.element, 0.4)
            AXUIElementPerformAction(item.element, kAXPressAction as CFString)
        }
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func frame(_ element: AXUIElement) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if let v = value(element, kAXPositionAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &origin) }
        if let v = value(element, kAXSizeAttribute), CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }
}
