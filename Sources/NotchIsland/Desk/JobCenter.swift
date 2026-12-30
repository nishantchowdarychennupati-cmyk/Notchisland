import AppKit
import Combine

/// Something your Mac (or an agent on it) is working on.
struct DeskJob: Identifiable, Equatable {
    enum State: String {
        case running, needs, done, failed, finished
        var isOver: Bool { self == .done || self == .failed || self == .finished }
        /// The one that matters most is shown first.
        var weight: Int { [.needs: 4, .failed: 3, .done: 2, .finished: 2, .running: 1][self] ?? 0 }
        var title: String {
            switch self {
            case .running: return "Running"
            case .needs: return "Needs you"
            case .done: return "Done"
            case .failed: return "Failed"
            case .finished: return "Finished"
            }
        }
        var color: NSColor {
            switch self {
            case .running: return .white
            case .needs: return NSColor(red: 1, green: 0.68, blue: 0.1, alpha: 1)
            case .done: return NSColor(red: 0.2, green: 0.82, blue: 0.42, alpha: 1)
            case .failed: return NSColor(red: 0.98, green: 0.25, blue: 0.22, alpha: 1)
            case .finished: return NSColor(red: 0.2, green: 0.52, blue: 1, alpha: 1)
            }
        }
        var symbol: String {
            switch self {
            case .running: return "circle.dotted"
            case .needs: return "hand.raised.fill"
            case .done: return "checkmark.circle.fill"
            case .failed: return "xmark.octagon.fill"
            case .finished: return "flag.checkered"
            }
        }
    }

    let id: String
    var title: String
    var detail = ""
    var state = State.running
    var started = Date()
    var ended: Date?
    var progress: Double?
    /// The app it runs in, and its Terminal tab.
    var pid: Int32?
    var tty: String?
    /// Backups and charging never light up the screen.
    var isQuiet = false

    func length(at date: Date) -> String { JobCenter.length((ended ?? date).timeIntervalSince(started)) }
}

/// Keeps the list of jobs: what agents and the `notch` command report, and what can be noticed on this Mac.
final class JobCenter: ObservableObject {
    @Published private(set) var jobs: [DeskJob] = []
    /// What ended or asked for you since the display came up, for the summary when you're back.
    @Published private(set) var missed: [DeskJob] = []
    /// A job needs you or has ended.
    var onSignal: ((DeskJob) -> Void)?

    private let store = DeskStore.shared
    private let agents: AgentMonitor
    private let downloads: DownloadMonitor
    private let battery: BatteryMonitor
    private var timer: Timer?
    private let queue = DispatchQueue(label: "notchisland.jobs", qos: .utility)
    private var busy = false
    private var cancellables = Set<AnyCancellable>()
    /// Servers never finish, so they aren't jobs.
    private var servers: Set<Int32> = []
    private var heat: [String: Int] = [:]

    init(agents: AgentMonitor, downloads: DownloadMonitor, battery: BatteryMonitor) {
        self.agents = agents
        self.downloads = downloads
        self.battery = battery
        agents.$sessions.receive(on: DispatchQueue.main).sink { [weak self] in self?.follow(agents: $0) }.store(in: &cancellables)
        downloads.$items.receive(on: DispatchQueue.main).sink { [weak self] in self?.follow(downloads: $0) }.store(in: &cancellables)
    }

    var important: DeskJob? { jobs.filter { !$0.isQuiet || $0.state == .running }.max { ($0.state.weight, $0.started) < ($1.state.weight, $1.started) } }
    var running: [DeskJob] { jobs.filter { !$0.state.isOver } }

    static func length(_ seconds: Double) -> String {
        let s = Int(max(seconds, 0))
        if s >= 3600 { return "\(s / 3600)h \(String(format: "%02d", s % 3600 / 60))m" }
        return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s"
    }

    // MARK: Changes

