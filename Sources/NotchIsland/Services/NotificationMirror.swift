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
    }

    var onNotification: ((Banner) -> Void)?

    private var observer: AXObserver?
    private var appElement: AXUIElement?
    private(set) var lastBanner: AXUIElement?
    private var workspaceObserver: NSObjectProtocol?
    private var lastText = ""
    private var lastTime = Date.distantPast

    static let bundleID = "com.apple.notificationcenterui"

    var hasPermission: Bool { AXIsProcessTrusted() }

    static func requestPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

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

    /// Clicks the last banner (opens the notification in its app).
    func activateLast() {
        guard let lastBanner else { return }
        AXUIElementPerformAction(lastBanner, kAXPressAction as CFString)
    }

    private func handle(_ element: AXUIElement) {
        // Banners take a moment to fill in their text.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            AXUIElementSetMessagingTimeout(element, 0.25)
            var texts: [String] = []
            var labels: [String] = []
            self.collectText(element, into: &texts, labels: &labels, depth: 0)
            let unique = texts.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            guard let title = unique.first else { return }
            let body = unique.dropFirst().prefix(2).joined(separator: " · ")
            let key = title + body
            if key == self.lastText && Date().timeIntervalSince(self.lastTime) < 5 { return }
            self.lastText = key
            self.lastTime = Date()
            self.lastBanner = self.pressable(element)
            self.onNotification?(Banner(title: title, body: body, appID: Self.appID(in: labels)))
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
