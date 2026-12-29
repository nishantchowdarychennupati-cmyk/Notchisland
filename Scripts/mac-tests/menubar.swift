// Test only. menubar list: every app's icons on the right of the menu bar, as Accessibility sees them. menubar press <words>: presses one.
// menubar make <n>: puts n icons of its own there, each with a menu, and stays.
import AppKit
let a = CommandLine.arguments
func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success ? v : nil }
func box(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = get(e, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = get(e, kAXSizeAttribute) { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
if a[1] == "make" {
    final class D: NSObject, NSApplicationDelegate {
        var items: [NSStatusItem] = []
        func applicationDidFinishLaunching(_ n: Notification) {
            for i in 1...Int(CommandLine.arguments[2])! {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.title = "Icon\(i)"; let m = NSMenu(); m.addItem(withTitle: "Menu of icon \(i)", action: nil, keyEquivalent: ""); m.addItem(withTitle: "Second line", action: nil, keyEquivalent: ""); item.menu = m; items.append(item)
            }
        }
    }
    let d = D(); NSApplication.shared.delegate = d; NSApp.setActivationPolicy(.accessory); NSApp.run()
}
for app in NSWorkspace.shared.runningApplications {
    let e = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(e, 1)
    guard let bar = get(e, "AXExtrasMenuBar") else { continue }
    for item in (get(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement]) ?? [] {
        var names: CFArray?; AXUIElementCopyActionNames(item, &names)
        let title = get(item, kAXTitleAttribute) as? String ?? "", about = get(item, kAXDescriptionAttribute) as? String ?? "", id = get(item, kAXIdentifierAttribute) as? String ?? ""
        print(app.localizedName ?? "?", app.bundleIdentifier ?? "", "title:", title, "about:", about, "id:", id, "at", box(item), (names as? [String]) ?? [], separator: "\t")
        if a[1] == "press", (title + about + id).contains(a[2]) { let t = Date(); print("PRESS", AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue, String(format: "%.2f s", Date().timeIntervalSince(t))) }
    }
}