    private func put(_ job: DeskJob) {
        let old = jobs.first { $0.id == job.id }
        var job = job
        if let old, old.state.isOver == job.state.isOver || job.state.isOver { job.started = old.started }
        if job.state.isOver, job.ended == nil { job.ended = old?.ended ?? Date() }
        guard old != job else { return }
        if let index = jobs.firstIndex(where: { $0.id == job.id }) { jobs[index] = job } else { jobs.insert(job, at: 0) }
        jobs.sort { ($0.state.weight, $0.started) > ($1.state.weight, $1.started) }
        if jobs.count > 12, let last = jobs.lastIndex(where: { $0.state.isOver }) { jobs.remove(at: last) }
        guard old?.state != job.state, job.state != .running else { return }
        missed.removeAll { $0.id == job.id }
        missed.insert(job, at: 0)
        if missed.count > 8 { missed.removeLast() }
        // One that was already over when first seen isn't news.
        if !job.isQuiet, old != nil || job.state == .needs || job.id.hasPrefix("cmd-") { onSignal?(job) }
    }

    func remove(_ id: String) { jobs.removeAll { $0.id == id } }
    func clearOver() { jobs.removeAll { $0.state.isOver } }
    func forgetMissed() { if !missed.isEmpty { missed = [] } }

    private func follow(agents sessions: [AgentMonitor.Session]) {
        for session in sessions {
            put(DeskJob(id: "agent-" + session.id, title: session.tool, detail: session.state == .needsInput ? session.message : session.project,
                        state: session.state == .working ? .running : (session.state == .needsInput ? .needs : .done)))
        }
        for job in jobs where job.id.hasPrefix("agent-") && !sessions.contains(where: { "agent-" + $0.id == job.id }) && !job.state.isOver { remove(job.id) }
    }

