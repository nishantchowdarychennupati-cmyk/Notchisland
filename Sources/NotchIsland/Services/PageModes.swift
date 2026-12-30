import AppKit
import ApplicationServices
import os

/// Shuffle and repeat for players on web pages (YouTube Music in Safari, as a web app in the Dock, or in Brave and
/// Chrome). Pages tell macOS about play and next, but never about these two, so their own buttons are found and
/// pressed through Accessibility. Nothing else on the page is read or kept.
final class PageModes {
    struct State: Equatable {
        var app: String
        /// nil when the page doesn't say.
        var shuffle: Bool?
        var repeatMode: NowPlaying.RepeatMode?
        var hasShuffle = false, hasRepeat = false
        /// Accessibility isn't allowed yet: the buttons are there to ask for it.
        var needsPermission = false
    }
    enum Button { case shuffle, again }
    private static let log = Logger(subsystem: "local.notchisland.app", category: "page")

    /// Called on the main queue when something has changed.
    var onChange: ((State?) -> Void)?
    private(set) var state: State?

    private let queue = DispatchQueue(label: "notchisland.page", qos: .userInitiated)
    // (Only touched on that queue.)
    private var found: [Button: AXUIElement] = [:], foundIn = "", missedAt = Date.distantPast
    private var lastLook = Date.distantPast

    static func isPage(_ app: String) -> Bool {
        ["com.apple.Safari", "com.brave.Browser", "com.google.Chrome", "org.chromium", "com.microsoft.edgemac", "company.thebrowser", "com.vivaldi", "com.operasoftware"].contains { app.hasPrefix($0) }
    }

    /// Looks for the buttons of the page playing in this app, or reads them again.
    func look(in app: String?, soon: Bool = false) {
        guard let app, Self.isPage(app) else {
            if state != nil { state = nil; onChange?(nil) }
            return
        }
        guard OtherApps.areAllowed else {
            let asking = State(app: app, hasShuffle: true, hasRepeat: true, needsPermission: true)
            if state != asking { state = asking; onChange?(asking) }
            return
        }
        guard soon || state?.app != app || Date().timeIntervalSince(lastLook) > 2 else { return }
        lastLook = Date()
        queue.async { [weak self] in
            guard let self else { return }
            let new = self.read(app)
            DispatchQueue.main.async {
                guard new != self.state else { return }
                self.state = new
                self.onChange?(new)
            }
        }
    }

    /// Presses one, then reads how it is now. `done` says whether the page took it.
    func press(_ button: Button, in app: String, then done: @escaping (Bool) -> Void) {
        guard OtherApps.areAllowed else {
            DispatchQueue.main.async { PermissionCenter.shared.ask(.accessibility) }
            return done(true)
        }
        queue.async { [weak self] in
            guard let self else { return }
            func push() -> Bool { self.found[button].map { AXUIElementPerformAction($0, kAXPressAction as CFString) == .success } ?? false }
            var worked = push()
            if !worked { self.found = [:]; self.missedAt = .distantPast; _ = self.read(app); worked = push() }
            DispatchQueue.main.async { done(worked) }
            Thread.sleep(forTimeInterval: 0.25)
            DispatchQueue.main.async { self.look(in: app, soon: true) }
        }
    }

    // MARK: Reading (on the queue)

    private func read(_ app: String) -> State? {
        if foundIn != app { (found, foundIn, missedAt) = ([:], app, .distantPast) }
        if found[.again].map({ Self.text($0) == nil }) ?? true {
            found = [:]
            // A page without them isn't searched over and over.
            guard Date().timeIntervalSince(missedAt) > 6 else { return nil }
            find(in: app)
            if found[.again] == nil { missedAt = Date(); return nil }
        }
        var state = State(app: app)
        if let button = found[.again], let words = Self.text(button) {
            state.hasRepeat = true
            // "Repeat off", "Repeat all", "Repeat one", as they are in English.
            if words.contains("off") { state.repeatMode = .off } else if words.contains("one") || words.contains("1") { state.repeatMode = .one } else if words.contains("all") { state.repeatMode = .all }
        }
        if let button = found[.shuffle], let words = Self.text(button) {
            state.hasShuffle = true
            if let value = Self.get(button, kAXValueAttribute) as? NSNumber { state.shuffle = value.boolValue }
            else if words.contains("turn off") || words.contains("disable") { state.shuffle = true }
            else if words.contains("turn on") || words.contains("enable") { state.shuffle = false }
        }
        return state
    }

    private func find(in app: String) {
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: app) {
            let root = AXUIElementCreateApplication(running.processIdentifier)
            AXUIElementSetMessagingTimeout(root, 1)
            // Brave and Chrome only describe their pages once somebody asks.
            if !app.hasPrefix("com.apple.Safari") { AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) }
            var left = 9000
            let end = Date().addingTimeInterval(4)
            let windows = Self.get(root, kAXWindowsAttribute) as? [AXUIElement] ?? [], begun = Date()
            defer { Self.log.notice("\(windows.count) windows, \(9000 - left) parts in \(Date().timeIntervalSince(begun), format: .fixed(precision: 2)) s; repeat \(self.found[.again] != nil), shuffle \(self.found[.shuffle] != nil)") }
            for window in windows {
                guard let again = Self.search(window, .again, &left, until: end) else { continue }
                found[.again] = again
                // Its neighbour, and not some "Shuffle play" elsewhere on the page.
                var around = again
                for _ in 0..<5 {
                    guard let up = Self.get(around, kAXParentAttribute), CFGetTypeID(up) == AXUIElementGetTypeID() else { break }
                    around = up as! AXUIElement
                    var few = 160
                    if let shuffle = Self.search(around, .shuffle, &few, until: end) { found[.shuffle] = shuffle; break }
                }
                return
            }
        }
    }

    /// From the end of the page, where players keep their bar.
    private static func search(_ e: AXUIElement, _ wanted: Button, _ left: inout Int, until end: Date, depth: Int = 0) -> AXUIElement? {
        left -= 1
        guard left > 0, depth < 70, Date() < end else { return nil }
        let role = get(e, kAXRoleAttribute) as? String ?? ""
        if role == kAXButtonRole || role == kAXCheckBoxRole {
            let names = (get(e, "AXDOMClassList") as? [String] ?? []).map { $0.lowercased() }, words = text(e) ?? ""
            let key = wanted == .shuffle ? "shuffle" : "repeat"
            if names.contains(key) || words.contains(key) && !words.contains("play") { return e }
        }
        for child in (get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).reversed() {
            // (The class can be on the element around the button.)
            if let hit = search(child, wanted, &left, until: end, depth: depth + 1) { return hit }
        }
        return nil
    }

    /// What a button says, in small letters; nil once it's gone.
    private static func text(_ e: AXUIElement) -> String? {
        guard get(e, kAXRoleAttribute) != nil else { return nil }
        return [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute].compactMap { get(e, $0) as? String }.joined(separator: " ").lowercased()
    }

    private static func get(_ e: AXUIElement, _ key: String) -> AnyObject? {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(e, key as CFString, &value) == .success ? value : nil
    }
}
