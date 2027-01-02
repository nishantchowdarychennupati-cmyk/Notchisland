import AppKit
import SwiftUI

// MARK: - News and prices

final class NewsDesk: ObservableObject {
    static let shared = NewsDesk()
    @Published private(set) var items: [FeedItem] = []
    @Published private(set) var quotes: [Quote] = []
    @Published private(set) var isLoading = false
    @Published private(set) var problem: String?
    private var timer: Timer?
    private var newsAt = Date.distantPast, quotesAt = Date.distantPast
    private var asked: [String] = []
    private static let session: URLSession = {
        let setup = URLSessionConfiguration.ephemeral
        (setup.timeoutIntervalForRequest, setup.httpCookieStorage, setup.httpShouldSetCookies) = (15, nil, false)
        // (Some servers turn away whoever doesn't say what they are.)
        setup.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) NotchIsland"]
        return URLSession(configuration: setup)
    }()

    /// Only looks things up while you look at them.
    func setVisible(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 10
    }

    func refresh(now: Bool = false) {
        let s = Toolbox.shared.s, isNew = asked != s.feeds + s.quotes
        if now || isNew || newsAt.timeIntervalSinceNow < -600 { newsAt = Date(); loadNews(s.feeds) }
        if now || isNew || quotesAt.timeIntervalSinceNow < -55 { quotesAt = Date(); loadQuotes(s.quotes) }
        asked = s.feeds + s.quotes
    }

    private func loadNews(_ feeds: [String]) {
        guard !feeds.isEmpty else { items = []; return }
        isLoading = items.isEmpty
        Task { @MainActor in
            let found = await withTaskGroup(of: [FeedItem]?.self) { group in
                for feed in feeds { group.addTask {
                    guard let url = URL(string: feed.contains("://") ? feed : "https://" + feed), let (data, _) = try? await Self.session.data(from: url) else { return nil }
                    let (name, list) = FeedParser.read(data)
                    return list.map { FeedItem(title: $0.title, link: $0.link, source: name.isEmpty ? url.host ?? "" : name, date: $0.date) }
                } }
                return await group.reduce(into: [[FeedItem]?]()) { $0.append($1) }
            }
            isLoading = false
            let lists = found.compactMap { $0 }
            problem = lists.isEmpty ? "No connection to your feeds" : nil
            guard !lists.isEmpty else { return }
            let new = FeedParser.merge(lists)
            if new != items { items = new }
        }
    }

    private func loadQuotes(_ symbols: [String]) {
        guard !symbols.isEmpty else { quotes = []; return }
        Task { @MainActor in
            let found = await withTaskGroup(of: Quote?.self) { group in
                for symbol in symbols.prefix(24) { group.addTask {
                    guard let url = URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(CloudPlace.escape(symbol))?range=1d&interval=5m"), let (data, _) = try? await Self.session.data(from: url) else { return nil }
                    return Quote.read(data)
                } }
                return await group.reduce(into: [Quote]()) { if let quote = $1 { $0.append(quote) } }
            }
            guard !found.isEmpty else { return }
            let order = Dictionary(symbols.enumerated().map { ($1.uppercased(), $0) }) { a, _ in a }, new = found.sorted { order[$0.symbol.uppercased()] ?? 99 < order[$1.symbol.uppercased()] ?? 99 }
            if new != quotes { quotes = new }
        }
    }

    func addQuote() {
        guard let typed = Ask.words("Add a price", "A share (AAPL, SAP.DE), a currency (EUR/USD) or a coin (BTC), as Yahoo Finance writes it.", start: "") else { return }
        let symbol = Quote.symbol(typed)
        if !symbol.isEmpty, !Toolbox.shared.s.quotes.contains(symbol) { Toolbox.shared.s.quotes.append(symbol); refresh() }
    }
    func addFeed() {
        guard let typed = Ask.words("Add news", "The address of an RSS or Atom feed.", start: (NSPasteboard.general.string(forType: .string) ?? "").hasPrefix("http") ? NSPasteboard.general.string(forType: .string)! : "") else { return }
        if !Toolbox.shared.s.feeds.contains(typed) { Toolbox.shared.s.feeds.append(typed); refresh() }
    }
}

// MARK: - Lights and plugs

