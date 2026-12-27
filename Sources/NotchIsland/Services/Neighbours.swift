import AppKit

/// Hands a text to Apple's Notes, which brings it to your iPhone.
enum AppleNotes {
    static func add(_ text: String, done: @escaping (_ trouble: String?) -> Void) {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        guard !lines.joined().isEmpty else { return done("There’s nothing to send yet") }
        // Notes takes the first line for the title.
        let page = lines.enumerated().map { i, line in i == 0 ? "<h1>\(Tree.escaped(line))</h1>" : "<div>\(line.isEmpty ? "<br>" : Tree.escaped(line))</div>" }.joined()
        let quoted = page.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            NSAppleScript(source: "with timeout of 30 seconds\ntell application id \"com.apple.Notes\" to make new note with properties {body:\"\(quoted)\"}\nend timeout")?.executeAndReturnError(&error)
            let code = error?[NSAppleScript.errorNumber] as? Int
            DispatchQueue.main.async { done(code == nil ? nil : code == -1743 ? "Allow Notes for NotchIsland in System Settings → Privacy & Security → Automation" : "Notes didn’t take it") }
        }
    }
}

/// BetterDisplay controls monitors macOS can't, and tells other apps about every change
/// (its Settings → Application → Integration has to allow that). The notch shows it like the Mac's own.
final class BetterDisplayLink {
    private var watching: [NSObjectProtocol] = []

    /// `isVolume`, how much (0…1), and whether it's silent.
    init(changed: @escaping (_ isVolume: Bool, _ level: Float, _ isMuted: Bool) -> Void) {
        let centre = DistributedNotificationCenter.default()
        watching.append(centre.addObserver(forName: Notification.Name("pro.betterdisplay.BetterDisplay.osd"), object: nil, queue: .main) { note in
            guard let text = note.object as? String, let all = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return }
            func number(_ key: String) -> Double? { (all[key] as? NSNumber)?.doubleValue ?? (all[key] as? String).flatMap(Double.init) }
            let target = (all["controlTarget"] as? String ?? "").lowercased()
            guard let value = number("value"), value.isFinite else { return }
            let most = number("maxValue") ?? 1, level = Float(min(max(most > 0 ? value / most : 0, 0), 1))
            if target.contains("bright") { changed(false, level, false) } else if target.contains("volume") || target.contains("mute") { changed(true, level, target.contains("mute") ? value > 0 : level == 0) }
        })
    }

    deinit { watching.forEach(DistributedNotificationCenter.default().removeObserver) }
}
