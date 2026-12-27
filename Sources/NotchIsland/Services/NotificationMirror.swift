import AppKit
import ApplicationServices

/// Mirrors macOS notification banners into the notch.
///
/// macOS has no API for reading other apps' notifications, so this watches Notification Center's
/// banner windows through the Accessibility API (needs Accessibility permission) and reads their text.
/// It's best-effort: if a macOS update changes the banners, mirroring quietly stops.
final class NotificationMirror {
    struct Banner {
        let title: String
        let body: String
        /// The app that sent it, if it could be worked out.
        let appID: String?
        /// What the banner itself offers: Reply, Mark as Read, Accept, Decline…
        var actions: [Action] = []
        /// The banner on screen, and the part of it that opens the notification.
        fileprivate var root: AXUIElement?
        fileprivate var target: AXUIElement?

        /// Someone is ringing.
        var isCall: Bool { actions.contains { $0.isAnswer } && actions.contains { $0.isDecline } }
    }

    struct Action: Identifiable {
        let id: Int
        let title: String
        fileprivate let element: AXUIElement
        fileprivate let name: String

        var isAnswer: Bool { ["accept", "answer", "join"].contains { title.lowercased().hasPrefix($0) } }
        var isDecline: Bool { ["decline", "ignore", "reject"].contains { title.lowercased().hasPrefix($0) } }
        var isReply: Bool { title.lowercased().hasPrefix("reply") }
    }

