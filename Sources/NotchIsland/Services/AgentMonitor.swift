import AppKit

/// AI Coding: follows your Claude Code sessions in the terminal. Claude Code "hooks" tell NotchIsland
/// (on this Mac only) when you send a prompt, when Claude needs your input, and when it finishes.
final class AgentMonitor: ObservableObject {
    enum State: String {
        case working, needsInput, done
    }

    struct Session: Identifiable, Equatable {
        let id: String
        /// "Claude Code", "Codex"…
        var tool = "Claude Code"
        var project: String
        var folder: String
        var state: State
        var message: String
        var updated: Date
    }

    @Published private(set) var sessions: [Session] = []

    /// (project, state, message) for alerts in the notch.
    var onEvent: ((String, State, String) -> Void)?

    var working: [Session] { sessions.filter { $0.state == .working && Date().timeIntervalSince($0.updated) < Self.longest } }
    /// Stopping an assistant with ⌃C tells nobody. After this long without a word it isn't shown as working any more.
    private static let longest: TimeInterval = 90 * 60

    /// Called by the local bridge with a Claude Code hook's JSON payload.
    func handle(_ json: [String: Any]) {
        let event = json["hook_event_name"] as? String ?? ""
        let tool = AgentTool(rawValue: json["notchisland_from"] as? String ?? "")?.title ?? "Claude Code"
        let id = json["session_id"] as? String ?? json["conversation_id"] as? String ?? json["trajectory_id"] as? String ?? tool
        let folder = json["cwd"] as? String ?? (json["workspace_roots"] as? [String])?.first ?? ""
        let project = folder.isEmpty ? tool : URL(fileURLWithPath: folder).lastPathComponent
        let state: State
        var message = json["message"] as? String ?? ""
        switch event {
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "SubagentStop", "BeforeAgent", "beforeSubmitPrompt", "PreInvocation":
            state = .working
            if message.isEmpty { message = event == "UserPromptSubmit" ? "Working on your prompt…" : "Working…" }
        case "Notification", "PermissionRequest":
            state = .needsInput
            if message.isEmpty { message = "\(tool) needs your OK" }
        case "Stop", "AfterAgent", "stop":
            state = .done
            message = "Finished"
        case "SessionEnd":
            sessions.removeAll { $0.id == id }
            return
        default:
            return
        }
        let previous = sessions.first { $0.id == id }?.state
        let session = Session(id: id, tool: tool, project: project, folder: folder, state: state, message: message, updated: Date())
        if let index = sessions.firstIndex(where: { $0.id == id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        sessions = Array(sessions.sorted { $0.updated > $1.updated }.prefix(8))
        if state != .working || previous == nil { onEvent?(project, state, message) }
        expireLater()
    }

    private var expiry: DispatchWorkItem?

    /// Lets go of a session that has said nothing for too long, at that moment rather than at the next change.
    private func expireLater() {
        expiry?.cancel()
        guard let oldest = sessions.filter({ $0.state == .working }).map(\.updated).min() else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for i in self.sessions.indices where self.sessions[i].state == .working && Date().timeIntervalSince(self.sessions[i].updated) >= Self.longest {
                self.sessions[i].state = .done
                self.sessions[i].message = "No news for a while"
            }
            self.expireLater()
        }
        expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(oldest.addingTimeInterval(Self.longest).timeIntervalSinceNow, 1) + 1, execute: work)
    }

    /// Its question has been answered, so it's working again.
    func carryOn(_ id: String) {
        guard let index = sessions.firstIndex(where: { $0.id == id }), sessions[index].state == .needsInput else { return }
        sessions[index].state = .working
        sessions[index].message = "Working…"
        sessions[index].updated = Date()
        expireLater()
    }

    func clearFinished() {
        sessions.removeAll { $0.state == .done }
    }

    /// Opens the Terminal app (or iTerm/Warp if that's what you use) so you can answer Claude.
    func openTerminal() {
        for id in ["com.mitchellh.ghostty", "dev.warp.Warp-Stable", "com.googlecode.iterm2", "com.apple.Terminal"] {
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                running.activate()
                return
            }
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"))
    }

    // MARK: Hook setup

    static var settingsURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json")
    }

    static let hookCommand = "curl -s -m 2 -X POST http://127.0.0.1:\(BrowserBridge.port)/agent -H 'X-NotchIsland: 1' -H 'Content-Type: application/json' --data-binary @- >/dev/null 2>&1 || true"

    static let hookEvents = ["UserPromptSubmit", "Notification", "Stop", "SessionEnd"]

    private static var installedCache: (value: Bool, at: Date)?

    /// Read at most every few seconds: views ask for this each time they redraw.
    static var isInstalled: Bool {
        if let known = installedCache, Date().timeIntervalSince(known.at) < 5 { return known.value }
        let value = readInstalled()
        installedCache = (value, Date())
        return value
    }

    private static func readInstalled() -> Bool {
        guard let data = try? Data(contentsOf: settingsURL), let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("127.0.0.1:\(BrowserBridge.port)/agent")
    }

    /// Adds NotchIsland's hooks to ~/.claude/settings.json (keeping a backup and everything already there).
    static func installHooks() -> String? {
        let entry: [String: Any] = ["hooks": [["type": "command", "command": hookCommand]]]
        return changeHooks { hooks in
            for event in hookEvents {
                var list = hooks[event] as? [[String: Any]] ?? []
                if !list.contains(where: { runs("/agent", in: $0) }) { list.append(entry) }
                hooks[event] = list
            }
        }
    }

    /// Waits for your answer and prints it for Claude Code. When this app isn't running it ends at once, without a word.
    private static let askCommand = "curl -s -m 110 -X POST http://127.0.0.1:\(BrowserBridge.port)/agent/ask -H 'X-NotchIsland: 1' -H 'Content-Type: application/json' --data-binary @- 2>/dev/null || true"

    /// Lets Claude Code's questions ("May I run this?") be answered in the notch, or no longer.
    static func setAnswers(_ on: Bool) -> String? {
        changeHooks { hooks in
            var list = hooks["PermissionRequest"] as? [[String: Any]] ?? []
            list.removeAll { runs("/agent/ask", in: $0) }
            if on { list.append(["hooks": [["type": "command", "command": askCommand, "timeout": 120]]]) }
            hooks["PermissionRequest"] = list.isEmpty ? nil : list
        }
    }

    private static func runs(_ part: String, in group: [String: Any]) -> Bool {
        ((group["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(":\(BrowserBridge.port)" + part) == true }
    }

    /// Reads Claude Code's settings, changes the hooks in them and writes them back. Returns what went wrong, if anything.
    private static func changeHooks(_ change: (inout [String: Any]) -> Void) -> String? {
        defer { installedCache = nil }
        let fm = FileManager.default
        var settings: [String: Any] = [:]
        if let data = try? Data(contentsOf: settingsURL) {
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "Your Claude Code settings file isn't valid JSON, so it wasn't changed."
            }
            settings = parsed
            try? fm.removeItem(at: settingsURL.appendingPathExtension("notchisland-backup"))
            try? fm.copyItem(at: settingsURL, to: settingsURL.appendingPathExtension("notchisland-backup"))
        }
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        change(&hooks)
        settings["hooks"] = hooks.isEmpty ? nil : hooks
        do {
            try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: settingsURL, options: .atomic)
            return nil
        } catch {
            return "Couldn't write ~/.claude/settings.json: \(error.localizedDescription)"
        }
    }
}
