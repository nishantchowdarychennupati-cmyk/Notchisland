// Test only: sees NotchIsland the way VoiceOver does, and presses its buttons.
// ui list <pid> · ui press <pid> <words or #number> · ui windows <pid> · ui state <pid>
import AppKit
let a = CommandLine.arguments, pid = pid_t(a[2])!, app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 3)
func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func frame(_ e: AXUIElement) -> CGRect { var p = CGPoint.zero, s = CGSize.zero; if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }; return CGRect(origin: p, size: s) }
struct Item { let e: AXUIElement, role: String, label: String, help: String, value: String, on: Bool, box: CGRect, window: String }
var items: [Item] = [], seen = 0, words: [String] = []
let wanted: Set<String> = ["AXButton", "AXMenuButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXSlider", "AXIncrementor", "AXTextField", "AXTextArea", "AXLink", "AXDisclosureTriangle", "AXSwitch"]
func text(_ e: AXUIElement, _ depth: Int) -> [String] { var out = ["AXDescription", "AXTitle", "AXValue"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }; if depth < 3 { for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { out += text(c, depth + 1) } }; return out }
func walk(_ e: AXUIElement, _ depth: Int, _ window: String) {
    seen += 1; guard seen < 6000, depth < 70 else { return }
    let role = get(e, kAXRoleAttribute) as? String ?? ""
    if role == "AXStaticText", let v = get(e, "AXValue") as? String { words.append(v) }
    if wanted.contains(role) {
        let own = ["AXDescription", "AXTitle"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }
        items.append(Item(e: e, role: String(role.dropFirst(2)), label: (own.isEmpty ? text(e, 0) : own).joined(separator: " ").prefix(70).description, help: (get(e, kAXHelpAttribute) as? String ?? "").prefix(110).description, value: "\(get(e, "AXValue") ?? "" as AnyObject)".prefix(30).description, on: (get(e, kAXEnabledAttribute) as? Bool) ?? true, box: frame(e), window: window))
    }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1, window) }
}
var roots: [(AXUIElement, String)] = []
func add(_ e: AXUIElement, _ name: String) { if !roots.contains(where: { CFEqual($0.0, e) }) { roots.append((e, name)) } }
for w in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { add(w, get(w, kAXTitleAttribute) as? String ?? "") }
let all = AXUIElementCreateSystemWide(), wide = NSScreen.main!.frame.width
for x in stride(from: wide / 2 - 500, through: wide / 2 + 500, by: 62) { for y in stride(from: 5.0, to: 330, by: 40) { var e: AXUIElement?; if AXUIElementCopyElementAtPosition(all, Float(x), Float(y), &e) == .success, let e { var p: pid_t = 0; AXUIElementGetPid(e, &p); if p == pid { var t = e; while let up = get(t, kAXParentAttribute) { let u = up as! AXUIElement; if (get(u, kAXRoleAttribute) as? String) == "AXApplication" { break }; t = u }; add(t, "island") } } } }
for (r, n) in roots { walk(r, 0, n) }
switch a[1] {
case "list": for (i, x) in items.enumerated() { print("#\(i)\t\(x.role)\t\(x.on ? "" : "off")\t\(x.label)\t\(x.help)\t\(x.value)\t\(Int(x.box.minX)),\(Int(x.box.minY)) \(Int(x.box.width))x\(Int(x.box.height))\t\(x.window)") }
case "state": print(roots.map { "[\($0.1) \(Int(frame($0.0).width))x\(Int(frame($0.0).height))]" }.joined()); print(items.map { "\($0.label)=\($0.value)\($0.on ? "" : "·off")" }.joined(separator: ";")); print(words.joined(separator: "|"))
case "press":
    let what = a[3], hit = what.hasPrefix("#") ? Int(what.dropFirst()).flatMap { items.indices.contains($0) ? items[$0] : nil } : items.first { $0.on && ($0.label.range(of: what, options: [.regularExpression, .caseInsensitive]) != nil || $0.help.range(of: what, options: [.regularExpression, .caseInsensitive]) != nil) }
    guard let hit else { print("none: \(what)"); exit(1) }
    let r = AXUIElementPerformAction(hit.e, kAXPressAction as CFString); print("pressed \(hit.label) · \(hit.help) → \(r.rawValue)")
case "windows":
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] where (w[kCGWindowOwnerPID as String] as? Int32) == pid { let b = w[kCGWindowBounds as String] as! [String: Double]; print("\(w[kCGWindowNumber as String]!)\t\(w[kCGWindowName as String] ?? "")\t\(Int(b["X"]!)),\(Int(b["Y"]!)),\(Int(b["Width"]!)),\(Int(b["Height"]!))\t\(w[kCGWindowLayer as String]!)") }
default: break
}
