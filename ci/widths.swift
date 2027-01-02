// Test only: how wide the pictures in the island's header really are, asked in two ways, beside what I had assumed.
import SwiftUI
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
func hosted(_ v: some View) -> String { let s = NSHostingView(rootView: v).fittingSize; return String(format: "%.2f", s.width) }
for (size, weight, kit, names) in [(12.0, Font.Weight.medium, NSFont.Weight.medium, ["sun.max.fill", "moon.stars.fill", "cloud.sun.fill", "cloud.moon.fill", "cloud.fill", "cloud.fog.fill", "cloud.drizzle.fill", "cloud.rain.fill", "cloud.heavyrain.fill", "cloud.snow.fill", "cloud.bolt.rain.fill"]), (15, .regular, .regular, ["battery.100", "battery.75", "battery.50", "battery.25", "battery.0"]), (11, .regular, .regular, ["cup.and.saucer.fill", "moon.fill"])] {
    for n in names {
        let i = NSImage(systemSymbolName: n, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: kit))
        print("\(n) \(size): SwiftUI \(hosted(Image(systemName: n).font(.system(size: size, weight: weight)))) NSImage \(String(format: "%.2f", i?.size.width ?? 0)) aligned \(String(format: "%.2f", i?.alignmentRect.width ?? 0))")
    }
}
for t in ["28°", "-12°", "100°", "100%"] {
    let f = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    print("\(t): SwiftUI \(hosted(Text(t).monospacedDigit().font(.system(size: 12, weight: .medium)))) NSString \(String(format: "%.2f", (t as NSString).size(withAttributes: [.font: f]).width))")
}
for t in ["Screen Time", "Dashboard", "Clipboard", "Now Playing", "Teleprompter", "Modules", "World"] { for s in [13.0, 12, 11, 10] {
    print("\(t) \(s): SwiftUI \(hosted(Text(t).font(.system(size: s, weight: .semibold)).lineLimit(1))) NSString \(String(format: "%.2f", (t as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: s, weight: .semibold)]).width))")
} }
