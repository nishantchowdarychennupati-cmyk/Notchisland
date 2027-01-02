// Test only: sees NotchIsland the way VoiceOver does, and presses its buttons.
// ui list <pid> · ui press <pid> <words or #number> · ui windows <pid> · ui state <pid>
// ui place <pid> <words>: where something is that isn't a button.
// ui menu <pid> <words>: chooses an item of its menus.
// ui switch <pid> <words>: the switch on the same line as these words, as in the lists of System Settings: says how it is, and presses it (not with "look" after it).
import AppKit
let a = CommandLine.arguments, pid = pid_t(a[2])!, app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 3)
func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func frame(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero; if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s) }
struct Item { let e: AXUIElement, role: String, label: String, help: String, value: String, on: Bool, box: CGRect, window: String }
var items: [Item] = [], seen = 0, words: [String] = [], lines: [(words: String, box: CGRect)] = [], heads: [(words: String, box: CGRect)] = []
var areas: [(box: CGRect, e: AXUIElement)] = []
let wanted: Set<String> = ["AXButton", "AXMenuButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXSlider", "AXIncrementor", "AXTextField", "AXTextArea", "AXLink", "AXDisclosureTriangle", "AXSwitch"]
func text(_ e: AXUIElement, _ depth: Int) -> [String] { var out = ["AXDescription", "AXTitle", "AXValue"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }; if depth < 3 { for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { out += text(c, depth + 1) } }; return out }
func walk(_ e: AXUIElement, _ depth: Int, _ window: String) {
    seen += 1; guard seen < 6000, depth < 70 else { return }
    let role = get(e, kAXRoleAttribute) as? String ?? ""
    if role == "AXScrollArea" { areas.append((frame(e), e)) }
    if role == "AXStaticText", let v = get(e, "AXValue") as? String { words.append(v); lines.append((v, frame(e))) }
    if role == "AXHeading" || role == "AXGroup", let v = ["AXDescription", "AXTitle", "AXValue"].lazy.compactMap({ get(e, $0) as? String }).first(where: { !$0.isEmpty }) { heads.append((v, frame(e))) }
    if wanted.contains(role) {
        let own = ["AXDescription", "AXTitle"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }
        items.append(Item(e: e, role: String(role.dropFirst(2)), label: (own.isEmpty ? text(e, 0) : own).joined(separator: " ").prefix(70).description, help: (get(e, kAXHelpAttribute) as? String ?? "").prefix(110).description, value: "\(get(e, "AXValue") ?? "" as AnyObject)".prefix(30).description, on: (get(e, kAXEnabledAttribute) as? Bool) ?? true, box: frame(e), window: window))
    }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1, window) }
}
// An item of the app's menus, as if chosen there. (It needs no permission of its own to control that app.)
if a[1] == "menu" {
    func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
        if get(e, kAXRoleAttribute) as? String == "AXMenuItem", (get(e, kAXTitleAttribute) as? String)?.range(of: a[3], options: .regularExpression) != nil { return e }
        guard depth < 4 else { return nil }
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let hit = find(c, depth + 1) { return hit } }
        return nil
    }
    guard let bar = get(app, kAXMenuBarAttribute), let hit = find(bar as! AXUIElement, 0) else { print("none: \(a[3])"); exit(1) }
    let title = get(hit, kAXTitleAttribute) as? String ?? ""; print("chose \(title) → \(AXUIElementPerformAction(hit, kAXPressAction as CFString).rawValue)"); exit(0)
}
// All its menus, as they are at the top of the screen.
if a[1] == "menus" {
    func list(_ e: AXUIElement, _ depth: Int) {
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            let role = get(c, kAXRoleAttribute) as? String ?? "", title = get(c, kAXTitleAttribute) as? String ?? "", key = get(c, "AXMenuItemCmdChar") as? String ?? ""
            if role != "AXMenu" { print(String(repeating: "   ", count: depth) + (title.isEmpty ? "—" : title) + (key.isEmpty ? "" : "  [\(key) \(get(c, "AXMenuItemCmdModifiers") ?? 0 as AnyObject)]") + (get(c, kAXEnabledAttribute) as? Bool == false ? "  (off)" : "")) }
            if depth < 4 { list(c, role == "AXMenu" ? depth : depth + 1) }
        }
    }
    if let bar = get(app, kAXMenuBarAttribute) { list(bar as! AXUIElement, 0) }; exit(0)
}
// Everything there is in it, with its place.
if a[1] == "tree" {
    func show(_ e: AXUIElement, _ depth: Int) {
        seen += 1; guard seen < 700, depth < 24 else { return }
        let role = get(e, kAXRoleAttribute) as? String ?? "", b = frame(e), own = ["AXDescription", "AXTitle", "AXIdentifier"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }.joined(separator: "/")
        print(String(repeating: " ", count: depth) + "\(role.dropFirst(2)) '\(own.prefix(70))' \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height))")
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { show(c, depth + 1) }
    }
    show(app, 0); exit(0)
}
var roots: [(AXUIElement, String)] = []
func add(_ e: AXUIElement, _ name: String) { if !roots.contains(where: { CFEqual($0.0, e) }) { roots.append((e, name)) } }
for w in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { add(w, get(w, kAXTitleAttribute) as? String ?? "") }
let all = AXUIElementCreateSystemWide(), wide = NSScreen.main!.frame.width
for x in stride(from: wide / 2 - 500, through: wide / 2 + 500, by: 62) { for y in stride(from: 5.0, to: 330, by: 40) { var e: AXUIElement?; if AXUIElementCopyElementAtPosition(all, Float(x), Float(y), &e) == .success, let e { var p: pid_t = 0; AXUIElementGetPid(e, &p); if p == pid { var t = e; while let up = get(t, kAXParentAttribute) { let u = up as! AXUIElement; if (get(u, kAXRoleAttribute) as? String) == "AXApplication" { break }; t = u }; add(t, "island") } } } }
for (r, n) in roots { walk(r, 0, n) }
switch a[1] {
// Every scrolling part, and the first thing in it.
case "scrolls":
    func first(_ e: AXUIElement, _ depth: Int) -> CGRect? { for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { let b = frame(c); if b.height > 0, get(c, kAXRoleAttribute) as? String != "AXScrollArea", get(c, kAXRoleAttribute) as? String != "AXScrollBar" { return b }; if depth < 4, let f = first(c, depth + 1) { return f } }; return nil }
    for s in areas { let b = first(s.e, 0) ?? .zero; print(String(format: "area %.1f,%.1f %.1fx%.1f first %.1f,%.1f %.1fx%.1f above %.1f", s.box.minX, s.box.minY, s.box.width, s.box.height, b.minX, b.minY, b.width, b.height, s.box.minY - b.minY)) }
// Where something is that isn't a button, by its words.
case "place":
    func find(_ e: AXUIElement, _ depth: Int) -> CGRect? {
        guard depth < 70 else { return nil }
        if (get(e, "AXDescription") as? String)?.contains(a[3]) == true { return frame(e) }
        for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { if let hit = find(c, depth + 1) { return hit } }
        return nil
    }
    for (r, _) in roots { if let b = find(r, 0) { print("\(b.minX),\(b.minY) \(b.width)x\(b.height)"); exit(0) } }
    print("none: \(a[3])")
case "list": for (i, x) in items.enumerated() { print("#\(i)\t\(x.role)\t\(x.on ? "" : "off")\t\(x.label)\t\(x.help)\t\(x.value)\t\(Int(x.box.minX)),\(Int(x.box.minY)) \(Int(x.box.width))x\(Int(x.box.height))\t\(x.window)") }
// What has the keyboard.
case "focus":
    guard let e = get(app, kAXFocusedUIElementAttribute) else { print("nothing"); exit(0) }
    let it = e as! AXUIElement; print(["AXRole", "AXSubrole", "AXDescription", "AXTitle", "AXIdentifier"].compactMap { get(it, $0) as? String }.filter { !$0.isEmpty }.joined(separator: " · "), frame(it))
// All words and where they are.
case "spots": for l in lines + heads where l.box.height > 0 { print("\(l.words.replacingOccurrences(of: "\n", with: " "))\t\(Int(l.box.minX)),\(Int(l.box.minY)) \(Int(l.box.width))x\(Int(l.box.height))") }
case "state": print(roots.map { "[\($0.1) \(Int(frame($0.0).width))x\(Int(frame($0.0).height))]" }.joined()); print(items.map { "\($0.label)=\($0.value)\($0.on ? "" : "·off")" }.joined(separator: ";")); print(words.joined(separator: "|"))
case "press":
    let what = a[3], hit = what.hasPrefix("#") ? Int(what.dropFirst()).flatMap { items.indices.contains($0) ? items[$0] : nil } : items.first { $0.on && ($0.label.range(of: what, options: [.regularExpression, .caseInsensitive]) != nil || $0.help.range(of: what, options: [.regularExpression, .caseInsensitive]) != nil) }
    guard let hit else { print("none: \(what)"); exit(1) }
    let r = AXUIElementPerformAction(hit.e, kAXPressAction as CFString); print("pressed \(hit.label) · \(hit.help) → \(r.rawValue)")
case "switch":
    guard let line = lines.first(where: { $0.words == a[3] && $0.box.height > 0 }) else { print("no line '\(a[3])' among", lines.count, lines.suffix(14).map(\.words)); exit(1) }
    let near = items.filter { ["CheckBox", "Switch"].contains($0.role) && abs($0.box.midY - line.box.midY) < 14 && $0.box.minX > line.box.minX }
    guard let hit = near.first else { print("no switch beside it at", line.box, items.filter { ["CheckBox", "Switch"].contains($0.role) }.map(\.box)); exit(1) }
    let was = get(hit.e, "AXValue").map { "\($0)" } ?? "?"
    if a.count > 4 { print("switch at", Int(hit.box.midX), Int(hit.box.midY), "is", was); exit(0) }
    let r = AXUIElementPerformAction(hit.e, kAXPressAction as CFString); usleep(600_000)
    print("switch at", Int(hit.box.midX), Int(hit.box.midY), "was", was, "pressed", r.rawValue, "is", get(hit.e, "AXValue").map { "\($0)" } ?? "?")
case "under":
    let at = CGEvent(source: nil)!.location
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
        let b = w[kCGWindowBounds as String] as! [String: Double], box = CGRect(x: b["X"]!, y: b["Y"]!, width: b["Width"]!, height: b["Height"]!)
        if box.contains(at) { print("   over", w[kCGWindowOwnerName as String] ?? "", w[kCGWindowName as String] ?? "", "layer", w[kCGWindowLayer as String] ?? "", "alpha", w[kCGWindowAlpha as String] ?? "", box) }
    }
case "windows":
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] where (w[kCGWindowOwnerPID as String] as? Int32) == pid { let b = w[kCGWindowBounds as String] as! [String: Double]; print("\(w[kCGWindowNumber as String]!)\t\(w[kCGWindowName as String] ?? "")\t\(Int(b["X"]!)),\(Int(b["Y"]!)),\(Int(b["Width"]!)),\(Int(b["Height"]!))\t\(w[kCGWindowLayer as String]!)") }
default: break
}
