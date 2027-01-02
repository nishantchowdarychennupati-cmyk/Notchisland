// Test only: lists the buttons NotchIsland really has on screen, with their places.
import AppKit
let pid = pid_t(CommandLine.arguments[1])!, app = AXUIElementCreateApplication(pid)
func get(_ e: AXUIElement, _ k: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
var seen = 0
func walk(_ e: AXUIElement, _ depth: Int) {
    seen += 1; guard seen < 4000, depth < 60 else { return }
    let role = get(e, kAXRoleAttribute) as? String ?? ""
    if role == "AXButton" || role == "AXMenuButton" || role == "AXCheckBox" {
        var p = CGPoint.zero, s = CGSize.zero
        if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
        if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        var words = ["AXDescription", "AXTitle", "AXHelp", "AXValue"].compactMap { get(e, $0) as? String }.filter { !$0.isEmpty }
        for c in (get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(3) { words += ["AXDescription", "AXValue"].compactMap { get(c, $0) as? String } }
        print("\(Int(p.x + s.width / 2))\t\(Int(p.y + s.height / 2))\t\(Int(s.width))x\(Int(s.height))\t\(words.joined(separator: " | "))")
    }
    for c in get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(c, depth + 1) }
}
for w in get(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] { walk(w, 0) }
// Panels that aren't listed as windows are found by touching them.
if seen == 0 {
    let all = AXUIElementCreateSystemWide(); var tops: [AXUIElement] = []
    for x in stride(from: 100.0, to: 1600, by: 50) { for y in stride(from: 4.0, to: 300, by: 24) { var e: AXUIElement?; if AXUIElementCopyElementAtPosition(all, Float(x), Float(y), &e) == .success, let e { var p: pid_t = 0; AXUIElementGetPid(e, &p); if p == pid { var t = e; while let up = get(t, kAXParentAttribute) { let u = up as! AXUIElement; if (get(u, kAXRoleAttribute) as? String) == "AXApplication" { break }; t = u }; if !tops.contains(where: { CFEqual($0, t) }) { tops.append(t) } } } } }
    for t in tops { walk(t, 0) }
}
if seen == 0 { print("no windows", AXIsProcessTrusted()) }
