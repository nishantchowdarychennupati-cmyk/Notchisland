import AppKit
import CoreServices
import SwiftUI
import UniformTypeIdentifiers

/// One line in Search.
struct Find: Identifiable {
    enum Kind: String {
        case answer = "", action = "Action", app = "App", module = "Module", setting = "Settings", command = "Command", file = "File", clip = "Clipboard", emoji = "Emoji",
             shortcut = "Shortcut", event = "Calendar", ask = "Ask", web = "Web", window = "Window", tab = "Tab", menu = "Menu"

        /// How much a good name counts, so that "notes" is the app before it's a file called Notes.
        var weight: Double {
            switch self {
            case .answer, .action, .app: return 1
            case .module: return 0.92
            case .command: return 0.9
            case .setting: return 0.84
            case .event, .window: return 0.82
            case .shortcut, .tab: return 0.8
            // (A menu has a word for nearly everything.)
            case .menu: return 0.74
            case .file: return 0.72
            case .clip: return 0.58
            case .emoji: return 0.52
            case .ask, .web: return 0.3
            }
        }

        /// How many of each there's room for when everything is searched.
        var limit: Int {
            switch self {
            case .app, .file: return 6
            case .command, .setting: return 4
            default: return 3
            }
        }
    }

    enum Picture {
        case symbol(String, Color)
        case app(String)
        /// By its type, not by the file itself: looking inside would make macOS ask whether it may.
        case file(UTType)
        case text(String)
        case swatch(String)
        case image(String)
    }

    struct Step {
        let verb: String
        let go: () -> Void
    }

    let id: String
    let kind: Kind
    let picture: Picture
    let title: String
    var detail = ""
    /// What Return does.
    var verb = "Open"
    /// The shortcut it has in its own app.
    var keys = ""
    var score = 0.0
    /// Can be dragged out of the list.
    var file: URL?
    /// What ⌘Return does.
    var other: Step?
    let go: () -> Void
}

/// Everything Search can find, and the order it comes in.
final class SearchIndex {
    enum Scope: Int, CaseIterable, Identifiable {
        case all, apps, files, clipboard, emoji, commands
        var id: Self { self }
        var title: String { ["All", "Apps", "Files", "Clipboard", "Emoji", "Commands"][rawValue] }
        var symbol: String { ["magnifyingglass", "square.grid.3x3.fill", "folder.fill", "doc.on.clipboard.fill", "face.smiling.inverse", "command"][rawValue] }
    }

    private unowned let model: IslandModel
    private let queue = DispatchQueue(label: "notchisland.search", qos: .userInteractive)
    /// Spotlight can take its time, and mustn't keep the rest waiting.
    private let fileQueue = DispatchQueue(label: "notchisland.search.files", qos: .userInitiated)
    private var run = 0
    private var lastFiles: [Find] = []
    /// What the other apps can do and have open.
    let reach = AppReach()
    private(set) var memory: SearchMemory

    init(model: IslandModel) {
        self.model = model
        memory = UserDefaults.standard.data(forKey: "searchMemory").flatMap { try? JSONDecoder().decode(SearchMemory.self, from: $0) } ?? SearchMemory()
    }

    func chose(_ find: Find, for typed: String) {
        // (Answers and questions are different every time.)
        guard !model.prefs.incognito, ![.answer, .action, .ask, .web, .clip, .event, .window, .tab].contains(find.kind) else { return }
        memory.chose(find.id, for: typed)
        if let data = try? JSONEncoder().encode(memory) { UserDefaults.standard.set(data, forKey: "searchMemory") }
    }

    func remembers(_ id: String) -> Bool { memory.used[id] != nil }

    func forget(_ id: String) {
        memory.forget(id)
        if let data = try? JSONEncoder().encode(memory) { UserDefaults.standard.set(data, forKey: "searchMemory") }
    }

    func forgetAll() {
        memory = SearchMemory()
        UserDefaults.standard.removeObject(forKey: "searchMemory")
    }

    /// Reads the list of apps while there's nothing else to do, so the first search is as quick as the rest.
    func warmUp() {
        AppCatalogue.shared.all { [model] apps in
            // Those you'll see first go first.
            AppIcon.warm(["/System/Library/CoreServices/Finder.app"] + model.prefs.ownApps + Self.dock() + apps.map(\.url.path))
        }
        queue.async {
            _ = Emoji.all.count
            FindPicture.warm()
        }
    }

    // MARK: Searching