    var onNotification: ((Banner) -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private var workspaceObserver: NSObjectProtocol?
    private var lastText = ""
    private var lastTime = Date.distantPast

    static let bundleID = "com.apple.notificationcenterui"

    var hasPermission: Bool { AXIsProcessTrusted() }

    func start() {
        guard observer == nil, AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first
        else { return }
        let pid = app.processIdentifier
        var newObserver: AXObserver?
        let callback: AXObserverCallback = { _, element, _, refcon in
            guard let refcon else { return }
            let mirror = Unmanaged<NotificationMirror>.fromOpaque(refcon).takeUnretainedValue()
            mirror.handle(element)
        }
        guard AXObserverCreate(pid, callback, &newObserver) == .success, let newObserver else { return }
        let element = AXUIElementCreateApplication(pid)
        // Reading a banner happens on the main thread; never wait long for Notification Center.
        AXUIElementSetMessagingTimeout(element, 0.25)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        AXObserverAddNotification(newObserver, element, kAXWindowCreatedNotification as CFString, refcon)
        AXObserverAddNotification(newObserver, element, kAXCreatedNotification as CFString, refcon)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(newObserver), .defaultMode)
        observer = newObserver
        appElement = element

        // Notification Center can restart; re-attach when it does.
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let launched = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard launched?.bundleIdentifier == Self.bundleID, let self else { return }
            self.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.start() }
        }
    }

    func stop() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        observer = nil
        appElement = nil
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        workspaceObserver = nil
    }

    /// Clicks the banner, which opens the notification in its app. If it has already gone, opens the app.
    func activate(_ banner: Banner) {
        if let target = banner.target, AXUIElementPerformAction(target, kAXPressAction as CFString) == .success { return }
        guard let id = banner.appID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    /// Whether the banner is still on screen. (A call's goes away when it's answered elsewhere or rings out.)
    func isShowing(_ banner: Banner) -> Bool {
        guard let root = banner.root else { return false }
        var role: CFTypeRef?
        return AXUIElementCopyAttributeValue(root, kAXRoleAttribute as CFString, &role) != .invalidUIElement
    }

    /// Presses one of the banner's own buttons. False if the banner has gone.
    @discardableResult
    func perform(_ action: Action) -> Bool {
        AXUIElementPerformAction(action.element, action.name as CFString) == .success
    }

    /// Fills in the banner's reply box (opened by its Reply button) and sends it. Calls back with whether it worked.
    func sendReply(_ text: String, to banner: Banner, done: @escaping (Bool) -> Void) {
        guard let root = banner.root, let field = Self.find(root, where: { Self.role($0) == kAXTextFieldRole as String || Self.role($0) == kAXTextAreaRole as String }) else {
            return done(false)
        }
        AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        guard AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, text as CFString) == .success else { return done(false) }
        // The Send button wakes up a moment after there's something to send.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            let send = Self.find(root) { Self.role($0) == kAXButtonRole as String && Self.name(of: $0).lowercased().hasPrefix("send") }
            if let send, AXUIElementPerformAction(send, kAXPressAction as CFString) == .success { return done(true) }
            done(AXUIElementPerformAction(field, kAXConfirmAction as CFString) == .success)
        }
    }

    private static func role(_ element: AXUIElement) -> String {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value)
        return value as? String ?? ""
    }

    private static func name(of element: AXUIElement) -> String {
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute] {
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success, let text = value as? String, !text.isEmpty { return text }
        }
        return ""
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        return value as? [AXUIElement] ?? []
    }

    private static func find(_ element: AXUIElement, depth: Int = 0, where matches: (AXUIElement) -> Bool) -> AXUIElement? {
        if matches(element) { return element }
        guard depth < 10 else { return nil }
        for child in children(of: element) {
            if let found = find(child, depth: depth + 1, where: matches) { return found }
        }
        return nil
    }

    /// A banner's choices are either buttons in it (calls, alerts) or named actions on it (Reply, Mark as Read).
    private static func actions(in element: AXUIElement) -> [Action] {
        let ignored = ["close", "clear", "show", "press", "options", "scroll", "raise", "pick", "cancel", "expand", "collapse", "dismiss"]
        var list: [Action] = []
        func add(_ title: String, _ element: AXUIElement, _ name: String) {
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, title.count < 24, list.count < 4, !ignored.contains(where: { title.lowercased().hasPrefix($0) }),
                  !list.contains(where: { $0.title == title }) else { return }
            list.append(Action(id: list.count, title: title, element: element, name: name))
        }
        func look(_ element: AXUIElement, _ depth: Int) {
            guard depth < 8 else { return }
            if role(element) == kAXButtonRole as String { add(name(of: element), element, kAXPressAction as String) }
            var names: CFArray?
            if AXUIElementCopyActionNames(element, &names) == .success {
                // Named actions read "Name:Reply\nTarget:…"; the standard ones ("AXPress") aren't choices.
                for name in (names as? [String]) ?? [] where name.hasPrefix("Name:") {
                    add(String(name.dropFirst(5).prefix { $0 != "\n" }), element, name)
                }
            }
            children(of: element).forEach { look($0, depth + 1) }
        }
        look(element, 0)
        return list
    }

    /// A banner is read piece by piece, each a question to another app. On the main queue that held up the island just
    /// as its card was coming out.
    private let reading = DispatchQueue(label: "notchisland.notifications", qos: .userInitiated)

    private func handle(_ element: AXUIElement) {
        // Banners take a moment to fill in their text.
        reading.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            AXUIElementSetMessagingTimeout(element, 0.25)
            var texts: [String] = []
            var labels: [String] = []
            self.collectText(element, into: &texts, labels: &labels, depth: 0)
            let unique = texts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            guard let title = unique.first else { return }
            let body = unique.dropFirst().prefix(2).joined(separator: " · ")
            let banner = Banner(title: title, body: body, appID: Self.appID(in: labels), actions: Self.actions(in: element),
                                root: element, target: self.pressable(element))
            DispatchQueue.main.async {
                let key = title + body
                // (Switched off meanwhile, or the same banner announced twice.)
                guard self.observer != nil, key != self.lastText || Date().timeIntervalSince(self.lastTime) >= 5 else { return }
                self.lastText = key
                self.lastTime = Date()
                self.onNotification?(banner)
            }
        }
    }

    /// Banners are described as "App name, title, text", so the app is the first part that is an app.
    private static func appID(in labels: [String]) -> String? {
        let running = NSWorkspace.shared.runningApplications
        for label in labels {
            guard let name = label.components(separatedBy: ", ").first?.trimmingCharacters(in: .whitespaces),
                  !name.isEmpty, name.count < 40 else { continue }
            if let app = running.first(where: { $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame }) {
                return app.bundleIdentifier
            }
        }
        return nil
    }

    private func collectText(_ element: AXUIElement, into texts: inout [String], labels: inout [String], depth: Int) {
        guard depth < 10, texts.count < 6 else { return }
        var label: CFTypeRef?
        if labels.count < 6, AXUIElementCopyAttributeValue(element, kAXDescriptionAttribute as CFString, &label) == .success,
           let text = label as? String, text.contains(", ") {
            labels.append(text)
        }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        if (role as? String) == (kAXStaticTextRole as String) {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value)
            if let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                texts.append(text)
            }
        }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] {
            collectText(child, into: &texts, labels: &labels, depth: depth + 1)
        }
    }

    /// The first element under the banner that supports "press".
    private func pressable(_ element: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 6 else { return nil }
        var actions: CFArray?
        if AXUIElementCopyActionNames(element, &actions) == .success,
           let names = actions as? [String], names.contains(kAXPressAction as String) {
            return element
        }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] {
            if let found = pressable(child, depth: depth + 1) { return found }
        }
        return nil
    }
}
