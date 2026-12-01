import Foundation

/// Shows whether a Focus mode (Do Not Disturb, Work, Sleep…) is on.
///
/// macOS has no public API for this. The state is read from the Focus database, which macOS only lets
/// apps read with Full Disk Access; without it the state shows as unknown. Turning Focus on and off
/// runs the Shortcuts you pick in Settings (Shortcuts has a built-in "Set Focus" action).
final class FocusMonitor: ObservableObject {
    @Published private(set) var isOn: Bool?
    @Published private(set) var modeName: String?

    /// (on, mode name)
    var onChange: ((Bool, String?) -> Void)?

    private var timer: Timer?
    private let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/DoNotDisturb/DB")

    var canRead: Bool { FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("Assertions.json").path) }

    func start() {
        guard timer == nil else { return }
        read(announce: false)
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.read(announce: true) }
        t.tolerance = 8
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func read(announce: Bool) {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("Assertions.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            if isOn != nil { isOn = nil }
            return
        }
        let records = ((json["data"] as? [[String: Any]])?.first?["storeAssertionRecords"] as? [[String: Any]]) ?? []
        let on = !records.isEmpty
        var name: String?
        if let modeID = (records.first?["assertionDetails"] as? [String: Any])?["assertionDetailsModeIdentifier"] as? String {
            name = modeName(for: modeID)
        }
        let changed = isOn != nil && isOn != on
        isOn = on
        modeName = on ? (name ?? "Focus") : nil
        if announce && changed { onChange?(on, modeName) }
    }

    private func modeName(for identifier: String) -> String? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("ModeConfigurations.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let configs = (json["data"] as? [[String: Any]])?.first?["modeConfigurations"] as? [String: Any],
              let mode = (configs[identifier] as? [String: Any])?["mode"] as? [String: Any]
        else {
            return identifier.contains("default") ? "Do Not Disturb" : nil
        }
        return mode["name"] as? String
    }
}