    /// Hands over what's known at once, and again when Spotlight has found files. (The second value: that's all there is.)
    func find(_ text: String, in scope: Scope, deliver: @escaping ([Find], Bool) -> Void) {
        run += 1
        let mine = run, typed = text.trimmingCharacters(in: .whitespacesAndNewlines), memory = self.memory
        // A whole paragraph isn't the name of anything, but it can be asked about.
        let isName = typed.count < 120, pastes = model.prefs.clipboardPasteDirectly
        let clips = scope == .all || scope == .clipboard ? model.clipboard.items : []
        let snippets = scope == .all || scope == .clipboard ? model.prefs.snippets : []
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.activationPolicy == .regular ? $0.bundleURL?.path : nil })
        var fixed: [Find] = []
        if scope == .all, !typed.isEmpty, isName { fixed = commands + modules + settings + shortcuts + events }
        let reached = scope == .commands ? reach.commands : scope == .all && !typed.isEmpty && isName ? reach.places + reach.commands : []
        // (What the other apps can do is being read: that may still be to come.)
        let isReady = scope != .commands || reach.isRead
        let home = Locale.current.currency?.identifier ?? "USD", tongue = model.prefs.translateTarget
        AppCatalogue.shared.all { [weak self] apps in
            guard let self, mine == self.run else { return }
            self.queue.async {
                let q = QuickMatch.fold(typed.lowercased().hasPrefix("open ") ? String(typed.dropFirst(5)) : typed)
                var found: [Find] = []
                if scope == .all || scope == .apps, isName {
                    for app in apps {
                        let match = q.isEmpty ? (scope == .apps ? 0.5 : 0) : max(QuickMatch.score(folded: q, in: app.folded), app.fileName.map { QuickMatch.score(folded: q, in: $0) } ?? 0)
                        if match > 0 { found.append(Self.app(app, runs: running.contains(app.url.path), match: match)) }
                    }
                }
                if scope == .all, !typed.isEmpty {
                    for var item in fixed {
                        // (What it's called counts most.)
                        let scores = Self.names(of: item).map { QuickMatch.score(folded: q, in: $0) }
                        let match = max(scores.first ?? 0, (scores.dropFirst().max() ?? 0) * 0.86)
                        guard match > 0.45 else { continue }
                        item.score = match * item.kind.weight
                        found.append(item)
                    }
                }
                for item in reached {
                    let match = q.isEmpty ? 0.5 : max(QuickMatch.score(folded: q, in: item.names[0]), QuickMatch.score(folded: q, in: item.names[1]) * 0.86)
                    guard match > 0.45 else { continue }
                    var find = item.find
                    find.score = match * find.kind.weight
                    found.append(find)
                }
                if scope == .clipboard || scope == .all && isName { found += self.clips(clips, snippets, q, all: scope == .clipboard, pastes: pastes) }
                if scope == .emoji || scope == .all && q.count > 2 && isName { found += self.emoji(q, all: scope == .emoji, memory) }
                // What you usually mean goes first.
                // (With nothing typed, commands stay in the order of the menus.)
                if scope != .commands || !q.isEmpty { for i in found.indices { found[i].score += memory.boost(found[i].id, typed: typed) } }
                if scope == .all, !typed.isEmpty { found += self.answers(typed, home: home, tongue: tongue, beside: found) + self.deeds(typed, apps, running) }
                let ready = found
                DispatchQueue.main.async {
                    guard mine == self.run else { return }
                    // Files found a moment ago stay while the new ones are looked up, as long as they still fit.
                    let kept = scope == .all || scope == .files ? self.lastFiles.filter { !q.isEmpty && QuickMatch.fold($0.title).contains(q) } : []
                    // (Whoever goes to Files wants files, whatever the setting for everything else says.)
                    let looksOn = isName && (scope == .files || scope == .all && q.count > 1 && self.model.prefs.searchFiles)
                    deliver(scope == .commands && !(OtherApps.areAllowed && self.model.prefs.searchApps) ? [self.permission] : Self.ordered(ready + kept, scope), !looksOn && isReady)
                    guard looksOn else { return }
                    self.fileQueue.asyncAfter(deadline: .now() + 0.09) {
                        guard DispatchQueue.main.sync(execute: { mine == self.run }) else { return }
                        let files = Self.files(typed, memory)
                        DispatchQueue.main.async {
                            guard mine == self.run else { return }
                            self.lastFiles = files
                            deliver(Self.ordered(ready + files, scope), true)
                        }
                    }
                }
            }
        }
    }

    /// "quit safari", "uninstall zoom"
    private func deeds(_ typed: String, _ apps: [AppCatalogue.App], _ running: Set<String>) -> [Find] {
        let words = typed.split(separator: " ", maxSplits: 1).map(String.init)
        guard words.count == 2, let verb = ["quit": "Quit", "uninstall": "Uninstall"][words[0].lowercased()] else { return [] }
        let q = QuickMatch.fold(words[1]), isQuit = verb == "Quit", model = self.model
        return apps.compactMap { app -> Find? in
            guard isQuit ? running.contains(app.url.path) : !app.url.path.hasPrefix("/System/") else { return nil }
            let match = max(QuickMatch.score(folded: q, in: app.folded), app.fileName.map { QuickMatch.score(folded: q, in: $0) } ?? 0)
            guard match > 0.45 else { return nil }
            return Find(id: verb.lowercased() + ":" + app.url.path, kind: .action, picture: .app(app.url.path), title: "\(verb) \(app.shown)", detail: isQuit ? "" : "and everything it has left behind", verb: isQuit ? verb : "Look", score: 1 + match) {
                if isQuit { Self.quit(app.url) } else { model.uninstall(app.url) }
            }
        }
    }

    /// Without it there's nothing to list.
    private var permission: Find {
        let isAllowed = OtherApps.areAllowed
        return Find(id: "reach:allow", kind: .action, picture: .symbol(isAllowed ? "switch.2" : "hand.raised.fill", .orange), title: isAllowed ? "Turn It On" : "Allow \(Permission.accessibility.title)",
                    detail: "to see what \(reach.front?.localizedName ?? "the app in front") can do", verb: isAllowed ? "Turn On" : "Allow") { [model] in
            model.prefs.searchApps = true
            if isAllowed { model.search.show(in: .commands) } else { PermissionCenter.shared.ask(.accessibility) }
        }
    }

    /// Nobody is waiting for it any more.
    func stop() {
        run += 1
        lastFiles = []
    }

    private static func ordered(_ finds: [Find], _ scope: Scope) -> [Find] {
        var seen = Set<String>(), count: [Find.Kind: Int] = [:], list: [Find] = []
        // (Equally good ones keep their order, so nothing jumps about while you type.)
        for i in finds.indices.sorted(by: { finds[$0].score == finds[$1].score ? $0 < $1 : finds[$0].score > finds[$1].score }) {
            let find = finds[i]
            guard seen.insert(find.id).inserted else { continue }
            count[find.kind, default: 0] += 1
            if scope == .all, count[find.kind]! > find.kind.limit { continue }
            list.append(find)
            if list.count == (scope == .all ? 24 : scope == .emoji ? 120 : 400) { break }
        }
        return list
    }

    private static let otherNames = Locked<[String: [String]]>([:])

    /// The title, and the other words it can be found by, ready to compare.
    private static func names(of find: Find) -> [String] {
        otherNames.with { known in
            if let names = known[find.id] { return names }
            let names = ([find.title] + (extraWords[find.id] ?? [])).map(QuickMatch.fold)
            known[find.id] = names
            return names
        }
    }

    // MARK: Before you type

    /// The apps you open most, filled up with those in your Dock.
    func favourites(_ count: Int, done: @escaping ([Find]) -> Void) {
        let pinned = model.prefs.ownApps, often = memory.favourites("app:", count).map { String($0.dropFirst(4)) }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.activationPolicy == .regular ? $0.bundleURL?.path : nil })
        AppCatalogue.shared.all { apps in
            let known = Dictionary(apps.map { ($0.url.path, $0) }, uniquingKeysWith: { a, _ in a })
            var seen = Set<String>(), list: [Find] = []
            for path in pinned + often + Self.dock() where list.count < count {
                guard let app = known[path], seen.insert(path).inserted else { continue }
                list.append(Self.app(app, runs: running.contains(path), match: 1))
            }
            done(list)
        }
    }

    /// What's likely now: the call that's about to start, the link you've just copied, what you did last.
    func suggestions(_ count: Int) -> [Find] {
        var list: [Find] = []
        if let next = model.nextEvent, let link = next.link, next.start.timeIntervalSinceNow < 900 {
            list.append(Find(id: "event:" + next.id, kind: .event, picture: .symbol("video.fill", .green), title: "Join \(next.title)", detail: EventRow.timeText(for: next, now: Date()), verb: "Join") { Front.open(link) })
        }
        if let last = model.clipboard.items.first(where: { !$0.pinned }), last.kind == .link, Date().timeIntervalSince(last.date) < 600, let url = URL(string: last.text.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host {
            list.append(Find(id: "clip:open", kind: .clip, picture: .symbol("link", .cyan), title: "Open the link you copied", detail: host.replacingOccurrences(of: "www.", with: "")) { Front.open(url) })
        }
        // (Not what asks first: nobody restarts twice in a row.)
        for id in memory.recent(12, without: ["app:", "emoji:", "menu:"]) where list.count < count {
            if let find = resolve(id), !find.detail.hasSuffix("asks first") { list.append(find) }
        }
        return Array(list.prefix(count))
    }

    private func resolve(_ id: String) -> Find? {
        if id.hasPrefix("file:") {
            let path = String(id.dropFirst(5))
            return FileManager.default.fileExists(atPath: path) ? Self.file(path, nil, match: 1) : nil
        }
        return (commands + modules + settings + shortcuts).first { $0.id == id }
    }

    /// What's in the Dock, in its order.
    static func dock() -> [String] {
        let tiles = UserDefaults(suiteName: "com.apple.dock")?.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
        return tiles.compactMap { tile in
            let data = (tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any]
            return (data?["_CFURLString"] as? String).flatMap { URL(string: $0) }.flatMap { $0.isFileURL ? $0.path : nil }
        }
    }

    // MARK: Apps and files

    private static func app(_ app: AppCatalogue.App, runs: Bool, match: Double) -> Find {
        Find(id: "app:" + app.url.path, kind: .app, picture: .app(app.url.path), title: app.shown, detail: runs ? "Open" : "", verb: runs ? "Switch" : "Open", score: match + (runs ? 0.03 : 0),
             file: app.url, other: runs ? .init(verb: "Quit") { quit(app.url) } : .init(verb: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }) { launch(app.url) }
    }

    static func launch(_ url: URL) { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }

    static func quit(_ url: URL) { NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == url.path }.forEach { $0.terminate() } }

    private static func file(_ path: String, _ used: Date?, match: Double) -> Find {
        let url = URL(fileURLWithPath: path), folder = (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
        let type = UTType(filenameExtension: url.pathExtension) ?? (url.pathExtension.isEmpty ? .folder : .data)
        // Opened lately: up to a tenth better.
        let fresh = used.map { max(0, 1 - Date().timeIntervalSince($0) / (30 * 86400)) } ?? 0
        return Find(id: "file:" + path, kind: .file, picture: .file(type), title: url.lastPathComponent, detail: folder == "~" ? "Home" : folder, score: match * Find.Kind.file.weight + 0.1 * fresh + (isOwn(path) ? 0.08 : -0.03 * Double(min(max(path.split(separator: "/").count - 5, 0), 6))),
                    file: url, other: .init(verb: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }) { Front.open(url) }
    }

    /// Where people keep what they made themselves, rather than what some tool has put on the disk.
    private static let ownFolders = ["Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Library/Mobile Documents", "Library/CloudStorage"].map { NSHomeDirectory() + "/" + $0 }
    private static func isOwn(_ path: String) -> Bool { ownFolders.contains { path.hasPrefix($0 + "/") } }

    /// Asks Spotlight for names. With nothing typed: what you've opened in the last days.
    private static func files(_ typed: String, _ memory: SearchMemory) -> [Find] {
        let words = typed.split(separator: " ").map { $0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "*", with: "\\*") }
        let noApps = "kMDItemContentTypeTree != \"com.apple.application\"cd"
        // Your own folders first: a developer's Mac has thousands of files called "report" that nobody is looking for.
        let question = words.isEmpty ? "kMDItemLastUsedDate >= $time.now(-1209600) && \(noApps) && kMDItemContentTypeTree != \"public.folder\"cd"
            : words.map { "kMDItemDisplayName == \"\($0)*\"cdw" }.joined(separator: " && ") + " && " + noApps
        var list = ask(question, in: ownFolders)
        if list.count < 60 { list += ask(question).filter { !isOwn($0.path) } }
        if list.isEmpty, typed.count > 2 { list = ask(words.map { "kMDItemDisplayName == \"*\($0)*\"cd" }.joined(separator: " && ") + " && " + noApps) }
        let q = QuickMatch.fold(typed)
        var finds = list.map { found -> Find in
            let name = QuickMatch.fold((found.path as NSString).lastPathComponent)
            var find = file(found.path, found.used, match: q.isEmpty ? 0.5 : max(QuickMatch.score(folded: q, in: name), 0.5))
            find.score += memory.boost(find.id, typed: typed)
            return find
        }
        finds.sort { (a, b) -> Bool in a.score > b.score }
        return Array(finds.prefix(60))
    }

    private static func ask(_ question: String, in folders: [String]? = nil) -> [(path: String, used: Date?)] {
        guard let query = MDQueryCreate(kCFAllocatorDefault, question as CFString, nil, nil) else { return [] }
        MDQuerySetSearchScope(query, (folders ?? [kMDQueryScopeHome as String]) as CFArray, 0)
        MDQuerySetMaxCount(query, 400)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        let library = NSHomeDirectory() + "/Library/"
        var list: [(String, Date?)] = []
        for i in 0..<MDQueryGetResultCount(query) {
            guard let raw = MDQueryGetResultAtIndex(query, i) else { continue }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String, !path.hasPrefix(library) || isOwn(path), !junk.contains(where: { path.contains($0) }) else { continue }
            list.append((path, MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date))
        }
        return list
    }

    private static let junk = ["/node_modules/", "/.", "/site-packages/", "/vendor/", "/DerivedData/", "/toolcache/", "/hostedtoolcache/", "/Pods/", "/__pycache__/", ".photoslibrary/", ".app/"]

    // MARK: Clipboard and emoji

    private func clips(_ items: [ClipItem], _ snippets: [String], _ q: String, all: Bool, pastes: Bool) -> [Find] {
        var list: [Find] = []
        let verb = pastes ? "Paste" : "Copy"
        for (i, item) in items.enumerated() {
            let name = item.kind == .image ? "picture image" : QuickMatch.fold(item.preview)
            // (Whole words you've copied, not every text with these three letters in it.)
            let fits = q.isEmpty ? all : all ? name.contains(q) : q.count > 2 && (name.hasPrefix(q) || name.contains(" " + q) || name.contains("/" + q) || name.contains("." + q))
            guard fits else { continue }
            let line = item.preview.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            let picture: Find.Picture = item.kind == .color ? .swatch(item.text) : item.kind == .image ? item.imagePath.map { .image($0) } ?? .symbol("photo", .cyan) : .symbol(item.symbol, .cyan)
            list.append(Find(id: "clip:" + item.id.uuidString, kind: .clip, picture: picture, title: item.kind == .image ? "Picture" : line, detail: item.date.formatted(.relative(presentation: .named)), verb: verb,
                             score: (q.isEmpty ? 0.5 : 0.9) * Find.Kind.clip.weight - Double(min(i, 200)) * 0.0004) { [model] in model.clipboard.copy(item) })
        }
        for (i, text) in snippets.enumerated() where q.isEmpty ? all : QuickMatch.fold(text).contains(q) {
            list.append(Find(id: "snippet:\(i)", kind: .clip, picture: .symbol("text.quote", .purple), title: text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text, detail: "Snippet", verb: verb,
                             score: 0.95 * Find.Kind.clip.weight) { [model] in model.clipboard.copyText(text) })
        }
        return list
    }

    private func emoji(_ q: String, all: Bool, _ memory: SearchMemory) -> [Find] {
        let items: [Emoji.Item]
        if q.isEmpty {
            // Yours first, then the ones everybody uses.
            let known = Dictionary(Emoji.all.map { ($0.text, $0) }, uniquingKeysWith: { a, _ in a })
            let yours = memory.favourites("emoji:", 24).map { String($0.dropFirst(6)) }
            var seen = Set<String>()
            items = (yours + Emoji.popular).filter { seen.insert($0).inserted }.compactMap { known[$0] } + Emoji.signs.prefix(24)
        } else { items = Emoji.find(q, count: all ? 120 : 3) }
        return items.enumerated().map { i, item in
            Find(id: "emoji:" + item.text, kind: .emoji, picture: .text(item.text), title: item.title.isEmpty ? item.name.capitalized : item.title.capitalized, verb: "Copy",
                 score: (all ? 1 : 0.9) * Find.Kind.emoji.weight - Double(i) * 0.001) { [model] in model.clipboard.copyText(item.text) }
        }
    }

    // MARK: Answers

    /// Sums, money, words, web addresses, and everything you can say to the island.
    private func answers(_ typed: String, home: String, tongue: String, beside found: [Find]) -> [Find] {
        var list: [Find] = []
        let best = found.map(\.score).max() ?? 0
        func answer(_ id: String, _ symbol: String, _ color: Color, _ title: String, _ detail: String, copy: String? = nil) {
            list.append(Find(id: "answer:" + id, kind: .answer, picture: .symbol(symbol, color), title: title, detail: detail, verb: "Copy", score: 5) { [model] in model.clipboard.copyText(copy ?? title) })
        }
        if let money = QuickMoney.read(typed, home: home) {
            let question = "\(Self.sum(money.amount, money.from))"
            if let value = QuickMoney.convert(money, rates: Rates.shared.latest) {
                answer("money", "banknote.fill", .green, Self.sum(value, money.to), question + Rates.shared.age, copy: value.formatted(.number.precision(.fractionLength(2)).grouping(.never)))
            } else {
                Rates.shared.fetch()
                answer("money", "banknote.fill", .green, "…", "Asking for today’s rates")
            }
        }
        if let site = Self.site(typed) {
            list.append(Find(id: "answer:site", kind: .action, picture: .symbol("safari.fill", .blue), title: "Open \(site.host?.replacingOccurrences(of: "www.", with: "") ?? typed)", detail: "In your browser", score: 4) { Front.open(site) })
        }
        if let word = Self.word(asked: typed), let meaning = Self.definition(of: word) {
            answer("word", "character.book.closed.fill", .brown, meaning, word, copy: meaning)
        }
        if TranslateView.isAvailable, let wish = QuickTranslate.read(typed, languages: TranslateView.names) {
            list.append(Find(id: "answer:translate", kind: .action, picture: .symbol("character.bubble.fill", .cyan), title: "Translate “\(wish.text)”", detail: "to " + TranslateView.name(wish.language ?? tongue),
                             verb: "Translate", score: wish.isPlain ? 3.6 : 0.9) { [model] in model.translate(wish.text, to: wish.language) })
            if wish.isPlain { return list }
        }
        let intent = Assistant.understand(typed: typed)
        switch intent {
        case .ask, .open, .search: break
        default:
            let hint = Assistant.preview(of: intent, typed: typed)
            let isAnswer: Bool
            switch intent { case .compute, .time: isAnswer = true; default: isAnswer = false }
            // "lock" is in the list of things to do already.
            let isListed = found.contains { $0.kind == .command && $0.score > 0.7 }
            if isAnswer { if !hint.title.isEmpty { answer("sum", hint.symbol, hint.color, hint.title, hint.text) } } else if !isListed {
                // A name that fits exactly is meant, even if the word could also be an order ("focus", "notes").
                list.append(Find(id: "answer:intent", kind: .action, picture: .symbol(hint.symbol, hint.color), title: hint.title, detail: hint.text, verb: Self.verb(for: intent), score: best > 0.96 ? 0.95 : 3) { [model] in model.assistant.type(typed, as: intent) })
            }
        }
        if list.isEmpty, best < 0.7, typed.count > 3, !typed.contains(" "), typed.allSatisfy(\.isLetter), let meaning = Self.definition(of: typed) {
            list.append(Find(id: "answer:word", kind: .answer, picture: .symbol("character.book.closed.fill", .brown), title: typed.capitalized, detail: meaning, verb: "Look Up", score: 0.28) {
                if let url = URL(string: "dict://" + (typed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? typed)) { Front.open(url) }
            })
        }
        let isQuestion = VoiceIntent.isQuestion(typed)
        if Intelligence.isReady, typed.count > 3 {
            list.append(Find(id: "ask:model", kind: .ask, picture: .symbol("sparkles", .purple), title: "Ask “\(typed)”", detail: "Apple Intelligence, on this Mac", verb: "Ask", score: isQuestion ? 2.5 : 0.12) { [model] in model.assistant.type(typed, as: .ask(typed)) })
        }
        list.append(Find(id: "ask:web", kind: .web, picture: .symbol("globe", .blue), title: "Search the web for “\(typed)”", verb: "Search", score: isQuestion ? 2.4 : 0.1) { Assistant.search(typed) })
        return list
    }

    private static func verb(for intent: VoiceIntent) -> String {
        switch intent {
        case .timer, .alarm, .focus: return "Start"
        case .event, .reminder, .todo, .note: return "Add"
        case .volume, .brightness, .set: return "Change"
        case .weather, .battery, .nextEvent, .date, .timeLeft: return "Show"
        default: return "Run"
        }
    }

    private static func sum(_ value: Double, _ code: String) -> String { value.formatted(.currency(code: code).precision(.fractionLength(value >= 1000 && value == value.rounded() ? 0 : 2))) }

    private static func site(_ text: String) -> URL? {
        guard !text.contains(" "), !text.contains("@"), text.count > 3 else { return nil }
        let link = text.lowercased().hasPrefix("http") ? text : "https://" + text
        guard let url = URL(string: link), let host = url.host, let end = host.split(separator: ".").last, host.contains("."), end.count > 1, end.allSatisfy(\.isLetter),
              // "report.pdf" is a file.
              text.lowercased().hasPrefix("http") || text.contains("/") || !["pdf", "doc", "docx", "txt", "jpg", "png", "app", "zip", "mov", "mp3", "mp4", "key", "pages", "numbers", "swift", "py", "js", "md"].contains(end.lowercased()) else { return nil }
        return url
    }

    /// "define serendipity", "meaning of ennui"
    private static func word(asked text: String) -> String? {
        let t = text.lowercased()
        for lead in ["define ", "definition of ", "meaning of ", "what does "] where t.hasPrefix(lead) {
            let word = text.dropFirst(lead.count).replacingOccurrences(of: " mean", with: "").trimmingCharacters(in: CharacterSet(charactersIn: " ?“”\""))
            return word.isEmpty ? nil : word
        }
        return nil
    }

    /// From the Mac's own dictionary, without the phonetics.
    private static func definition(of word: String) -> String? {
        guard let text = DCSCopyTextDefinition(nil, word as CFString, CFRange(location: 0, length: (word as NSString).length))?.takeRetainedValue() as String? else { return nil }
        let parts = text.components(separatedBy: "|"), body = (parts.count > 2 ? parts[2...].joined(separator: "|") : text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.count > 2 else { return nil }
        return body.count > 180 ? body.prefix(180).trimmingCharacters(in: .whitespaces) + "…" : body
    }

    // MARK: Things to do

    private var modules: [Find] {
        IslandTab.standardOrder.map { tab in
            Find(id: "module:" + tab.rawValue, kind: .module, picture: .symbol(tab.symbol, .white), title: tab.title, detail: "In the island") { [model] in model.open(tab: tab); model.keyboardHold = true }
        }
    }

    private var shortcuts: [Find] {
        model.shortcuts.all.map { name in
            Find(id: "shortcut:" + name, kind: .shortcut, picture: .symbol("square.2.layers.3d.fill", .pink), title: name, verb: "Run") { [model] in model.shortcuts.run(name) }
        }
    }

    private var events: [Find] {
        model.calendar.week.map { event in
            Find(id: "event:" + event.id, kind: .event, picture: .symbol(event.link == nil ? "calendar" : "video.fill", event.link == nil ? .red : .green), title: event.title,
                 detail: event.start.formatted(.dateTime.weekday(.wide).hour().minute()), verb: event.link == nil ? "Open" : "Join") {
                if let link = event.link { Front.open(link) } else { Self.launch(URL(fileURLWithPath: "/System/Applications/Calendar.app")) }
            }
        }
    }

    private lazy var settings: [Find] = Self.panes.map { title, pane, _ in
        Find(id: "pane:" + pane, kind: .setting, picture: .symbol("gearshape.fill", .gray), title: title, detail: "System Settings") {
            if let list = pane.range(of: "?") { SystemSettingsLink.open(String(pane[list.upperBound...])) } else { SystemSettingsLink.openPane(pane) }
        }
    } + SettingsPane.allCases.map { page in
        Find(id: "own:" + page.rawValue, kind: .setting, picture: .symbol(page.symbol, page.color), title: page.title, detail: "NotchIsland Settings") { [model] in model.openSettings(at: page) }
    }

    private lazy var commands: [Find] = {
        let model = self.model
        func make(_ id: String, _ title: String, _ symbol: String, _ color: Color, _ detail: String = "", _ go: @escaping () -> Void) -> Find {
            Find(id: "do:" + id, kind: .command, picture: .symbol(symbol, color), title: title, detail: detail == "Switch" ? "" : detail, verb: detail == "Switch" ? "Switch" : "Run", go: go)
        }
        /// Once the notch has closed again.
        func after(_ go: @escaping () -> Void) -> () -> Void { { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: go) } }
        func folder(_ id: String, _ title: String, _ symbol: String, _ path: String) -> Find {
            Find(id: "do:" + id, kind: .command, picture: .symbol(symbol, .cyan), title: title, detail: "Folder") { Front.open(URL(fileURLWithPath: path)) }
        }
        let home = NSHomeDirectory()
        return [
            make("lock", "Lock Screen", "lock.fill", .white, "", after { SystemSwitches.lockScreen() }),
            make("displayoff", "Turn Display Off", "display", .white, "", after { SystemSwitches.sleepDisplay() }),
            make("sleep", "Sleep", "moon.fill", .indigo, "", after { _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["sleepnow"]) }),
            make("restart", "Restart…", "arrow.clockwise.circle.fill", .orange, "macOS asks first") { LoginWindow.ask(.restart) },
            make("shutdown", "Shut Down…", "power.circle.fill", .red, "macOS asks first") { LoginWindow.ask(.shutDown) },
            make("logout", "Log Out…", "rectangle.portrait.and.arrow.right.fill", .orange, "macOS asks first") { LoginWindow.ask(.logOut) },
            make("saver", "Start Screen Saver", "sparkles.tv.fill", .cyan, "", after { SystemSwitches.startScreenSaver() }),
            make("dark", "Dark Mode", "circle.lefthalf.filled", .indigo, "Switch") { model.switches.setDark(!model.switches.isDark) },
            make("wifi", "Wi-Fi On or Off", "wifi", .blue, "Switch") { model.switches.setWiFi(!(model.switches.wifiOn ?? false)) },
            make("night", "Night Shift", "sun.horizon.fill", .orange, "Switch") { model.switches.setNightShift(!(model.switches.nightShiftOn ?? false)) },
            make("awake", "Keep Awake", "cup.and.saucer.fill", .orange, "Switch") { model.keepAwake.isOn ? model.keepAwake.stop() : model.keepAwake.start() },
            make("mic", "Mute or Unmute Microphone", "mic.slash.fill", .red, "Switch") { model.mic.toggleMute() },
            make("paper", "Paper Screen", "doc.plaintext.fill", .yellow, "Switch") { PaperScreen.shared.toggle() },
            make("incognito", "Incognito", "eyeglasses", .purple, "Pauses the clipboard and tracking") { model.prefs.incognito.toggle() },
            make("shot", "Screenshot of an Area", "camera.viewfinder", .cyan, "", after { model.screenCapture.screenshot(.selection) }),
            make("shotwindow", "Screenshot of a Window", "macwindow", .cyan, "", after { model.screenCapture.screenshot(.window) }),
            make("markup", "Mark Up the Last Screenshot", "pencil.tip.crop.circle", .cyan, "", after { model.markUpLast() }),
            make("record", "Record the Screen", "record.circle", .red, "Again to stop", after { model.screenCapture.toggleRecording() }),
            make("ocr", "Copy Text from the Screen", "text.viewfinder", .cyan, "Reads QR codes, too", after { model.screenCapture.copyTextFromScreen() }),
            make("colour", "Pick a Colour", "eyedropper.halffull", .cyan, "", after { model.screenCapture.pickColor() }),
            make("pin", "Pin a Part of the Screen", "pin.fill", .cyan, "", after { model.screenCapture.pinArea() }),
            make("focus", "Start a Focus Session", "brain.head.profile", .orange, "\(model.prefs.pomodoroFocus) minutes") { model.startFocus() },
            make("dictate", "Speak to the Island", "waveform", .purple, "") { model.assistant.listen() },
            make("clean", "Cleaning Mode", "sparkles", .cyan, "Dark screen, no keys", after { model.startCleaning() }),
            make("desk", "Desk Display", "display.2", .cyan, "", after { model.openDesk?() }),
            make("camera", "Camera Window", "camera.fill", .cyan, "") { model.openCameraWindow() },
            make("basket", "New Basket", "basket.fill", .cyan, "For files on the move") { model.basket.toggleAll() },
            make("desktop", "Show the Desktop", "menubar.dock.rectangle", .white, "", after { SystemSwitches.showDesktop() }),
            make("mission", "Mission Control", "rectangle.3.group.fill", .white, "", after { SystemSwitches.missionControl() }),
            make("trash", "Empty Trash…", "trash.fill", .red, "Finder asks first") { FinderOrders.emptyTrash() },
            make("speed", "Test Internet Speed", "gauge.with.dots.needle.67percent", .green, "Takes about 15 seconds") { model.assistant.type("speed test", as: .speedTest) },
            make("awakeapp", "Keep Awake While This App Is Open", "cup.and.saucer.fill", .orange, "") { model.keepAwake.start(while: NSWorkspace.shared.frontmostApplication) },
            make("settings", "NotchIsland Settings", "gearshape.fill", .gray, "") { model.openSettings() },
            make("quit", "Quit NotchIsland", "xmark.circle.fill", .red, "") { NSApp.terminate(nil) },
            folder("downloads", "Downloads", "arrow.down.circle.fill", home + "/Downloads"), folder("desktopfolder", "Desktop", "menubar.dock.rectangle", home + "/Desktop"),
            folder("documents", "Documents", "doc.fill", home + "/Documents"), folder("homefolder", "Home Folder", "house.fill", home), folder("applications", "Applications", "square.grid.3x3.fill", "/Applications"),
            folder("icloud", "iCloud Drive", "icloud.fill", home + "/Library/Mobile Documents/com~apple~CloudDocs"), folder("trashfolder", "Trash", "trash", home + "/.Trash")
        ] + Tool.all.map { tool in
            make("tool:" + tool.id, tool.title, tool.symbol, tool.color, tool.about, tool.isOnScreen ? after(tool.run) : tool.run)
        }
    }()

    /// What else people type for these.
    private static let extraWords: [String: [String]] = {
        var words: [String: [String]] = [
            "do:lock": ["lock mac"], "do:markup": ["annotate", "draw on a picture", "arrow", "redact", "blur", "pixelate"], "do:displayoff": ["screen off", "display off"], "do:sleep": ["suspend"], "do:restart": ["reboot"], "do:shutdown": ["power off", "turn off mac"], "do:logout": ["sign out"],
            "do:wifi": ["wifi", "wireless"], "do:night": ["warm screen", "blue light"], "do:dark": ["light mode", "appearance", "theme"], "do:awake": ["caffeine", "caffeinate", "no sleep", "amphetamine"], "do:mic": ["mute", "microphone"], "do:shot": ["screenshot", "capture area", "screen grab"],
            "do:shotwindow": ["screenshot window"], "do:record": ["screen recording", "record video"], "do:ocr": ["ocr", "read text", "qr code", "scan text"], "do:colour": ["color picker", "colour picker", "eyedropper", "pick color"],
            "do:focus": ["pomodoro", "concentrate"], "do:dictate": ["voice", "talk", "assistant"], "do:clean": ["clean keyboard", "wipe screen"], "do:trash": ["bin", "delete trash"], "do:speed": ["speed test", "internet speed", "wifi speed"],
            "do:desktop": ["show desktop", "hide windows"], "do:mission": ["all windows"], "do:paper": ["eye comfort", "grain"], "do:incognito": ["private"], "do:settings": ["preferences", "options"], "do:basket": ["file basket", "drop zone"],
            "module:home": ["music", "player", "song", "lyrics"], "module:controls": ["switches", "toggles"], "module:shelf": ["file shelf", "airdrop"], "module:agenda": ["calendar", "events"], "module:timer": ["stopwatch", "countdown", "focus sounds"],
            "module:tools": ["utilities"], "module:workspaces": ["window layouts", "profiles"], "module:passwords": ["authenticator", "2fa", "totp", "vault"], "module:news": ["rss", "stocks", "crypto", "currency"],
            "module:house": ["smart home", "lights", "hue", "home assistant"], "module:habits": ["water", "time tracking", "billing"], "module:mail": ["inbox", "email"],
            "module:notes": ["to-do", "scratchpad", "todo"], "module:capture": ["screenshots"], "module:system": ["cpu", "memory", "battery", "app volume"], "module:mirror": ["mirror", "webcam", "selfie"], "module:actions": ["siri shortcuts", "dictation"],
            "module:world": ["weather", "clocks", "time zones"], "module:code": ["claude code", "pull requests", "github"], "module:convert": ["converter", "pdf", "compress"], "module:clipboard": ["copied", "history", "snippets"]
        ]
        for tool in Tool.all { words["do:tool:" + tool.id] = tool.words + [tool.name] }
        for (_, pane, extra) in panes where !extra.isEmpty { words["pane:" + pane] = extra }
        return words
    }()

    /// The pages of System Settings, by the names people know them by.
    private static let panes: [(String, String, [String])] = [
        ("Wi-Fi Settings", "com.apple.wifi-settings-extension", ["wireless", "wifi settings"]), ("Bluetooth Settings", "com.apple.BluetoothSettings", []), ("Network", "com.apple.Network-Settings.extension", ["ethernet", "dns", "ip address"]),
        ("VPN", "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension", []), ("Notifications", "com.apple.Notifications-Settings.extension", ["alerts"]), ("Sound", "com.apple.Sound-Settings.extension", ["volume", "output", "input", "speakers"]),
        ("Focus Settings", "com.apple.Focus-Settings.extension", ["do not disturb"]), ("Screen Time Settings", "com.apple.Screen-Time-Settings.extension", ["app limits"]), ("About This Mac", "com.apple.SystemProfiler.AboutExtension", ["serial number", "macos version"]),
        ("Software Update", "com.apple.Software-Update-Settings.extension", ["update macos", "upgrade"]), ("Storage", "com.apple.settings.Storage", ["disk space", "free space"]), ("AirDrop & Handoff", "com.apple.AirDrop-Handoff-Settings.extension", ["airplay receiver"]),
        ("Login Items", "com.apple.LoginItems-Settings.extension", ["startup apps", "open at login", "extensions"]), ("Language & Region", "com.apple.Localization-Settings.extension", ["currency", "format"]), ("Date & Time", "com.apple.Date-Time-Settings.extension", ["time zone", "clock"]),
        ("Sharing", "com.apple.Sharing-Settings.extension", ["file sharing", "screen sharing", "computer name"]), ("Time Machine", "com.apple.Time-Machine-Settings.extension", ["backup"]), ("Accessibility", "com.apple.Accessibility-Settings.extension", ["voiceover", "zoom", "reduce motion"]),
        ("Appearance", "com.apple.Appearance-Settings.extension", ["accent colour", "accent color", "dark mode"]), ("Siri & Apple Intelligence", "com.apple.Siri-Settings.extension", ["siri", "apple intelligence"]), ("Menu Bar", "com.apple.ControlCenter-Settings.extension", ["control center", "menu bar icons"]),
        ("Desktop & Dock", "com.apple.Desktop-Settings.extension", ["dock size", "hot corners", "stage manager", "widgets"]), ("Displays", "com.apple.Displays-Settings.extension", ["monitor", "resolution", "true tone", "night shift settings"]),
        ("Wallpaper", "com.apple.Wallpaper-Settings.extension", ["background picture"]), ("Screen Saver Settings", "com.apple.ScreenSaver-Settings.extension", []), ("Battery", "com.apple.Battery-Settings.extension", ["low power mode", "energy", "charge limit", "stop charging at 80"]),
        ("Lock Screen Settings", "com.apple.Lock-Screen-Settings.extension", ["require password"]), ("Touch ID & Password", "com.apple.Touch-ID-Settings.extension", ["fingerprint"]), ("Users & Groups", "com.apple.Users-Groups-Settings.extension", ["accounts", "guest"]),
        ("Internet Accounts", "com.apple.Internet-Accounts-Settings.extension", ["mail accounts"]), ("Keyboard", "com.apple.Keyboard-Settings.extension", ["key repeat", "shortcuts", "input sources", "text replacements"]), ("Mouse", "com.apple.Mouse-Settings.extension", ["scroll direction"]),
        ("Trackpad", "com.apple.Trackpad-Settings.extension", ["gestures", "tap to click"]), ("Printers & Scanners", "com.apple.Print-Scan-Settings.extension", ["printer"]), ("Privacy & Security", "com.apple.settings.PrivacySecurity.extension", ["permissions", "filevault", "firewall"]),
        ("Camera Permission", "com.apple.settings.PrivacySecurity.extension?Privacy_Camera", []), ("Microphone Permission", "com.apple.settings.PrivacySecurity.extension?Privacy_Microphone", []), ("Screen Recording Permission", "com.apple.settings.PrivacySecurity.extension?Privacy_ScreenCapture", []),
        (Permission.accessibility.title + (Permission.accessibility.title == "Accessibility" ? " Permission" : ""), "com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility", ["accessibility permission", "control other apps"]), ("Full Disk Access", "com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles", [])
    ]
}

