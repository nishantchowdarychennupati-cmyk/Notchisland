import AppKit
import ApplicationServices

/// The icons at the right end of the menu bar, by way of Accessibility.
///
/// A Mac with a notch has no room for many of them. Up to version 26 macOS simply leaves out those that don't fit, without a
/// word; since 27 it folds them away behind a small «. Here all of them are listed, and pressing one opens its menu as if
/// you'd clicked it.
final class MenuBarReader: ObservableObject {
    struct Item: Identifiable, Equatable {
        let id: String
        let app: String
        /// The app's own words for it, if it says more than its name.
        let title: String
        let path: String?
        /// It's behind the notch, or was pushed off the menu bar.
        let isHidden: Bool
        /// It's behind the «, which has to be opened first.
        let isFolded: Bool
        let place: CGFloat
        fileprivate let process: pid_t
        /// Which of its app's icons it is.
        fileprivate let number: Int
        fileprivate let element: AXUIElement

        static func == (a: Item, b: Item) -> Bool { a.id == b.id && a.title == b.title && a.isHidden == b.isHidden && a.isFolded == b.isFolded && a.path == b.path }
    }

    @Published private(set) var items: [Item] = []
    /// Read at least once.
    @Published private(set) var isRead = false
    private let queue = DispatchQueue(label: "notchisland.menubar", qos: .userInitiated)
    private var isReading = false

    /// Asks every app that's running. (In the background: one that's busy takes its time.)
    func read() {
        guard OtherApps.areAllowed, !isReading else { return }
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
            let drawn = DrawnBar.read()
            for app in apps {
                // Apple's own row of clock, Wi-Fi and the like is always there. (In macOS 27 Spotlight's is Siri's.)
                if ["com.apple.controlcenter", "com.apple.Spotlight", "com.apple.campo", "com.apple.Siri", "com.apple.systemuiserver", "com.apple.TextInputMenuAgent", DrawnBar.painter].contains(app.id) { continue }
                let element = AXUIElementCreateApplication(app.pid)
                AXUIElementSetMessagingTimeout(element, 0.25)
                var icons = Self.element(element, "AXExtrasMenuBar").map { Self.children($0) } ?? []
                // (Since macOS 27.2 the apps themselves don't answer that any more.)
                if let seen = drawn?.icons[app.pid], seen.count > icons.count { icons = seen }
                for (i, icon) in icons.enumerated() {
                    let kind = Self.value(icon, kAXIdentifierAttribute) as? String ?? ""
                    let title = [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].lazy.compactMap { Self.value(icon, $0) as? String }.first { !$0.isEmpty } ?? ""
                    let box = Self.frame(icon), middle = box.midX
                    let isFolded = drawn?.folds.contains { $0.contains(CGPoint(x: middle, y: box.midY)) } ?? false
                    let isHidden = isFolded || box.width < 1 || middle < 0 || (notch.map { $0.contains(middle) || middle < $0.lowerBound } ?? false)
                    found.append(Item(id: "\(app.pid)-\(kind)-\(i)", app: app.name, title: title == app.name ? "" : String(title.prefix(40)), path: app.path,
                                      isHidden: isHidden, isFolded: isFolded, place: box.minX, process: app.pid, number: i, element: icon))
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
            let icon = item.isFolded ? DrawnBar.unfold(item.process, item.number) ?? item.element : item.element
            AXUIElementSetMessagingTimeout(icon, 0.4)
            AXUIElementPerformAction(icon, kAXPressAction as CFString)
        }
    }

    /// The menu bar as macOS 27 draws it: all of it in one window for each display, by one program of its own. Every icon in
    /// there still belongs to its app.
    private struct DrawnBar {
        static let painter = "com.apple.MenuBarAgent"
        /// Each app's icons, from left to right.
        var icons: [pid_t: [AXUIElement]] = [:]
        /// The parts where icons are folded away: from the left end of the menu bar to its «.
        var folds: [CGRect] = []
        /// The « itself.
        var openers: [AXUIElement] = []

        static func read() -> DrawnBar? {
            guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: painter).first?.processIdentifier else { return nil }
            let element = AXUIElementCreateApplication(agent)
            AXUIElementSetMessagingTimeout(element, 0.5)
            var all = DrawnBar(), most = 0
            for window in (MenuBarReader.value(element, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                var here: [pid_t: [(icon: AXUIElement, place: CGFloat)]] = [:]
                for slot in MenuBarReader.children(window) {
                    // (While it's open it's called the same and "-expanded".)
                    if let name = MenuBarReader.value(slot, kAXIdentifierAttribute) as? String, name.hasPrefix("menu-bar-overflow-indicator") {
                        guard name == "menu-bar-overflow-indicator" else { continue }
                        let bar = MenuBarReader.frame(window), button = MenuBarReader.frame(slot)
                        all.folds.append(CGRect(x: bar.minX, y: bar.minY, width: button.maxX - bar.minX, height: max(bar.height, button.height)))
                        all.openers.append(slot)
                        continue
                    }
                    for icon in MenuBarReader.children(slot) {
                        var owner: pid_t = 0
                        // (On the displays you're not working on, an app only has a placeholder there.)
                        guard AXUIElementGetPid(icon, &owner) == .success, owner != agent,
                              MenuBarReader.value(icon, kAXRoleAttribute) as? String != kAXApplicationRole else { continue }
                        here[owner, default: []].append((icon, MenuBarReader.frame(icon).minX))
                    }
                }
                let count = here.values.reduce(0) { $0 + $1.count }
                guard count > most else { continue }
                most = count
                all.icons = here.mapValues { list in list.sorted { $0.place < $1.place }.map(\.icon) }
            }
            return all
        }

        /// Opens the « and waits until the icon is really there. (It may be a new one then.)
        static func unfold(_ owner: pid_t, _ number: Int) -> AXUIElement? {
            guard let bar = read(), !bar.openers.isEmpty else { return nil }
            for opener in bar.openers { AXUIElementPerformAction(opener, kAXPressAction as CFString) }
            for _ in 0..<16 {
                usleep(70_000)
                guard let now = read(), now.folds.count < bar.folds.count, let icons = now.icons[owner], icons.indices.contains(number) else { continue }
                return icons[number]
            }
            return nil
        }
    }

    private static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        value(element, name).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] { (value(element, kAXChildrenAttribute) as? [AXUIElement]) ?? [] }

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
