// Test only. beat <pid> <seconds>: asks the app something 60 times a second and says how long its main thread took to answer.
import AppKit
let pid = pid_t(CommandLine.arguments[1])!, end = Date().addingTimeInterval(Double(CommandLine.arguments[2])!), app = AXUIElementCreateApplication(pid)
AXUIElementSetMessagingTimeout(app, 20); var waits: [Double] = [], failed = 0
while Date() < end { var v: CFTypeRef?; let t = Date(); let r = AXUIElementCopyAttributeValue(app, kAXHiddenAttribute as CFString, &v); waits.append(Date().timeIntervalSince(t) * 1000); if r == .cannotComplete { failed += 1 }; usleep(16_000) }
let s = waits.sorted(), total = waits.filter { $0 > 100 }.reduce(0, +)
print(String(format: "%d answers, half within %.0f ms, 95%% within %.0f ms, longest %.0f ms, over 100 ms: %d (%.1f s in all), no answer: %d", s.count, s[s.count / 2], s[s.count * 95 / 100], s.last!, waits.filter { $0 > 100 }.count, total / 1000, failed))
