import Foundation

/// Shows whether a Focus mode (Do Not Disturb, Work, Sleep…) is on.
///
/// macOS has no public API for this. The state is read from the Focus database, which macOS only lets
/// apps read with Full Disk Access; without it the state shows as unknown. Turning Focus on and off
/// runs the Shortcuts you pick in Settings (Shortcuts has a built-in "Set Focus" action).
///
/// It watches the folder instead of checking on a timer, so a change shows at once and nothing runs in
/// between. Without permission it does nothing at all.
final class FocusMonitor: ObservableObject {
    @Published private(set) var isOn: Bool?
    @Published private(set) var modeName: String?

    /// (on, mode name)
    var onChange: ((Bool, String?) -> Void)?

    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/DoNotDisturb/DB")

    var canRead: Bool { FileManager.default.isReadableFile(atPath: folder.appendingPathComponent("Assertions.json").path) }

    func start() {
        guard source == nil else { return }
        read(announce: false)
        guard canRead else { return }
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .rename], queue: .main)
        watcher.setEventHandler { [weak self] in
            // The database is rewritten in a few steps; read it once they're done.
            self?.pending?.cancel()
            let work = DispatchWorkItem { self?.read(announce: true) }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
        watcher.setCancelHandler { close(descriptor) }
        watcher.resume()
        source = watcher
    }

    func stop() {
        pending?.cancel()
        source?.cancel()
        source = nil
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
        if isOn != on { isOn = on }
        let newName = on ? (name ?? "Focus") : nil
        if modeName != newName { modeName = newName }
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
