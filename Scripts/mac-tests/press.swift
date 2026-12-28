// Test only: opens every page of NotchIsland, presses everything on it, and writes down what changed.
// press <file with views: name<TAB>url<TAB>window or island> <report file> <seconds it may take>
import AppKit
setbuf(stdout, nil)
let a = CommandLine.arguments
var known: pid_t = 0
func pid() -> pid_t? {
    if known > 0, kill(known, 0) == 0 { return known }
    let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-x", "NotchIsland"]; p.standardOutput = pipe
    try? p.run(); p.waitUntilExit(); known = pid_t(String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n").first ?? "") ?? 0
    return known > 0 ? known : nil
}
let begin = Date(), most = Double(a[3])!
_ = NSApplication.shared   // (Without it the list of running apps can stay empty.)
print("trusted:", AXIsProcessTrusted(), "pid:", pid() ?? -1, "apps:", NSWorkspace.shared.runningApplications.count)
func pause(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func frame(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero; if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s) }
struct Item { let e: AXUIElement, role: String, label: String, help: String, value: String, on: Bool, box: CGRect, key: String }
struct Look { var items: [Item] = [], words: [String] = [], windows: [String] = [], clip = 0, front = "", all = "" }
let wanted: Set<String> = ["AXButton", "AXMenuButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXSlider", "AXLink", "AXDisclosureTriangle", "AXSwitch", "AXIncrementor", "AXTextField", "AXTextArea"]
func text(_ e: AXUIElement, _ depth: Int) -> [String] { var out = ["AXDescription", "AXTitle", "AXValue"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }; if depth < 3 { for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { out += text(c, depth + 1) } }; return out }
let system = AXUIElementCreateSystemWide()
func look(_ place: String) -> Look {
    var l = Look(), seen = 0, names: [String: Int] = [:]
    guard let pid = pid() else { return l }
    let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 2)
    var roots: [AXUIElement] = []
    func add(_ e: AXUIElement) { if !roots.contains(where: { CFEqual($0, e) }) { roots.append(e) } }
    let wins = get(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
    l.windows = wins.map { "\(get($0, kAXTitleAttribute) as? String ?? "?")" }
    // The island is a window without a title; the settings have one.
    for w in wins { let title = get(w, kAXTitleAttribute) as? String ?? ""; if (place == "window") == title.contains("Settings"), place == "window" || title.isEmpty { add(w) } }
    func walk(_ e: AXUIElement, _ depth: Int) {
        seen += 1; guard seen < 5000, depth < 70 else { return }
        let role = get(e, kAXRoleAttribute) as? String ?? ""
        if role == "AXStaticText", let v = get(e, "AXValue") as? String { l.words.append(v) }
        if role == "AXOutline" || role == "AXScrollBar" || role == "AXToolbar" { return }   // the settings' sidebar and the like
        if wanted.contains(role) {
            let own = ["AXDescription", "AXTitle"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }
            // (A switch in a form is named by the words beside it.)
            let beside = own.isEmpty ? (get(e, "AXTitleUIElement").map { text($0 as! AXUIElement, 0) } ?? []) : []
            let label = (own.isEmpty ? beside.isEmpty ? text(e, 0).filter { Double($0) == nil } : beside : own).joined(separator: " ").prefix(64).description, help = (get(e, kAXHelpAttribute) as? String ?? "").prefix(90).description
            let sub = get(e, kAXSubroleAttribute) as? String ?? ""
            if !["AXCloseButton", "AXMinimizeButton", "AXFullScreenButton", "AXZoomButton", "AXSearchField"].contains(sub) {
                let base = String(role.dropFirst(2)) + "|" + label.filter { !$0.isNumber } + "|" + help.prefix(24); names[base, default: 0] += 1
                l.items.append(Item(e: e, role: String(role.dropFirst(2)), label: label, help: help, value: "\(get(e, "AXValue") ?? "" as AnyObject)".prefix(40).description, on: (get(e, kAXEnabledAttribute) as? Bool) ?? true, box: frame(e), key: base + "|\(names[base]!)"))
            }
        }
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1) }
    }
    for r in roots { walk(r, 0) }
    l.clip = NSPasteboard.general.changeCount
    l.front = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
    l.all = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).map { w in let b = w[kCGWindowBounds as String] as! [String: Double]; return "\(w[kCGWindowOwnerName as String] ?? ""):\(w[kCGWindowLayer as String] ?? 0):\(Int(b["Width"]!))x\(Int(b["Height"]!))" }.sorted().joined(separator: ",")
    return l
}
func defaults() -> String { UserDefaults.standard.synchronize(); let d = UserDefaults(suiteName: "local.notchisland.app")!; CFPreferencesAppSynchronize("local.notchisland.app" as CFString); return d.persistentDomain(forName: "local.notchisland.app").map { d in d.filter { !["screenTimeLog", "NSWindow Frame com_apple_SwiftUI_Settings_window", "lastPlayer"].contains($0.key) }.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ";") } ?? "" }
func plain(_ s: String) -> String { s.filter { !$0.isNumber } }
func difference(_ b: Look, _ n: Look, _ db: String, _ dn: String) -> [String] {
    var out: [String] = []
    if db != dn { let x = Set(db.split(separator: ";")), y = Set(dn.split(separator: ";")); out.append("setting " + (y.subtracting(x).first.map { String($0.prefix(46)).replacingOccurrences(of: "\n", with: " ") } ?? "removed")) }
    if b.clip != n.clip { out.append("clipboard") }
    if b.front != n.front { out.append("front: \(n.front)") }
    if b.windows != n.windows { out.append("windows \(n.windows)") }
    let vb = Dictionary(b.items.map { ($0.key, $0.value) }, uniquingKeysWith: { x, _ in x }), changed = n.items.filter { vb[$0.key] != nil && vb[$0.key] != $0.value }
    if let c = changed.first { out.append("value \(c.label.prefix(24))=\(c.value.prefix(14))") }
    let kb = Set(b.items.map(\.key)), kn = Set(n.items.map(\.key))
    if kb != kn { out.append("controls +\(kn.subtracting(kb).count) −\(kb.subtracting(kn).count)") }
    if b.words.map(plain) != n.words.map(plain) { out.append("words") } else if b.words != n.words { out.append("numbers") }
    if b.items.map(\.label) != n.items.map(\.label), kb == kn { out.append("labels") }
    if b.items.map(\.on) != n.items.map(\.on), kb == kn { out.append("enabled") }
    if out.isEmpty, b.all != n.all { out.append("screen") }
    return out
}
func key(_ code: CGKeyCode) { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap); usleep(20000) } }
let skip = try! NSRegularExpression(pattern: "^(Lock|Display Off|Quit|Reopen|Restart|Install|Erase|Reset|Restore|Screen Saver|Empty|Sleep|Log Out|Sign|Start Cleaning|Clean the)|Desk Display:|whole screen|Record the|Start recording|Drag All", options: [.caseInsensitive])
let runningBefore = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
func tidy() {
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular { if let id = app.bundleIdentifier, !runningBefore.contains(id), id != "local.notchisland.app" { app.forceTerminate() } }
}
/// The Cancel button of a dialog. (macOS 15 doesn't name it on the window, so it's looked for inside as well.)
func cancelButton(_ w: AXUIElement) -> AXUIElement? {
    if let b = get(w, kAXCancelButtonAttribute) { return (b as! AXUIElement) }
    var found: AXUIElement?
    func search(_ e: AXUIElement, _ depth: Int) {
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] where found == nil && depth < 7 {
            if get(c, kAXRoleAttribute) as? String == "AXButton", get(c, kAXTitleAttribute) as? String == "Cancel" { found = c } else { search(c, depth + 1) }
        }
    }
    search(w, 0)
    return found
}
/// File dialogs, alerts and sheets hold the whole app up: away with them. Says what they were.
func dismiss() -> String? {
    guard let p = pid() else { return nil }
    let app = AXUIElementCreateApplication(p); AXUIElementSetMessagingTimeout(app, 1); var found: String?
    for _ in 0..<3 {
        var closed = false
        for w in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
            for one in [w] + ((get(w, "AXSheets") as? [AXUIElement]) ?? []) {
                let title = get(one, kAXTitleAttribute) as? String ?? "", sub = get(one, kAXSubroleAttribute) as? String ?? "", role = get(one, kAXRoleAttribute) as? String ?? ""
                guard !title.contains("NotchIsland"), role == "AXSheet" || sub == "AXDialog" || ["Open", "Save", "Choose"].contains(title) || get(one, "AXModal") as? Bool == true else { continue }
                found = "dialog “\(title)”"
                if let cancel = cancelButton(one) { AXUIElementSetMessagingTimeout(cancel, 1); AXUIElementPerformAction(cancel, kAXPressAction as CFString) } else if ["Open", "Save", "Choose"].contains(title) {
                    NSRunningApplication(processIdentifier: p)?.activate(); pause(0.2); key(53)
                } else { continue }
                pause(0.35); closed = true
            }
        }
        if !closed { break }
    }
    return found
}
/// A menu of the app is on the screen.
func menuOpen() -> Bool {
    guard let p = pid(), let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
    return all.contains { ($0[kCGWindowOwnerPID as String] as? Int32) == p && ($0[kCGWindowLayer as String] as? Int) == 101 }
}
func open(_ url: String) { NSWorkspace.shared.open(URL(string: url)!); }
var header = Set<String>()
var report: [String] = [], counts = [0, 0, 0, 0]
func say(_ s: String) { print(s); report.append(s) }
let views = try! String(contentsOfFile: a[1], encoding: .utf8).split(separator: "\n").map { $0.components(separatedBy: "\t") }
for v in views where v.count == 3 {
    guard Date().timeIntervalSince(begin) < most else { say("== out of time before \(v[0])"); break }
    let (name, url, place) = (v[0], v[1], v[2])
    func enter() { _ = dismiss(); open(url); pause(place == "window" ? 1.1 : 1.3) }
    enter()
    var now = look(place), done = Set<String>()
    if now.items.isEmpty { pause(1.5); enter(); now = look(place) }
    say("== \(name): \(now.items.count) controls")
    if now.items.isEmpty { say("   windows: \(now.windows) front: \(now.front)") }
    // From the last to the first: what leads away from a page stands at its beginning. The row of modules is pressed on the first page only.
    while let item = now.items.last(where: { !done.contains($0.key) && !(place != "window" && header.contains($0.label) && $0.box.midY < 34) && done.count < 70 }) {
        guard Date().timeIntervalSince(begin) < most else { say("== out of time in \(name)"); break }
        done.insert(item.key)
        if place != "window", item.box.midY < 34 { header.insert(item.label) }
        let title = "\(item.role) “\(item.label)”" + (item.help.isEmpty ? "" : " (\(item.help.prefix(60)))")
        let words = item.label + " " + item.help
        if ["TextField", "TextArea"].contains(item.role) { continue }
        if !item.on { say("  off   \(title)"); counts[2] += 1; continue }
        if item.label.isEmpty && item.help.isEmpty { say("  NAME  \(title) has no name at \(Int(item.box.midX)),\(Int(item.box.midY))") }
        if skip.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) != nil || skip.firstMatch(in: item.help, range: NSRange(item.help.startIndex..., in: item.help)) != nil { say("  skip  \(title)"); counts[3] += 1; continue }
        let was = defaults()
        if item.role == "PopUpButton" || item.role == "MenuButton" {
            AXUIElementSetMessagingTimeout(item.e, 0.5)
            AXUIElementPerformAction(item.e, kAXPressAction as CFString); pause(0.45)
            var names: [String] = []
            func menu(_ e: AXUIElement, _ d: Int) { if d > 4 { return }; for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if (get(c, kAXRoleAttribute) as? String) == "AXMenuItem" { if let t = get(c, kAXTitleAttribute) as? String, !t.isEmpty { names.append(t) } }; menu(c, d + 1) } }
            menu(item.e, 0)
            if names.isEmpty, let p = pid() { let app = AXUIElementCreateApplication(p); for c in get(app, kAXChildrenAttribute) as? [AXUIElement] ?? [] where (get(c, kAXRoleAttribute) as? String) == "AXMenu" { menu(c, 0) } }
            key(53); pause(0.3); _ = dismiss()
            say(names.isEmpty ? "  NONE  \(title): no menu" : "  ok    \(title): menu of \(names.count): \(names.prefix(4).joined(separator: ", ").prefix(70))"); counts[names.isEmpty ? 1 : 0] += 1
            now = look(place)
            if now.items.isEmpty { enter(); now = look(place) }
            continue
        }
        let action = item.role == "Slider" || item.role == "Incrementor" ? kAXIncrementAction : kAXPressAction
        let result = AXUIElementPerformAction(item.e, action as CFString)
        var next = now, what: [String] = []
        for wait in [0.28, 0.35, 0.6] { pause(wait); guard pid() != nil else { break }; if menuOpen() { key(53); pause(0.35); what = ["opens a menu"]; next = look(place); break }; next = look(place); what = difference(now, next, was, defaults()); if !what.isEmpty { break } }
        guard pid() != nil else { say("  DIED  \(title)"); counts[1] += 1; NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/NotchIsland.app"), configuration: .init()); pause(4); enter(); now = look(place); continue }
        if let dialog = dismiss() { what.append(dialog); pause(0.2) }
        let ok = !what.isEmpty
        say((ok ? "  ok    " : "  NONE  ") + title + ": " + (ok ? what.joined(separator: "; ").prefix(150).description : "nothing changed") + (result == .success ? "" : " [\(result.rawValue)]")); counts[ok ? 0 : 1] += 1
        // Switches go back to how they were.
        if ["CheckBox", "Switch"].contains(item.role), ok { AXUIElementPerformAction(item.e, kAXPressAction as CFString); pause(0.25) }
        if action == kAXIncrementAction, ok { AXUIElementPerformAction(item.e, kAXDecrementAction as CFString); pause(0.15) }
        tidy()
        next = look(place)
        // Back to the page if this led somewhere else.
        let still = Set(next.items.map(\.key)).intersection(now.items.map(\.key)).count * 2 >= now.items.count
        if !still || next.windows != now.windows {
            if let p = pid(), place != "window" || next.windows.count > 1 { let app = AXUIElementCreateApplication(p); for w in (get(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).prefix(place == "window" ? next.windows.count - 1 : 9) { if let b = get(w, kAXCloseButtonAttribute) { AXUIElementPerformAction(b as! AXUIElement, kAXPressAction as CFString) } }; pause(0.2) }
            enter(); next = look(place)
        }
        now = next
    }
    if place != "window" { open("notchisland://close"); pause(0.3) }
}
say("\(counts[0]) work · \(counts[1]) to look at · \(counts[2]) switched off · \(counts[3]) left out · \(Int(Date().timeIntervalSince(begin))) s")
try? report.joined(separator: "\n").write(toFile: a[2], atomically: true, encoding: .utf8)