/// A value several threads may touch.
final class Locked<Value> {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func with<T>(_ body: (inout Value) -> T) -> T { lock.withLock { body(&value) } }
}

/// Today's exchange rates, from the European Central Bank by way of frankfurter.dev. Only fetched when you ask what money
/// is worth, and nothing but the question "today's rates, please" leaves the Mac.
final class Rates {
    static let shared = Rates()
    private struct Sheet: Codable { var day: String; var fetched: Date; var rates: [String: Double] }
    private let sheet = Locked<Sheet?>(UserDefaults.standard.data(forKey: "rates").flatMap { try? JSONDecoder().decode(Sheet.self, from: $0) })
    private let isFetching = Locked(false)
    /// Called on the main queue once there are new ones.
    var onChange: (() -> Void)?

    /// For one euro. Empty until they've been fetched once.
    var latest: [String: Double] {
        let known = sheet.with { $0 }
        if known.map({ Date().timeIntervalSince($0.fetched) > 6 * 3600 }) ?? true { fetch() }
        return known?.rates ?? [:]
    }

    /// " · rate of 24 Dec", when it isn't from these days.
    var age: String { sheet.with { $0 }.flatMap { Date().timeIntervalSince($0.fetched) > 4 * 86400 ? " · rate of \($0.day)" : nil } ?? "" }