/// Home Assistant and Philips Hue, straight over your own network.
final class HomeDesk: ObservableObject {
    struct Device: Identifiable, Equatable { let id: String; let name: String; let kind: String; var isOn: Bool; var level: Double?; let note: String
        var symbol: String { ["light": "lightbulb.fill", "switch": "poweroutlet.type.b.fill", "climate": "thermometer.medium", "cover": "blinds.vertical.open", "fan": "fan.fill", "media_player": "hifispeaker.fill", "scene": "sparkles", "script": "play.fill", "lock": "lock.fill", "input_boolean": "switch.2", "vacuum": "circle.dotted", "sensor": "sensor.fill"][kind] ?? "powerplug.fill" }
    }
    static let shared = HomeDesk()
    @Published private(set) var devices: [Device] = []
    @Published private(set) var problem: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isPairing = false
    private var timer: Timer?
    private var touched: [String: Date] = [:]
    static var token: String { get { Secrets.read("home-assistant").flatMap { String(data: $0, encoding: .utf8) } ?? "" } set { known = nil; Secrets.write("home-assistant", newValue.isEmpty ? nil : Data(newValue.utf8)) } }
    private static var hueKey: String { get { Secrets.read("hue").flatMap { String(data: $0, encoding: .utf8) } ?? "" } set { known = nil; Secrets.write("hue", newValue.isEmpty ? nil : Data(newValue.utf8)) } }
    /// (The Keychain isn't asked again for every refresh.)
    private static var known: (home: String, hue: String)?
    private static func keys() -> (home: String, hue: String) { if let known { return known }; let new = (token, hueKey); known = new; return new }

    var isSetUp: Bool { !Toolbox.shared.s.homeAddress.isEmpty || !Toolbox.shared.s.hueAddress.isEmpty }
    var shown: [Device] {
        let stars = Toolbox.shared.s.homeFavourites
        return devices.sorted { (stars.contains($0.id) ? 0 : 1, $0.name.lowercased()) < (stars.contains($1.id) ? 0 : 1, $1.name.lowercased()) }
    }

    func setVisible(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on, isSetUp else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 2
    }

