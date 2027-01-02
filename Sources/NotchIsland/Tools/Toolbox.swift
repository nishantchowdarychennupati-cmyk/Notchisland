import AppKit
import Combine
import SwiftUI

/// What you've set for the tools that came with version 13. All of it in one place, and everything that runs by itself is off
/// until you switch it on.
struct ToolSettings: Codable, Equatable {
    // While you type
    var expands = false
    var snippets = [Snippet(trigger: ";date", text: "{date}"), Snippet(trigger: ";hi", text: "Hi {cursor},\n\nBest wishes")]
    var hyperKey = false
    var hyperEscape = true
    /// Hold ⌘ for a moment, and every shortcut of the app is listed.
    var cheatSheet = false
    var writingKey = true

    // On the screen
    var showsKeys = false
    var showsAllKeys = false
    var showsClicks = true
    var zoomsFilms = false
    var dims = false
    var dimLevel = 0.45
    var palettes = [Palette(name: "Mine", colours: [])]

    // Sound and calls
    var pushToTalk = false
    /// The key that's held: 61 right ⌥, 54 right ⌘, 63 fn.
    var talkKey = 61
    /// Keeps this microphone, whatever gets connected. Empty: macOS decides.
    var microphone = ""
    var logsSensors = true
    var equaliser = EqualiserSettings()

    // Private matters
    var hidesWhileSharing = false
    var hidesDesktop = true
    var forgetsSecrets = true

    // Notifications in the notch
    var mutedApps: [String] = []
    var people: [String] = []

    // Windows
    var workspaces: [Workspace] = []
    var restoresWindows = false

    // Files
    var cloud = CloudPlace()
    var usesCloud = false
    var rules: [FolderRule] = []

    // News, home and habits
    var feeds = ["https://hnrss.org/frontpage", "https://feeds.bbci.co.uk/news/world/rss.xml"]
    var quotes = ["AAPL", "^GSPC", "BTC-USD", "EURUSD=X"]
    var homeAddress = ""
    var hueAddress = ""
    var homeFavourites: [String] = []
    var habits = [Habit(name: "Water", symbol: "drop.fill", goal: 8), Habit(name: "Stretch", symbol: "figure.flexibility", goal: 3)]
    var projects: [String] = []
    var rates: [String: Double] = [:]
    var currency = ""
    var recipe = PasswordRecipe()
    var pet = false
    var petKind = "cat"
    /// Minutes until the vault locks itself. 0: only with the Mac.
    var vaultMinutes = 10
}

struct Palette: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var colours: [String]
}

/// A value kept in the app's settings or, for bigger things, in a file of its own. Written a moment after the last change.
final class Saved<Value: Codable & Equatable>: ObservableObject {
    @Published var v: Value { didSet { if v != oldValue { later() } } }
    private let key: String
    private let file: URL?
    private var work: DispatchWorkItem?