    private func follow(downloads items: [DownloadMonitor.Item]) {
        guard store.s.watchDownloads else { return }
        var live = Set<String>()
        for item in items {
            let id = "down-\(item.id.hashValue)"
            live.insert(id)
            put(DeskJob(id: id, title: item.name, detail: "Downloading", progress: item.fraction))
        }
        for job in jobs where job.id.hasPrefix("down-") && !live.contains(job.id) && !job.state.isOver {
            // A browser only gives the file its own name once it's complete, so that's how to tell a finished download
            // from a stopped one. (How far it got doesn't say: some sites never tell how big a file is.)
            let file = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.appendingPathComponent(job.title).path
            queue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                let isThere = file.map(FileManager.default.fileExists(atPath:)) ?? false
                DispatchQueue.main.async {
                    guard let self, var over = self.jobs.first(where: { $0.id == job.id }), !over.state.isOver else { return }
                    over.state = isThere ? .done : .finished
                    over.detail = isThere ? "Downloaded" : "Stopped"
                    self.put(over)
                }
            }
        }
    }

    /// From the `notch` command.
    func handle(_ json: [String: Any]) {
        guard let id = json["id"] as? String else { return }
        let key = "cmd-" + id.prefix(60)
        if json["remove"] as? Bool == true { return remove(key) }
        var job = DeskJob(id: key, title: String((json["title"] as? String ?? "Job").prefix(120)), detail: String((json["detail"] as? String ?? "").prefix(120)))
        switch json["state"] as? String ?? "" {
        case "needs-you": job.state = .needs
        case "done": job.state = .done
        case "failed": job.state = .failed
        case "finished": job.state = .finished
        default: job.state = .running
        }
        job.progress = (json["progress"] as? NSNumber).map { min(max($0.doubleValue, 0), 1) }
        job.pid = (json["pid"] as? NSNumber)?.int32Value
        job.tty = json["tty"] as? String
        put(job)
    }

    // MARK: Watching

    /// Looks around only while someone can see the result.
    func setWatching(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { return }
        scan()
        let t = Timer(timeInterval: 4, repeats: true) { [weak self] _ in self?.scan() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private struct Row { let pid: Int32, parent: Int32, tty: String, seconds: Int, cpu: Double, command: String }

    private static let tools: Set<String> = ["cargo", "rustc", "npm", "pnpm", "yarn", "bun", "make", "gmake", "ninja", "cmake", "xcodebuild", "swift", "docker", "brew",
                                             "go", "gradle", "gradlew", "mvn", "bazel", "pytest", "jest", "vitest", "tsc", "webpack", "vite", "terraform", "ansible-playbook",
                                             "pip", "pip3", "uv", "poetry", "ffmpeg", "rsync", "wget", "curl", "git", "rake", "bundle", "mix", "dotnet", "flutter", "just", "tox", "conda"]
    private static let renderers = ["Final Cut Pro": "Final Cut Pro", "Compressor": "Compressor", "Adobe Premiere Pro": "Premiere Pro", "Adobe Media Encoder": "Media Encoder",
                                    "Blender": "Blender", "HandBrake": "HandBrake", "DaVinci Resolve": "DaVinci Resolve", "aerender": "After Effects"]

    static func output(_ path: String, _ arguments: [String]) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private func scan() {
        let s = store.s
        if s.watchCharging, battery.hasBattery, battery.isPluggedIn {
            let full = battery.level >= 100
            put(DeskJob(id: "battery", title: "Battery", detail: full ? "Full" : "Charging", state: full ? .done : .running, progress: Double(battery.level) / 100, isQuiet: true))
        } else {
            remove("battery")
        }
        guard !busy else { return }
        busy = true
        let known = servers
        queue.async { [weak self] in
            let rows = Self.output("/bin/ps", ["-axo", "pid=,ppid=,tty=,etime=,pcpu=,command="]).split(separator: "\n").compactMap(Self.row)
            var found: [DeskJob] = [], newServers = known, hot: [(name: String, cpu: Double, pid: Int32)] = []
            if s.watchCommands {
                let parents = Dictionary(rows.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
                for row in rows where row.tty != "??" && row.seconds >= s.commandSeconds && !known.contains(row.pid) {
                    let name = Self.name(row.command)
                    guard Self.tools.contains(name), !row.command.contains("NotchIsland"), let parent = parents[row.parent],
                          ["zsh", "bash", "fish", "sh", "nu"].contains(Self.name(parent.command)), !parent.command.contains("/notch ") else { continue }
                    // Something waiting for connections is a server, not a job.
                    if !Self.output("/usr/sbin/lsof", ["-nP", "-a", "-p", "\(row.pid)", "-iTCP", "-sTCP:LISTEN"]).isEmpty { newServers.insert(row.pid); continue }
                    let words = row.command.split(separator: " ")
                    let title = ([name] + words.dropFirst().prefix(4).map(String.init)).joined(separator: " ")
                    found.append(DeskJob(id: "tty-\(row.pid)", title: String(title.prefix(60)), detail: "Terminal", started: Date().addingTimeInterval(-Double(row.seconds)), pid: row.pid, tty: row.tty))
                }
            }
            if s.watchXcode {
                let services = Set(rows.filter { $0.command.contains("SWBBuildService") || $0.command.contains("XCBBuildService") }.map(\.pid))
                if rows.contains(where: { services.contains($0.parent) && ($0.command.contains("swift-frontend") || $0.command.contains("clang") || $0.command.contains("/ld")) }) {
                    found.append(DeskJob(id: "xcode", title: "Xcode build", detail: "Building"))
                }
            }
            if s.watchRenders {
                for (key, name) in Self.renderers {
                    let mine = rows.filter { $0.command.contains(key + ".app/") || $0.command.hasSuffix(key) }
                    if let first = mine.first { hot.append((name, mine.reduce(0) { $0 + $1.cpu }, first.pid)) }
                }
            }
            if s.watchBackups {
                let status = Self.output("/usr/bin/tmutil", ["status"])
                if status.contains("Running = 1") {
                    let percent = status.range(of: #"Percent = "?([0-9.]+)"#, options: .regularExpression).map { status[$0].filter { $0.isNumber || $0 == "." } }.flatMap(Double.init)
                    found.append(DeskJob(id: "backup", title: "Time Machine", detail: percent.map { $0 > 0 ? "Backing up, \(Int($0 * 100))%" : "Backing up" } ?? "Backing up", progress: percent.flatMap { $0 > 0 ? min($0, 1) : nil }, isQuiet: true))
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.servers = newServers.intersection(Set(rows.map(\.pid)))
                for (name, cpu, pid) in hot {
                    // Rendering keeps an app busy for a long while; opening a project doesn't.
                    self.heat[name] = cpu > 170 ? min((self.heat[name] ?? 0) + 1, 6) : max((self.heat[name] ?? 0) - 1, 0)
                    if (self.heat[name] ?? 0) >= 4 || ((self.heat[name] ?? 0) > 0 && self.jobs.contains { $0.id == "render-" + name && !$0.state.isOver }) {
                        found.append(DeskJob(id: "render-" + name, title: name, detail: "Rendering", pid: pid))
                    }
                }
                for job in found { self.put(job) }
                let live = Set(found.map(\.id))
                for job in self.jobs where !job.state.isOver && ["tty-", "xcode", "render-", "backup"].contains(where: { job.id.hasPrefix($0) }) && !live.contains(job.id) {
                    var over = job
                    over.state = job.id == "backup" ? .done : .finished
                    if job.id == "backup" { over.detail = "Backed up"; over.progress = nil }
                    if job.id.hasPrefix("tty-"), self.servers.contains(job.pid ?? 0) { self.remove(job.id); continue }
                    self.put(over)
                }
            }
        }
    }

    private static func name(_ command: String) -> String {
        let first = command.split(separator: " ").first.map(String.init) ?? ""
        var name = first.split(separator: "/").last.map(String.init) ?? first
        if name.hasPrefix("-") { name.removeFirst() }
        // Scripts run by an interpreter go by the script's name.
        if ["node", "python", "python3", "Python", "ruby", "java"].contains(name), let script = command.split(separator: " ").dropFirst().first(where: { !$0.hasPrefix("-") }) {
            name = (script.split(separator: "/").last.map(String.init) ?? name).replacingOccurrences(of: ".js", with: "").replacingOccurrences(of: "-cli", with: "")
        }
        return name
    }

    private static func row(_ line: Substring) -> Row? {
        let p = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
        guard p.count == 6, let pid = Int32(p[0]), let parent = Int32(p[1]) else { return nil }
        // [[days-]hours:]minutes:seconds
        let halves = p[3].split(separator: "-"), days = halves.count > 1 ? Int(halves[0]) ?? 0 : 0
        let seconds = (halves.last ?? "").split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) } + days * 86400
        return Row(pid: pid, parent: parent, tty: String(p[2]), seconds: seconds, cpu: Double(p[4]) ?? 0, command: String(p[5]))
    }

    /// Brings forward the app a job runs in and, in Terminal, its very tab.
    func open(_ job: DeskJob) {
        if job.id.hasPrefix("agent-") { return agents.openTerminal() }
        if job.id == "xcode" { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").first.map(Front.bring); return }
        if job.id.hasPrefix("down-") { Front.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]); return }
        guard let tty = job.tty, NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first != nil else { return Self.bringHost(of: job) }
        // (Never on the main queue: the first time macOS asks whether NotchIsland may speak to Terminal, and the script waits for your answer.)
        DispatchQueue.global(qos: .userInitiated).async {
            let device = (tty.hasPrefix("/dev/") ? tty : "/dev/" + tty).filter { $0.isLetter || $0.isNumber || $0 == "/" }
            let script = "with timeout of 3 seconds\ntell application \"Terminal\"\nrepeat with w in windows\nrepeat with t in tabs of w\nif tty of t is \"\(device)\" then\nset selected of t to true\nset index of w to 1\nactivate\nreturn true\nend if\nend repeat\nend repeat\nreturn false\nend tell\nend timeout"
            var error: NSDictionary?
            if NSAppleScript(source: script)?.executeAndReturnError(&error).booleanValue == true { return }
            DispatchQueue.main.async { Self.bringHost(of: job) }
        }
    }

    /// The app a job was started from, whatever lies in between.
    private static func bringHost(of job: DeskJob) {
        var pid = job.pid ?? 0, steps = 0
        while pid > 1, steps < 12 {
            if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { Front.bring(app); return }
            var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
            guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { break }
            pid = info.kp_eproc.e_ppid
            steps += 1
        }
    }
}

// MARK: - Agents and the command

/// Coding agents that can tell NotchIsland what they're doing.
enum AgentTool: String, CaseIterable, Identifiable {
    case claude, codex, gemini, cursor, antigravity
    var id: Self { self }
    var title: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .cursor: return "Cursor"
        case .antigravity: return "Antigravity"
        }
    }

    var note: String {
        switch self {
        case .codex: return "In Codex, type /hooks once and trust NotchIsland’s."
        case .gemini, .antigravity: return "Sessions you start from now on show up."
        default: return "Shows working, waiting and done."
        }
    }

    private var home: URL { URL(fileURLWithPath: NSHomeDirectory()) }
    /// The agent's own settings folder; without it, the agent isn't here.
    private var folder: URL {
        switch self {
        case .claude: return home.appendingPathComponent(".claude")
        case .codex: return home.appendingPathComponent(".codex")
        case .gemini: return home.appendingPathComponent(".gemini")
        case .cursor: return home.appendingPathComponent(".cursor")
        case .antigravity: return home.appendingPathComponent(".gemini/config")
        }
    }
    private var file: URL {
        switch self {
        case .claude, .gemini: return folder.appendingPathComponent("settings.json")
        default: return folder.appendingPathComponent("hooks.json")
        }
    }
    private var events: [String] {
        switch self {
        case .claude: return AgentMonitor.hookEvents
        case .codex: return ["UserPromptSubmit", "PermissionRequest", "Stop"]
        case .gemini: return ["BeforeAgent", "AfterAgent", "Notification", "SessionEnd"]
        case .cursor: return ["beforeSubmitPrompt", "stop"]
        case .antigravity: return ["PreInvocation", "Stop"]
        }
    }
    private var command: String {
        if self == .claude { return AgentMonitor.hookCommand }
        let base = AgentMonitor.hookCommand.replacingOccurrences(of: "/agent", with: "/agent?from=\(rawValue)")
        // These two read what a hook prints.
        return self == .cursor || self == .antigravity ? base + "; echo '{}'" : base
    }

    /// Read once in a while: asked for whenever a setting changes.
    private static var known: (value: Bool, at: Date)?
    static var anyAdded: Bool {
        if let known, Date().timeIntervalSince(known.at) < 30 { return known.value }
        let value = allCases.contains(where: \.isAdded)
        known = (value, Date())
        return value
    }
    static func forget() { known = nil }

    var isHere: Bool { FileManager.default.fileExists(atPath: folder.path) }
    var isAdded: Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text.contains(self == .claude ? "/agent" : "from=\(rawValue)")
    }

    private func isOurs(_ value: Any) -> Bool {
        guard let entry = value as? [String: Any] else { return false }
        if let line = entry["command"] as? String { return line.contains("127.0.0.1:\(BrowserBridge.port)/agent") }
        return (entry["hooks"] as? [Any])?.contains(where: isOurs) == true
    }

    /// Adds or takes out NotchIsland's own lines and leaves everything else alone. Returns what went wrong, if anything.
    func set(added: Bool) -> String? {
        defer { Self.forget() }
        var all: [String: Any] = [:]
        if let data = try? Data(contentsOf: file), !data.isEmpty {
            guard let old = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return "\(title)’s settings file couldn’t be read, so it wasn’t changed." }
            all = old
            let copy = file.appendingPathExtension("before-notchisland")
            if !FileManager.default.fileExists(atPath: copy.path) { try? data.write(to: copy) }
        }
        let one: [String: Any] = ["type": "command", "command": command]
        if self == .antigravity {
            all["notchisland"] = added ? Dictionary(uniqueKeysWithValues: events.map { ($0, [one]) }) : nil
        } else {
            var hooks = all["hooks"] as? [String: Any] ?? [:]
            for event in Set(events).union(hooks.keys) {
                var list = (hooks[event] as? [Any] ?? []).filter { !isOurs($0) }
                if added, events.contains(event) { list.append(self == .cursor ? ["command": command] : ["hooks": [one]]) }
                hooks[event] = list.isEmpty ? nil : list
            }
            all["hooks"] = hooks
            if self == .cursor, all["version"] == nil { all["version"] = 1 }
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
            return nil
        } catch { return "\(title)’s settings couldn’t be saved: \(error.localizedDescription)" }
    }
}