    private static func base(_ text: String) -> String { let full = text.contains("://") ? text : "http://" + text; return full.hasSuffix("/") ? String(full.dropLast()) : full }
    private static func ask(_ link: String, _ method: String = "GET", token: String? = nil, body: [String: Any]? = nil) async throws -> Any {
        guard let url = URL(string: link) else { throw ConvertTrouble("The address isn’t right") }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body); request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, answer) = try await URLSession.shared.data(for: request), code = (answer as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ConvertTrouble(code == 401 ? "The token isn’t right" : "Your home answered with \(code)") }
        return try JSONSerialization.jsonObject(with: data)
    }

    func refresh() {
        let s = Toolbox.shared.s
        isLoading = devices.isEmpty
        Task { @MainActor in
            let keys = Self.keys()
            var all: [Device] = [], why: String?
            if !s.homeAddress.isEmpty {
                do { all += Self.assistant(try await Self.ask(Self.base(s.homeAddress) + "/api/states", token: keys.home)) } catch { why = (error as? LocalizedError)?.errorDescription ?? "Home Assistant doesn’t answer" }
            }
            if !s.hueAddress.isEmpty, !keys.hue.isEmpty {
                do { all += Self.hue(try await Self.ask("http://\(s.hueAddress)/api/\(keys.hue)/lights")) } catch { why = why ?? "The Hue Bridge doesn’t answer" }
            }
            isLoading = false
            if problem != why { problem = why }
            guard !all.isEmpty || why == nil else { return }
            // What you've just switched takes a moment to say so.
            let new = all.map { device in touched[device.id].map { $0.timeIntervalSinceNow > -3 } == true ? devices.first { $0.id == device.id } ?? device : device }
            if new != devices { devices = new }
        }
    }

    private static func assistant(_ answer: Any) -> [Device] {
        let kinds: Set<String> = ["light", "switch", "climate", "cover", "fan", "media_player", "scene", "script", "lock", "input_boolean", "vacuum"]
        return (answer as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["entity_id"] as? String, let kind = id.split(separator: ".").first.map(String.init), kinds.contains(kind), let state = item["state"] as? String, state != "unavailable" else { return nil }
            let about = item["attributes"] as? [String: Any] ?? [:], level = (about["brightness"] as? NSNumber)?.doubleValue
            let isOn = ["on", "open", "unlocked", "playing", "heat", "cool", "heat_cool", "auto", "cleaning"].contains(state), warm = (about["current_temperature"] as? NSNumber).map { "\($0.doubleValue.formatted(.number.precision(.fractionLength(0...1))))°" }
            return Device(id: id, name: about["friendly_name"] as? String ?? id, kind: kind, isOn: isOn, level: kind == "light" ? (isOn ? (level ?? 255) / 255 : 0) : nil, note: warm ?? (kind == "scene" || kind == "script" ? "Run" : state.replacingOccurrences(of: "_", with: " ").capitalized))
        }
    }
    private static func hue(_ answer: Any) -> [Device] {
        (answer as? [String: [String: Any]] ?? [:]).compactMap { id, item in
            guard let state = item["state"] as? [String: Any], let isOn = state["on"] as? Bool, state["reachable"] as? Bool != false else { return nil }
            return Device(id: "hue." + id, name: item["name"] as? String ?? "Light", kind: "light", isOn: isOn, level: isOn ? ((state["bri"] as? NSNumber)?.doubleValue ?? 254) / 254 : 0, note: isOn ? "On" : "Off")
        }
    }

    func toggle(_ device: Device) { send(device, on: !device.isOn, level: nil) }
    func set(_ device: Device, _ level: Double) { send(device, on: level > 0.01, level: level) }

    private var waiting: [String: DispatchWorkItem] = [:]
    private func send(_ device: Device, on: Bool, level: Double?) {
        touched[device.id] = Date()
        if let i = devices.firstIndex(where: { $0.id == device.id }), device.kind != "scene", device.kind != "script" { devices[i].isOn = on; if devices[i].level != nil { devices[i].level = level ?? (on ? max(devices[i].level ?? 1, 0.5) : 0) } }
        waiting[device.id]?.cancel()
        // (A slider says a hundred things; the lamp hears the last one.)
        let work = DispatchWorkItem { Task { @MainActor in
            do { try await Self.tell(device, on, level) } catch { self.touched[device.id] = nil; self.problem = (error as? LocalizedError)?.errorDescription ?? "That didn’t work"; self.refresh() }
        } }
        waiting[device.id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (level == nil ? 0 : 0.12), execute: work)
    }
    private static func tell(_ device: Device, _ on: Bool, _ level: Double?) async throws {
        let s = await MainActor.run { Toolbox.shared.s }, keys = keys()
        if device.id.hasPrefix("hue.") {
            var body: [String: Any] = ["on": on]
            if let level, on { body["bri"] = max(Int(level * 254), 1) }
            _ = try await ask("http://\(s.hueAddress)/api/\(keys.hue)/lights/\(device.id.dropFirst(4))/state", "PUT", body: body)
            return
        }
        var service = device.kind + "/" + (on ? "turn_on" : "turn_off"), body: [String: Any] = ["entity_id": device.id]
        switch device.kind {
        case "scene", "script": service = device.kind + "/turn_on"
        case "cover": service = on ? "cover/open_cover" : "cover/close_cover"
        case "lock": service = on ? "lock/unlock" : "lock/lock"
        case "vacuum": service = on ? "vacuum/start" : "vacuum/return_to_base"
        case "media_player": service = "media_player/media_play_pause"
        case "light": if let level, on { body["brightness_pct"] = Int(level * 100) }
        default: break
        }
        _ = try await ask(base(s.homeAddress) + "/api/services/" + service, "POST", token: keys.home, body: body)
    }

    /// Finds the bridge, then waits for you to press the round button on it.
    func pairHue() {
        isPairing = true
        Task { @MainActor in
            defer { isPairing = false }
            var address = Toolbox.shared.s.hueAddress
            if address.isEmpty, let list = try? await Self.ask("https://discovery.meethue.com") as? [[String: Any]] { address = list.first?["internalipaddress"] as? String ?? "" }
            if address.isEmpty { address = Ask.words("Where’s your Hue Bridge?", "Its address is in the Hue app: Settings → Bridges.", start: "") ?? "" }
            guard !address.isEmpty else { return }
            Toolbox.shared.say("button.programmable", "Press the round button on your Hue Bridge", for: 30)
            for _ in 0..<30 {
                if let answer = try? await Self.ask("http://\(address)/api", "POST", body: ["devicetype": "notchisland#mac"]) as? [[String: Any]], let key = (answer.first?["success"] as? [String: Any])?["username"] as? String {
                    Self.hueKey = key
                    Toolbox.shared.s.hueAddress = address
                    Toolbox.shared.say("checkmark.circle.fill", "Your lights are here")
                    return setVisible(true)
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            Toolbox.shared.say("xmark.circle", "The bridge didn’t answer")
        }
    }
}

// MARK: - Habits and hours

final class DayDesk: ObservableObject {
    struct Log: Codable, Equatable { var spans: [WorkSpan] = []; var expenses: [Expense] = []; var running: WorkSpan? }
    static let shared = DayDesk()
    let log = Saved("hours", Log(), inFile: true)

    func toggle(_ project: String) {
        let was = log.v.running
        stop()
        if was?.project != project { log.v.running = WorkSpan(project: project, start: Date(), end: Date()) }
    }
    func stop() {
        guard var span = log.v.running else { return }
        span.end = Date()
        // (A slip of the finger isn't work.)
        if span.seconds >= 20 { log.v.spans.append(span) }
        log.v.running = nil
    }
    func total(_ project: String, since: Date) -> TimeInterval { HoursLog.total(log.v.spans + (log.v.running.map { var s = $0; s.end = Date(); return [s] } ?? []), project, since: since) }

    func addProject() { if let name = Ask.words("New project", "Who or what you’re working for.", start: ""), !Toolbox.shared.s.projects.contains(name) { Toolbox.shared.s.projects.append(name) } }
    func setRate(_ project: String) {
        let now = Toolbox.shared.s.rates[project].map { String(format: "%g", $0) } ?? ""
        guard let typed = Ask.words("An hour of \(project) costs", "Only for the list you save. Leave it at 0 for none.", start: now), let value = Double(typed.replacingOccurrences(of: ",", with: ".")) else { return }
        Toolbox.shared.s.rates[project] = value > 0 ? value : nil
    }
    func addExpense(_ project: String) {
        guard let typed = Ask.words("An expense for \(project)", "The amount and what it was: “12.50 train”.", start: "") else { return }
        guard let (amount, what) = HoursLog.expense(typed) else { return Toolbox.shared.say("exclamationmark.triangle.fill", "Start with the amount: 12.50 train") }
        log.v.expenses.append(Expense(project: project, what: what, amount: amount, date: Date()))
        Toolbox.shared.say("creditcard.fill", "\(what.isEmpty ? "Expense" : what) noted")
    }

    /// This month, or the one before, as a list for Numbers or Excel.
    func export(lastMonth: Bool) {
        let calendar = Calendar.current, now = Date(), start = calendar.dateInterval(of: .month, for: lastMonth ? calendar.date(byAdding: .month, value: -1, to: now)! : now)!
        let spans = log.v.spans.filter { start.contains($0.start) }, expenses = log.v.expenses.filter { start.contains($0.date) }
        guard !spans.isEmpty || !expenses.isEmpty else { return Toolbox.shared.say("tablecells", "Nothing was noted that month") }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Hours \(start.start.formatted(.dateTime.year().month(.twoDigits))).csv".replacingOccurrences(of: "/", with: "-")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try HoursLog.csv(spans, expenses, rate: Toolbox.shared.s.rates).write(to: url, atomically: true, encoding: .utf8); NSWorkspace.shared.activateFileViewerSelecting([url]) } catch { Ask.sorry("It couldn’t be saved", error) }
    }

    func count(_ habit: Habit, _ by: Int) {
        guard let i = Toolbox.shared.s.habits.firstIndex(where: { $0.id == habit.id }) else { return }
        let was = habit.isDone(Date())
        Toolbox.shared.s.habits[i].add(by, Date())
        if !was, Toolbox.shared.s.habits[i].isDone(Date()) {
            let days = Toolbox.shared.s.habits[i].streak(Date())
            Toolbox.shared.say(habit.symbol, days > 1 ? "\(habit.name): \(days) days in a row" : "\(habit.name): done for today")
        }
    }
    func addHabit() {
        guard let typed = Ask.words("New habit", "What, and how often a day: “Water 8”, “Read 1”.", start: "") else { return }
        var parts = typed.split(separator: " ").map(String.init), goal = 1
        if parts.count > 1, let n = parts.last.flatMap(Int.init), (1...100).contains(n) { goal = n; parts.removeLast() }
        let name = parts.joined(separator: " "), low = name.lowercased()
        let symbols = [("water", "drop.fill"), ("drink", "drop.fill"), ("read", "book.fill"), ("walk", "figure.walk"), ("run", "figure.run"), ("stretch", "figure.flexibility"), ("medit", "brain.head.profile"), ("pill", "pills.fill"), ("vitamin", "pills.fill"), ("sleep", "bed.double.fill"), ("fruit", "carrot.fill"), ("write", "pencil"), ("gym", "dumbbell.fill"), ("train", "dumbbell.fill")]
        Toolbox.shared.s.habits.append(Habit(name: name, symbol: symbols.first { low.contains($0.0) }?.1 ?? "checkmark.seal.fill", goal: goal))
    }
}

// MARK: - New mail

/// What's unread in Apple Mail, with the few things you do most. By way of Mail's own commands; NotchIsland never sees a
/// password and keeps nothing.
final class MailDesk: ObservableObject {
    struct Letter: Identifiable, Equatable { let id: String; let sender: String; let subject: String; let account: String; let date: Date
        var name: String { let plain = sender.components(separatedBy: " <").first ?? sender; return plain.trimmingCharacters(in: CharacterSet(charactersIn: "\" <>")) }
    }
    static let shared = MailDesk()
    @Published private(set) var letters: [Letter] = []
    @Published private(set) var problem: String?
    @Published private(set) var isLoading = false
    @Published private(set) var isRunning = false
    private var timer: Timer?
    private var gone = Set<String>()
    private let queue = DispatchQueue(label: "notchisland.mail", qos: .userInitiated)
    private static let id = "com.apple.mail"

    func setVisible(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 5
    }

    func openMail() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.refresh() } }
    }

    func refresh() {
        // (Asking would start it.)
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.id).isEmpty
        guard isRunning, !isLoading else { if !isRunning { letters = [] }; return }
        isLoading = true
        queue.async {
            let script = """
            set r to character id 30
            set u to character id 31
            set out to ""
            tell application "Mail"
                set found to (messages of inbox whose read status is false)
                set n to count of found
                if n > 30 then set n to 30
                repeat with i from 1 to n
                    try
                        set m to item i of found
                        set out to out & (id of m) & u & (sender of m) & u & (subject of m) & u & (name of account of mailbox of m) & u & (((current date) - (date received of m)) as integer) & r
                    end try
                end repeat
            end tell
            return out
            """
            let said = Toolbox.run("/usr/bin/osascript", ["-e", script])
            let list = !said.ok ? [] : said.text.split(separator: "\u{1E}").compactMap { line -> Letter? in
                let parts = line.components(separatedBy: "\u{1F}")
                guard parts.count == 5 else { return nil }
                return Letter(id: parts[0].trimmingCharacters(in: .whitespacesAndNewlines), sender: parts[1], subject: parts[2].isEmpty ? "No subject" : parts[2], account: parts[3], date: Date(timeIntervalSinceNow: -(Double(parts[4].trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0)))
            }.sorted { $0.date > $1.date }
            DispatchQueue.main.async {
                self.isLoading = false
                let why = said.ok ? nil : said.text.contains("-1743") ? "Allow NotchIsland to use Mail: System Settings → Privacy & Security → Automation" : "Mail didn’t answer"
                if self.problem != why { self.problem = why }
                guard said.ok else { return }
                self.gone.formIntersection(list.map(\.id))
                let new = list.filter { !self.gone.contains($0.id) }
                if self.letters.map(\.id) != new.map(\.id) { self.letters = new }
            }
        }
    }

    enum Act { case read, archive, trash, open, flag }
    func act(_ act: Act, _ letter: Letter) {
        guard letter.id.allSatisfy(\.isNumber) else { return }
        if act != .open && act != .flag { gone.insert(letter.id); letters.removeAll { $0.id == letter.id } }
        queue.async {
            let work: String
            switch act {
            case .read: work = "set read status of m to true"
            case .flag: work = "set flag index of m to 0"
            case .trash: work = "delete m"
            case .open: work = "open m\nactivate"
            // Every provider calls it something else.
            case .archive: work = """
                set a to account of mailbox of m
                set done to false
                repeat with w in {"Archive", "[Gmail]/All Mail", "All Mail", "Archives", "Archiv", "Archivo"}
                    if not done then
                        try
                            set read status of m to true
                            set mailbox of m to mailbox (w as text) of a
                            set done to true
                        end try
                    end if
                end repeat
                if not done then error "No archive"
                """
            }
            let said = Toolbox.run("/usr/bin/osascript", ["-e", "tell application \"Mail\"\nset m to first message of inbox whose id is \(letter.id)\n\(work)\nend tell"])
            guard !said.ok else { if act == .flag { Toolbox.shared.say("flag.fill", "Flagged") }; return }
            DispatchQueue.main.async {
                self.gone.remove(letter.id)
                Toolbox.shared.say("exclamationmark.triangle.fill", said.text.contains("No archive") ? "This account has no archive" : "Mail didn’t do it", for: 3)
                self.refresh()
            }
        }
    }

    /// Mail's own "Remind Me" can't be reached from outside, so it becomes a reminder.
    func remind(_ letter: Letter, _ date: Date) {
        Toolbox.shared.model?.calendar.addReminder(title: "Answer \(letter.name): \(letter.subject)", due: date) { why in Toolbox.shared.say(why == nil ? "bell.fill" : "exclamationmark.triangle.fill", why ?? "You’ll be reminded") }
    }
}
