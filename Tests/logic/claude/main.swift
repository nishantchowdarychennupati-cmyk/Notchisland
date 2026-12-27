import Foundation
var ran = 0, bad = 0
func check(_ ok: Bool, _ what: String) { ran += 1; if !ok { bad += 1; print("✗ \(what)") } }
func spin(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
let file = AgentMonitor.settingsURL, backup = file.appendingPathExtension("notchisland-backup"), fm = FileManager.default
check(file.path.hasPrefix(CommandLine.arguments[1]), "works in the scratch folder: \(file.path)"); if bad > 0 { exit(1) }
func read() -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(contentsOf: file))) as? [String: Any] ?? [:] }
func same(_ a: Any, _ b: Any) -> Bool { NSDictionary(dictionary: ["x": a]).isEqual(to: ["x": b]) }
func hooks(_ event: String) -> [[String: Any]] { (read()["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? [] }
func commands(_ event: String) -> [String] { hooks(event).flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } } }
try? fm.removeItem(at: file.deletingLastPathComponent())
// No settings yet
check(AgentMonitor.setAnswers(true) == nil && commands("PermissionRequest").count == 1, "made from nothing")
check(AgentMonitor.setAnswers(true) == nil && commands("PermissionRequest").count == 1, "twice is still once")
check(AgentMonitor.setAnswers(false) == nil && read().isEmpty, "off again leaves nothing behind: \(read())")
// Someone's own settings, with their own hooks on the same events
let own = #"{"model":"opus","permissions":{"allow":["Bash(npm test)"],"deny":["Read(./.env)"]},"env":{"A":"1/2"},"n":3,"yes":true,"hooks":{"PermissionRequest":[{"matcher":"Bash","hooks":[{"type":"command","command":"~/mine.sh","timeout":5}]}],"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Edit|Write","hooks":[{"type":"command","command":"lint"}]}]}}"#
try! Data(own.utf8).write(to: file); let before = read()
check(AgentMonitor.installHooks() == nil && AgentMonitor.setAnswers(true) == nil, "added")
check(commands("PermissionRequest").first == "~/mine.sh" && commands("PermissionRequest").count == 2, "beside their own"); check(commands("Stop") == ["say done", AgentMonitor.hookCommand], "stop"); check(commands("PreToolUse") == ["lint"], "others untouched")
for key in ["model", "permissions", "env", "n", "yes"] { check(key == "yes" ? read()[key] as? Bool == true && (try! String(contentsOf: file, encoding: .utf8)).contains("\"yes\" : true") : same(read()[key]!, before[key]!), "\(key) kept") }
check(hooks("PermissionRequest").last?["matcher"] == nil && ((hooks("PermissionRequest").last?["hooks"] as? [[String: Any]])?.first?["timeout"] as? Int) == 120, "for every tool, with a limit")
check(commands("PermissionRequest").last!.contains("127.0.0.1:52741/agent/ask") && commands("PermissionRequest").last!.hasSuffix("|| true"), "asks this Mac only, and never fails")
check(AgentMonitor.installHooks() == nil && commands("Stop").count == 2 && commands("UserPromptSubmit").count == 1, "connecting again adds nothing")
check(fm.fileExists(atPath: backup.path), "backup kept")
check(AgentMonitor.setAnswers(false) == nil && commands("PermissionRequest") == ["~/mine.sh"] && commands("Stop").count == 2, "off removes only its own")
check(!(try! String(contentsOf: file, encoding: .utf8)).contains("\\/"), "readable paths")
// A file that isn't valid is left alone
try! Data("{ // comment\n".utf8).write(to: file); check(AgentMonitor.setAnswers(true) != nil && (try! String(contentsOf: file, encoding: .utf8)) == "{ // comment\n", "broken file not touched, and said so")

// Questions
let q = AgentQuestions(); var shown = 0, gone = 0; q.onQuestion = { _ in shown += 1 }; q.onGone = { _ in gone += 1 }
var answers: [String: String] = [:]
func ask(_ id: String, _ tool: String = "Bash", session: String = "s", _ input: [String: Any] = ["command": "npm test"]) { q.ask(id, ["session_id": session, "cwd": "/Users/me/shop", "tool_name": tool, "tool_input": input]) { answers[id] = $0.map { String(decoding: $0, as: UTF8.self) } ?? "nothing" } }
ask("1"); check(shown == 1 && q.open.first?.project == "shop" && q.open.first?.isShownInFull == true && answers["1"] == nil, "waits for you")
q.answer("1", .allow); check(answers["1"]?.contains(#""behavior":"allow""#) == true && q.open.isEmpty && gone == 1, "allowed"); q.answer("1", .deny); check(gone == 1, "only answered once")
ask("2"); q.answer("2", .deny); check(answers["2"]?.contains(#""behavior":"deny""#) == true && answers["2"]?.contains("message") == true, "denied")
ask("3"); ask("4", session: "other"); q.leave(session: "s"); check(answers["3"] == "nothing" && answers["4"] == nil && q.open.count == 1, "the session moved on, another waits")
NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: ["app": NSRunningApplication("com.apple.Terminal")]); spin(0.05)
check(answers["4"] == "nothing" && q.open.isEmpty, "you went to the terminal, so it's asked there")
NSWorkspace.shared.frontmostApplication = .init("com.googlecode.iterm2"); let n = shown; ask("5"); check(answers["5"] == "nothing" && shown == n, "in the terminal nothing changes")
NSWorkspace.shared.frontmostApplication = .init("com.apple.Safari"); ask("6", "ExitPlanMode"); check(answers["6"] == "nothing", "plans are approved in the terminal")
ask("7", "Bash", ["command": String(repeating: "x ", count: 200)]); check(q.open.last?.isShownInFull == false, "too long to allow here"); q.forget("7"); check(answers["7"] == nil && q.open.isEmpty, "hung up")
Preferences.shared.agentAnswers = false; ask("8"); check(answers["8"] == "nothing", "switched off")
// Sessions
let a = AgentMonitor(); a.handle(["hook_event_name": "Notification", "session_id": "s", "cwd": "/x/shop"]); check(a.sessions.first?.state == .needsInput, "needs you"); a.carryOn("s"); check(a.sessions.first?.state == .working, "working again after your answer")
print("\(ran - bad)/\(ran) passed"); exit(bad == 0 ? 0 : 1)