/// `notch run -- make` and `notch status "Deploying"`, for a terminal or a script.
enum NotchCommand {
    static let places = ["/opt/homebrew/bin/notch", "/usr/local/bin/notch", NSHomeDirectory() + "/.local/bin/notch"]
    static var installed: String? { places.first { (try? String(contentsOfFile: $0, encoding: .utf8))?.contains("NotchIsland") == true } }

    private static var known: (value: Bool, at: Date)?
    static var isInstalled: Bool {
        if let known, Date().timeIntervalSince(known.at) < 30 { return known.value }
        let value = installed != nil
        known = (value, Date())
        return value
    }
    static func forget() { known = nil }

    static func install() -> String? {
        defer { forget() }
        for path in places {
            let folder = (path as NSString).deletingLastPathComponent
            if path.hasPrefix(NSHomeDirectory()) { try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
            // Never on top of someone else's program of the same name.
            guard FileManager.default.isWritableFile(atPath: folder), !FileManager.default.fileExists(atPath: path) || installed == path else { continue }
            guard (try? script.write(toFile: path, atomically: true, encoding: .utf8)) != nil else { continue }
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
            return path
        }
        return nil
    }

    static func remove() { defer { forget() }; if let path = installed { try? FileManager.default.removeItem(atPath: path) } }

    static let script = #"""
    #!/bin/bash
    # Shows a job on NotchIsland's desk display.
    post() { curl -s -m 2 -X POST http://127.0.0.1:52741/job -H 'X-NotchIsland: 1' -H 'Content-Type: application/json' --data-binary "$1" >/dev/null 2>&1; }
    text() { printf '%s' "$1" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g'; }
    where="$(tty 2>/dev/null)"; case "$where" in /dev/*) ;; *) where="" ;; esac
    case "$1" in
    run)
      shift; [ "$1" = "--" ] && shift
      [ $# -gt 0 ] || { echo "notch run -- command"; exit 64; }
      id="run-$$"; name="$(text "$*")"
      post "{\"id\":\"$id\",\"title\":\"$name\",\"detail\":\"$(text "${PWD##*/}")\",\"state\":\"running\",\"pid\":$$,\"tty\":\"$where\"}"
      "$@"; code=$?
      [ $code -eq 0 ] && state=done || state=failed
      post "{\"id\":\"$id\",\"title\":\"$name\",\"detail\":\"$(text "${PWD##*/}")\",\"state\":\"$state\",\"pid\":$PPID,\"tty\":\"$where\"}"
      exit $code ;;
    status)
      shift; id="row-$PPID"; state=running; detail=""; progress=null; gone=false; title=""
      while [ $# -gt 0 ]; do case "$1" in
        --id) id="$(text "$2")"; shift 2 ;;
        --state) state="$(text "$2")"; shift 2 ;;
        --detail) detail="$(text "$2")"; shift 2 ;;
        --progress) case "$2" in *[!0-9.]*|"") ;; *) progress="$2" ;; esac; shift 2 ;;
        --remove) gone=true; shift ;;
        *) title="$(text "$1")"; shift ;;
      esac; done
      post "{\"id\":\"$id\",\"title\":\"$title\",\"detail\":\"$detail\",\"state\":\"$state\",\"progress\":$progress,\"remove\":$gone,\"pid\":$PPID,\"tty\":\"$where\"}" ;;
    *)
      cat <<'HELP'
    notch run -- make test            show a command until it's done or has failed
    notch status "Deploying"          show a line of your own
          --state running|needs-you|done|failed|finished
          --progress 0.4   --detail "Uploading"   --id name   --remove
    HELP
    esac
    """#
}
