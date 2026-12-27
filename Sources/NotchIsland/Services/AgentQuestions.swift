import AppKit

/// "Claude wants to run `npm test`", answered from the notch instead of going back to the terminal.
///
/// Claude Code asks through one of its hooks and waits for the reply. No reply means it asks in the terminal as it
/// always does, so nothing depends on this app. When the terminal is in front the question is left to the terminal, and
/// it goes back there the moment you switch to it.
final class AgentQuestions: ObservableObject {
    struct Question: Identifiable, Equatable {
        let id: String
        let session: String
        let project: String
        /// "Run a command", "Change a file"…
        let title: String
        /// The command, the file or the page.
        let what: String
        let isCode: Bool
        /// All of it can be read in the notch. Anything longer has to be read in the terminal before it's allowed.
        let isShownInFull: Bool
    }

    enum Answer { case allow, deny, leave }

    @Published private(set) var open: [Question] = []
    var onQuestion: ((Question) -> Void)?
    /// Answered here, answered in the terminal, or nobody waits for it any more.
    var onGone: ((Question) -> Void)?

    /// How long a question can wait for you here. (The hook itself gives up a little later.)
    static let patience: TimeInterval = 100
    private var replies: [String: (Data?) -> Void] = [:]
    private var observer: NSObjectProtocol?

    init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if Self.isTerminal(app?.bundleIdentifier) { self?.leaveAll() }
        }
    }

    /// `reply` takes what the hook should print. Nothing means "ask in the terminal".
    func ask(_ id: String, _ json: [String: Any], reply: @escaping (Data?) -> Void) {
        let tool = json["tool_name"] as? String ?? ""
        let input = json["tool_input"] as? [String: Any] ?? [:]
        // Questions with several answers, and plans to approve, need more than a yes or a no.
        guard Preferences.shared.agentAnswers, !tool.isEmpty, !["AskUserQuestion", "ExitPlanMode"].contains(tool),
              !Self.isTerminal(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) else { return reply(nil) }
        let folder = json["cwd"] as? String ?? ""
        let (title, what, isCode) = Self.words(tool, input)
        let question = Question(id: id, session: json["session_id"] as? String ?? "", project: folder.isEmpty ? "Claude Code" : URL(fileURLWithPath: folder).lastPathComponent,
                                title: title, what: what, isCode: isCode, isShownInFull: Self.fits(what))
        replies[id] = reply
        open.append(question)
        onQuestion?(question)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in self?.answer(id, .leave) }
    }

    func answer(_ id: String, _ answer: Answer) {
        guard let index = open.firstIndex(where: { $0.id == id }) else { return }
        let question = open.remove(at: index)
        let reply = replies.removeValue(forKey: id)
        switch answer {
        case .leave: reply?(nil)
        case .allow: reply?(Self.decision(["behavior": "allow"]))
        case .deny: reply?(Self.decision(["behavior": "deny", "message": "The user said no to this."]))
        }
        onGone?(question)
    }

    /// Claude Code has stopped waiting: it was answered in the terminal, or the session ended.
    func forget(_ id: String) {
        replies[id] = nil
        guard let index = open.firstIndex(where: { $0.id == id }) else { return }
        onGone?(open.remove(at: index))
    }

    func leaveAll() { open.map(\.id).forEach { answer($0, .leave) } }

    /// The session has moved on, so whatever it was asking has been settled.
    func leave(session: String) { open.filter { $0.session == session }.map(\.id).forEach { answer($0, .leave) } }

    private static func decision(_ decision: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision]])
    }

    // MARK: Words

    /// What a tool is about to do, in a title and the part that matters.
    static func words(_ tool: String, _ input: [String: Any]) -> (title: String, what: String, isCode: Bool) {
        func text(_ key: String) -> String? { (input[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        switch tool {
        case "Bash", "PowerShell", "Monitor": return ("Run a command", text("command") ?? "", true)
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            return (tool == "Write" ? "Write a file" : "Change a file", text("file_path") ?? text("notebook_path") ?? "", true)
        case "Read": return ("Read a file", text("file_path") ?? "", true)
        case "WebFetch": return ("Open a web page", text("url") ?? "", true)
        case "WebSearch": return ("Search the web", text("query") ?? "", true)
        default:
            // Tools from elsewhere: "mcp__github__create_issue" → "Use create issue (github)", with everything it's given.
            let parts = tool.components(separatedBy: "__")
            let name = parts.count > 2 ? "\(parts[2...].joined(separator: " ").replacingOccurrences(of: "_", with: " ")) (\(parts[1]))" : tool
            let given = (try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys, .withoutEscapingSlashes])).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            return ("Use \(name)", given == "{}" ? "" : given, true)
        }
    }

    /// Whether the card has room for all of it, and nothing in it can hide the rest.
    /// (Three lines of 42 letters, though the card has room for a few more: lines break between words.)
    static func fits(_ what: String) -> Bool {
        guard !what.isEmpty, what.utf16.count <= 400 else { return false }
        let lines = what.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { total, line in
            // Chinese, Japanese and Korean letters and emoji take the room of two; a tab that of four.
            let columns = line.reduce(0) { $0 + ($1 == "\t" ? 4 : ($1.unicodeScalars.contains { $0.value > 0x10FF } ? 2 : 1)) }
            return total + max(1, (columns + 41) / 42)
        }
        guard lines <= 3 else { return false }
        return !what.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            // Characters that aren't seen, or that turn the writing direction around.
            case .control: return scalar != "\n" && scalar != "\t"
            case .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: return true
            default: return false
            }
        }
    }

    // MARK: Terminals

    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty",
        "com.github.wez.wezterm", "co.zeit.hyper", "org.tabby", "com.raphaelamorim.rio", "com.cmuxterm.app", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders",
        "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.Zed", "com.google.antigravity", "com.apple.dt.Xcode", "com.anthropic.claudefordesktop"
    ]

    /// Somewhere Claude Code can be talked to: a terminal, an editor with one, or Claude itself.
    static func isTerminal(_ id: String?) -> Bool {
        guard let id else { return false }
        return terminals.contains(id) || id.hasPrefix("com.jetbrains.")
    }
}
