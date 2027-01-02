import AppKit
import ApplicationServices

/// What the other apps can do and have open, for Search: every command in the menus of the app in front, all windows by
/// name, and your browsers' tabs. By way of Accessibility, in the background, and only while Search is on the screen;
/// nothing of it is kept or sent anywhere.
final class AppReach {
    struct Item {
        let find: Find
        /// What it can be found by, ready to compare.
        let names: [String]
        /// A window's name, exactly as its app has it.
        var whole = ""
    }

    /// The commands of the app in front, in the order of its menus.
    private(set) var commands: [Item] = []
    /// Windows and tabs.
    private(set) var places: [Item] = []
    private(set) var front: NSRunningApplication?
    /// Its menus have been read, as far as they can be.
    private(set) var isRead = false
    var onRead: (() -> Void)?

    private let queue = DispatchQueue(label: "notchisland.reach", qos: .userInitiated)
    /// Which reading is the latest. One that's been overtaken gives up.
    private let turn = Locked(0)
    private var readAt = Date.distantPast

    /// (Waits until Search has opened: that mustn't stutter.)
    /// `always`: also when Search itself isn't to look into other apps.
    func start(always: Bool = false) {
        let app = Front.app, isSame = app == front
        front = app
        // What was there a moment ago is most likely still right, and gets replaced by what's read now.
        if !isSame || readAt.timeIntervalSinceNow < -60 { (commands, isRead) = ([], false) }
        if readAt.timeIntervalSinceNow < -60 { places = [] }
        guard OtherApps.areAllowed, always || Preferences.shared.searchApps else { (commands, places, isRead) = ([], [], true); return }
        let mine = turn.with { $0 += 1; return $0 }
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0 != .current && !$0.isTerminated && $0.isFinishedLaunching }
        queue.asyncAfter(deadline: .now() + (always ? 0 : 0.3)) { [weak self] in
            guard let self, isLatest(mine) else { return }
            var places: [Item] = []
            for app in always ? [] : apps {
                guard isLatest(mine) else { return }
                places += windows(of: app, mine)
            }
            hand(over: mine) { $0.places = places }
            let names = Set(places.filter { $0.find.kind == .window }.map(\.whole))
            let commands = app.map { self.menus(of: $0, without: names, mine) } ?? []
            hand(over: mine) {
                $0.commands = commands
                $0.isRead = true
                $0.readAt = Date()
            }
        }
    }

    func stop() { turn.with { $0 += 1 } }

    private func isLatest(_ mine: Int) -> Bool { turn.with { $0 == mine } }

    private func hand(over mine: Int, _ change: @escaping (AppReach) -> Void) {
        DispatchQueue.main.async { [weak self] in
            guard let self, isLatest(mine) else { return }
            change(self)
            onRead?()
        }
    }

    // MARK: Menus

    private static let asked = [kAXTitleAttribute, kAXEnabledAttribute, kAXChildrenAttribute, kAXMenuItemCmdCharAttribute, kAXMenuItemCmdModifiersAttribute, kAXMenuItemCmdGlyphAttribute,
                                kAXMenuItemCmdVirtualKeyAttribute, kAXMenuItemMarkCharAttribute]

    private func menus(of app: NSRunningApplication, without windows: Set<String>, _ mine: Int) -> [Item] {
        let element = Self.element(app)
        guard let bar = Self.value(element, kAXMenuBarAttribute) else { return [] }
        let id = app.bundleIdentifier ?? app.bundleURL?.path ?? "", icon = app.bundleURL?.path ?? "", end = Date().addingTimeInterval(4)
        var found: [Item] = [], ids = Set<String>()

        func read(_ menu: AXUIElement, _ path: [String], _ isAppMenu: Bool) {
            for entry in Self.children(menu).prefix(path.count == 1 ? 120 : 60) {
                guard found.count < 1600, end.timeIntervalSinceNow > 0, isLatest(mine) else { return }
                let about = Self.values(entry, Self.asked)
                guard let title = about[0] as? String, !title.isEmpty, about[1] as? Bool != false else { continue }
                if let inner = (about[2] as? [AXUIElement])?.first {
                    // (The app's own menu only has Services there: a long list of what other apps can do.)
                    if !isAppMenu, path.count < 4 { read(inner, path + [title], false) }
                    continue
                }
                // Its windows are listed by themselves.
                guard !windows.contains(title) else { continue }
                let key = "menu:\(id):" + (path + [title]).joined(separator: "›")
                guard ids.insert(key).inserted else { continue }
                let keys = MenuKeys.text(letter: about[3] as? String, glyph: about[5] as? Int, code: about[6] as? Int, modifiers: about[4] as? Int)
                let isTicked = !((about[7] as? String) ?? "").isEmpty, whole = path + [title]
                let find = Find(id: key, kind: .menu, picture: .app(icon), title: title, detail: path.joined(separator: " › ") + (isTicked ? " ✓" : ""), verb: "Do It", keys: keys) { [weak self] in
                    self?.choose(entry, whole, of: app)
                }
                found.append(Item(find: find, names: [QuickMatch.fold(title), QuickMatch.fold(whole.joined(separator: " "))]))
            }
        }

        // (The first is the apple.)
        for (i, menu) in Self.children(bar as! AXUIElement).enumerated().dropFirst() {
            guard let title = Self.value(menu, kAXTitleAttribute) as? String, !title.isEmpty, let inside = Self.children(menu).first else { continue }
            read(inside, [title], i == 1)
        }
        return found
    }

    /// Once Search is gone and the app has the keyboard back: many commands are for whatever has it. (The app answers only
    /// when it's done, a question to you included, so nobody waits for that.)
    private func choose(_ entry: AXUIElement, _ path: [String], of app: NSRunningApplication) {
        queue.asyncAfter(deadline: .now() + 0.12) {
            AXUIElementSetMessagingTimeout(entry, 0.6)
            let answer = AXUIElementPerformAction(entry, kAXPressAction as CFString)
            guard answer == .invalidUIElement else { return }
            // The menu has been made anew since: the same words again.
            guard var menu = Self.value(Self.element(app), kAXMenuBarAttribute).map({ $0 as! AXUIElement }) else { return }
            for (depth, word) in path.enumerated() {
                if depth > 0 { guard let inner = Self.children(menu).first else { return }; menu = inner }
                guard let next = Self.children(menu).first(where: { Self.value($0, kAXTitleAttribute) as? String == word }) else { return }
                menu = next
            }
            AXUIElementPerformAction(menu, kAXPressAction as CFString)
        }
    }

    // MARK: Windows and tabs

    /// Browsers that say what their tabs are. (Firefox only would once it's prepared for a screen reader, which slows it down.)
    private static let browsers: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.canary", "com.microsoft.edgemac",
                                                "com.brave.Browser", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "org.chromium.Chromium", "com.kagi.kagimacOS"]

    private func windows(of app: NSRunningApplication, _ mine: Int) -> [Item] {
        let element = Self.element(app), name = app.localizedName ?? "", icon = app.bundleURL?.path ?? "", pid = app.processIdentifier
        let windows = (Self.value(element, kAXWindowsAttribute) as? [AXUIElement] ?? []).prefix(40)
        var found: [Item] = []
        for (i, window) in windows.enumerated() {
            guard isLatest(mine) else { return [] }
            let about = Self.values(window, [kAXTitleAttribute, kAXSubroleAttribute, kAXMinimizedAttribute])
            guard let whole = about[0] as? String, !whole.isEmpty, about[1] as? String != kAXSystemFloatingWindowSubrole else { continue }
            if let id = app.bundleIdentifier, Self.browsers.contains(id) {
                let tabs = Self.tabs(in: window).prefix(300)
                for (n, tab) in tabs.enumerated() {
                    let title = PlaceName.clean(tab.title, app: name, isTab: true)
                    let find = Find(id: "tab:\(pid):\(i):\(n):\(title)", kind: .tab, picture: .app(icon), title: title, detail: name, verb: "Switch") { [weak self] in
                        self?.go(to: window, of: app, press: tab.element)
                    }
                    found.append(Item(find: find, names: [QuickMatch.fold(title), QuickMatch.fold("\(name) \(title)")]))
                }
                if !tabs.isEmpty { continue }
            }
            // (An app's only window, called the same as the app, is the app.)
            guard whole != name || windows.count > 1 else { continue }
            let title = PlaceName.clean(whole, app: name)
            let find = Find(id: "window:\(pid):\(i):\(title)", kind: .window, picture: .app(icon), title: title, detail: name + (about[2] as? Bool == true ? ", in the Dock" : ""), verb: "Switch") { [weak self] in
                self?.go(to: window, of: app, press: nil)
            }
            found.append(Item(find: find, names: [QuickMatch.fold(title), QuickMatch.fold("\(name) \(title)")], whole: whole))
        }
        return found
    }

    private func go(to window: AXUIElement, of app: NSRunningApplication, press tab: AXUIElement?) {
        queue.async {
            if let tab { AXUIElementPerformAction(tab, kAXPressAction as CFString) }
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
            DispatchQueue.main.async {
                if app.isHidden { app.unhide() }
                app.activate()
            }
        }
    }

    /// The row of tabs, wherever in the window this browser keeps it. What's on the pages isn't looked at.
    private static func tabs(in window: AXUIElement) -> [(title: String, element: AXUIElement)] {
        let closed: Set<String> = ["AXWebArea", kAXScrollAreaRole, kAXTextAreaRole, kAXTextFieldRole, kAXToolbarRole, kAXButtonRole, kAXImageRole, kAXStaticTextRole, kAXMenuRole, kAXMenuButtonRole, kAXPopUpButtonRole]
        var level = children(window), seen = 0
        for _ in 0..<12 {
            var next: [AXUIElement] = [], tabs: [(String, AXUIElement)] = []
            for element in level {
                seen += 1
                guard seen < 260 else { return [] }
                let about = values(element, [kAXRoleAttribute, kAXChildrenAttribute]), role = about[0] as? String ?? "", inside = about[1] as? [AXUIElement] ?? []
                if role == kAXTabGroupRole {
                    tabs += inside.flatMap { tab -> [(String, AXUIElement)] in
                        let about = values(tab, [kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute])
                        // (Chrome puts a group of tabs in a row of its own.)
                        let parts = about[0] as? String == kAXRadioButtonRole ? [tab] : (about[3] as? [AXUIElement] ?? []).filter { value($0, kAXRoleAttribute) as? String == kAXRadioButtonRole }
                        return parts.compactMap { part in
                            let names = values(part, [kAXTitleAttribute, kAXDescriptionAttribute]).compactMap { $0 as? String }
                            return names.first { !$0.isEmpty }.map { ($0, part) }
                        }
                    }
                } else if !closed.contains(role) { next += inside }
            }
            if !tabs.isEmpty { return tabs }
            level = next
            if level.isEmpty { break }
        }
        return []
    }

    // MARK: Accessibility

    private static func element(_ app: NSRunningApplication) -> AXUIElement {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        // (One that hangs mustn't keep the others waiting.)
        AXUIElementSetMessagingTimeout(element, 0.3)
        return element
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    /// Several at once: one question to the app instead of many.
    private static func values(_ element: AXUIElement, _ names: [String]) -> [CFTypeRef?] {
        var all: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, names as CFArray, AXCopyMultipleAttributeOptions(), &all) == .success, let list = all as? [CFTypeRef], list.count == names.count else {
            return Array(repeating: nil, count: names.count)
        }
        // (Where there's nothing, there's an error in its place.)
        return list.map { CFGetTypeID($0) == AXValueGetTypeID() && AXValueGetType($0 as! AXValue) == .axError || CFGetTypeID($0) == CFNullGetTypeID() ? nil : $0 }
    }
}