    /// `start` is what it is without anything saved, and what's missing in something an earlier version saved.
    init(_ key: String, _ start: Value, inFile: Bool = false) {
        self.key = key
        file = inFile ? Self.folder.appendingPathComponent(key + ".json") : nil
        let data = file.map { try? Data(contentsOf: $0) } ?? UserDefaults.standard.data(forKey: key)
        v = data.flatMap { Self.read($0, over: start) } ?? start
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in self?.save() }
    }

    static var folder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NotchIsland", isDirectory: true) }

    private static func read(_ data: Data, over start: Value) -> Value? {
        if let whole = try? JSONDecoder().decode(Value.self, from: data) { return whole }
        guard let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let fresh = try? JSONEncoder().encode(start),
              var all = try? JSONSerialization.jsonObject(with: fresh) as? [String: Any] else { return nil }
        // One by one: something that can't be read any more must not take the rest with it.
        var best = start
        for (name, value) in old {
            let before = all[name]
            all[name] = value
            if let data = try? JSONSerialization.data(withJSONObject: all), let new = try? JSONDecoder().decode(Value.self, from: data) { best = new } else { all[name] = before }
        }
        return best
    }

    private func later() {
        work?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        self.work = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func save() {
        guard let work else { return }
        work.cancel()
        self.work = nil
        guard let data = try? JSONEncoder().encode(v) else { return }
        guard let file else { return UserDefaults.standard.set(data, forKey: key) }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

/// Keeps the tools together and starts those you've switched on.
final class Toolbox: ObservableObject {
    static let shared = Toolbox()
    let settings = Saved("toolbox", ToolSettings())
    var s: ToolSettings {
        get { settings.v }
        set { if newValue != settings.v { settings.v = newValue } }
    }
    private(set) weak var model: IslandModel?
    private var watching = Set<AnyCancellable>()

    let expander = Expander()
    let hyper = HyperKey()
    let talk = PushToTalk()
    let keys = KeyCaster()
    let dimmer = Dimmer()
    let sheet = CheatSheet()
    let inputs = InputLock()
    let sensors = SensorLog()
    let veil = SharingVeil()
    let layouts = WindowLayouts()
    let pet = PetKeeper()
    let rules = FolderRules()

    func begin(_ model: IslandModel) {
        guard self.model == nil else { return }
        self.model = model
        model.media.onShown = { [weak model] in model?.media.readPlaylists() }
        settings.objectWillChange.sink { [weak self] in
            self?.objectWillChange.send()
            DispatchQueue.main.async { self?.follow() }
        }.store(in: &watching)
        // What needs Accessibility starts the moment that's allowed.
        PermissionCenter.shared.objectWillChange.sink { [weak self] in DispatchQueue.main.async { self?.follow() } }.store(in: &watching)
        follow()
    }

    private var last: ToolSettings?
    private var wasAllowed = false

    private func follow() {
        let allowed = OtherApps.areAllowed
        guard last != s || allowed != wasAllowed else { return }
        last = s
        wasAllowed = allowed
        expander.setOn(s.expands && !s.snippets.isEmpty, s.snippets)
        hyper.setOn(s.hyperKey, escape: s.hyperEscape)
        talk.setOn(s.pushToTalk, key: s.talkKey)
        keys.setOn(s.showsKeys, all: s.showsAllKeys, clicks: s.showsClicks)
        dimmer.setOn(s.dims, level: s.dimLevel)
        sheet.setOn(s.cheatSheet)
        inputs.keep(s.microphone)
        sensors.setOn(s.logsSensors)
        veil.setOn(s.hidesWhileSharing, desktop: s.hidesDesktop)
        layouts.setOn(s.restoresWindows)
        pet.setOn(s.pet)
        rules.set(s.rules)
        EqualiserKeeper.shared.set(s.equaliser)
        model?.objectWillChange.send()
    }

    /// Everything that holds keys or sounds lets go of them.
    func end() {
        hyper.setOn(false, escape: false)
        talk.setOn(false, key: 0)
        EqualiserKeeper.shared.stop()
        Passwords.lockForGood()
    }

    // MARK: Small helpers

    /// A few words beside the notch. What's too long for there drops down as a card, so that nothing ends in dots.
    func say(_ symbol: String, _ text: String, for seconds: TimeInterval = 2.4) {
        DispatchQueue.main.async {
            guard let model = self.model else { return }
            guard !model.isOpen, Peek.width(of: text) > 124 else { return model.showPeek(.info(symbol: symbol, text: text), for: seconds) }
            let parts = text.components(separatedBy: ". ")
            model.notify(Notice(id: "said", symbol: symbol, color: symbol.hasPrefix("exclamation") ? .orange : .cyan, title: parts[0], detail: parts.dropFirst().joined(separator: ". ")), for: max(seconds, 3.2))
        }
    }

    /// A card that stays a while, with its buttons.
    func card(_ id: String, _ symbol: String, _ color: Color, _ title: String, _ detail: String = "", _ choices: [String] = [], files: [URL] = [], for seconds: TimeInterval = 8, act: ((Int?) -> Void)? = nil) {
        DispatchQueue.main.async {
            self.model?.notify(Notice(id: id, symbol: symbol, color: color, title: title, detail: detail, choices: choices.enumerated().map { .init(title: $1, isMain: $0 == 0) }, files: files), for: seconds, act: act)
        }
    }

    /// Asks for Accessibility when it's missing. True: go ahead.
    func mayReachApps() -> Bool {
        if OtherApps.areAllowed { return true }
        say("hand.raised.fill", "Allow \(Permission.accessibility.title) first", for: 4)
        PermissionCenter.shared.ask(.accessibility)
        return false
    }

    /// Runs a tool of macOS and gives what it says.
    @discardableResult static func run(_ tool: String, _ arguments: [String], input: String? = nil) -> (ok: Bool, text: String) {
        let process = Process(), out = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = out
        process.standardError = errors
        let into = Pipe()
        if input != nil { process.standardInput = into }
        guard (try? process.run()) != nil else { return (false, "") }
        if let input { into.fileHandleForWriting.write(Data(input.utf8)); try? into.fileHandleForWriting.close() }
        // (Both are emptied at once, or a long complaint would stop the tool for good.)
        var trouble = Data()
        let group = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: group) { trouble = errors.fileHandleForReading.readDataToEndOfFile() }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        process.waitUntilExit()
        let ok = process.terminationStatus == 0
        return (ok, String(decoding: ok || trouble.isEmpty ? data : trouble, as: UTF8.self))
    }

    /// The same with an administrator's password, which macOS asks for.
    static func runAsAdmin(_ command: String) -> (ok: Bool, text: String) {
        let script = "do shell script \"" + command.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\" with administrator privileges"
        return run("/usr/bin/osascript", ["-e", script])
    }

    static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

/// The window on top, in the app you're in.
enum FrontWindow {
    struct Info { let id: CGWindowID; let pid: pid_t; let frame: CGRect; let title: String; let app: String }

    /// Frames count from the top left, as the window server has them.
    static func find(of app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> Info? {
        guard let app, let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        for window in list where (window[kCGWindowOwnerPID as String] as? pid_t) == app.processIdentifier && (window[kCGWindowLayer as String] as? Int) == 0 {
            guard let box = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box), frame.width > 60, frame.height > 60,
                  let id = window[kCGWindowNumber as String] as? CGWindowID else { continue }
            return Info(id: id, pid: app.processIdentifier, frame: frame, title: window[kCGWindowName as String] as? String ?? "", app: app.localizedName ?? "")
        }
        return nil
    }

    static func flipped(_ rect: CGRect) -> NSRect { NSRect(x: rect.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - rect.maxY, width: rect.width, height: rect.height) }
}

/// A see-through panel that never takes the keyboard.
final class OverlayPanel: NSPanel {
    var takesKeys = false
    override var canBecomeKey: Bool { takesKeys }

    /// After a question from macOS the keyboard is with the app below, and esc would go there.
    override func sendEvent(_ event: NSEvent) {
        if takesKeys, !isKeyWindow, event.type == .mouseMoved || event.type == .leftMouseDown { makeKey() }
        super.sendEvent(event)
    }

    init(_ frame: NSRect, level: NSWindow.Level = .screenSaver, clicks: Bool = false) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        self.level = level
        stays()
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = !clicks
        setFrame(frame, display: false)
    }

    func fade(in seconds: TimeInterval = 0.16) {
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = seconds; animator().alphaValue = 1 }
    }
    func fadeOut(_ seconds: TimeInterval = 0.2, then: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ $0.duration = seconds; animator().alphaValue = 0 }) { self.orderOut(nil); then() }
    }
}

extension NSScreen {
    static var underPointer: NSScreen? { screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? main }
    var number: CGDirectDisplayID { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 }
}