    func fetch() {
        guard isFetching.with({ busy in defer { busy = true }; return !busy }), let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=EUR") else { return }
        URLSession.shared.dataTask(with: URLRequest(url: url, timeoutInterval: 8)) { [self] data, _, _ in
            struct Answer: Decodable { let date: String; let rates: [String: Double] }
            let answer = data.flatMap { try? JSONDecoder().decode(Answer.self, from: $0) }
            if let answer {
                let new = Sheet(day: answer.date, fetched: Date(), rates: answer.rates)
                sheet.with { $0 = new }
                UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: "rates")
            }
            // (Without a connection: try again in a while, not with every letter.)
            DispatchQueue.main.asyncAfter(deadline: .now() + (answer == nil ? 20 : 0)) { self.isFetching.with { $0 = false } }
            if answer != nil { DispatchQueue.main.async { self.onChange?() } }
        }.resume()
    }
}

/// Restart, shut down and log out, with macOS's own question first.
enum LoginWindow {
    enum Order { case restart, shutDown, logOut }

    static func ask(_ order: Order) {
        let code: FourCharCode
        switch order {
        case .restart: code = 0x7272_7374   // kAEShowRestartDialog 'rrst'
        case .shutDown: code = 0x7273_646E  // kAEShowShutdownDialog 'rsdn'
        case .logOut: code = 0x6C6F_676F    // kAELogOut 'logo'
        }
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
        let event = NSAppleEventDescriptor(eventClass: 0x6165_7674, eventID: code, targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        DispatchQueue.global(qos: .userInitiated).async { _ = try? event.sendEvent(options: .noReply, timeout: 3) }
    }
}

/// What Finder does best itself.
enum FinderOrders {
    static func emptyTrash() {
        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            // (Asks even if you've told Finder not to: from here it could be a slip of the finger.)
            let script = """
            tell application "Finder"
                set usual to warns before emptying of trash
                set warns before emptying of trash to true
                activate
                with timeout of 120 seconds
                    try
                        empty trash
                    end try
                end timeout
                set warns before emptying of trash to usual
            end tell
            """
            NSAppleScript(source: script)?.executeAndReturnError(&error)
        }
    }
}
