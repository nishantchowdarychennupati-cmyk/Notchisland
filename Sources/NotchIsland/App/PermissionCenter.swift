import AppKit
import ApplicationServices
import AVFoundation
import Combine
import CoreBluetooth
import CoreLocation
import EventKit
import Speech
import UserNotifications

/// Everything macOS asks you about before NotchIsland may use it.
enum Permission: String, CaseIterable, Identifiable {
    case accessibility, screenRecording, calendars, reminders, microphone, speech, systemAudio, camera, automation, location, bluetooth, notifications, fullDisk
    var id: Self { self }

    /// Since macOS 27.3 an app can't put itself on the lists for other apps and for the whole disk: you add it there by hand.
    /// (For pictures and tests on an earlier one: defaults write local.notchisland.app pretendNewLists -bool YES)
    static let hasNewLists: Bool = {
        if #available(macOS 27.3, *) { return true }
        return UserDefaults.standard.bool(forKey: "pretendNewLists")
    }()

    /// As macOS calls it, so that it can be found in System Settings.
    var title: String {
        switch self {
        case .accessibility:
            if Self.hasNewLists { return "System & App Protection Override" }
            if #available(macOS 27, *) { return "Device Control and Data Access" }
            return "Accessibility"
        case .screenRecording: return "Screen Recording"
        case .calendars: return "Calendars"
        case .reminders: return "Reminders"
        case .microphone: return "Microphone"
        case .speech: return "Speech Recognition"
        case .systemAudio: return "System Audio"
        case .camera: return "Camera"
        case .automation: return "Music & Spotify"
        case .location: return "Location"
        case .bluetooth: return "Bluetooth"
        case .notifications: return "Notifications"
        case .fullDisk: return "Full Disk Access"
        }
    }

    var purpose: String {
        switch self {
        case .accessibility: return "Volume and brightness in the notch, notifications, window snap, direct paste, cleaning mode, hold ⌘Q, and Search in other apps"
        case .screenRecording: return "Screenshots and screen recordings"
        case .calendars: return "Upcoming events, with a Join button for calls"
        case .reminders: return "Today’s reminders, to tick off in the island"
        case .microphone: return "Voice, dictation and sound in your videos"
        case .speech: return "Turns what you say into commands and text"
        case .systemAudio: return "Bars that move with the real music, and a volume for each app"
        case .camera: return "The Camera tab and the posture reminder"
        case .automation: return "Reads and controls these two players directly"
        case .location: return "The weather where you are"
        case .bluetooth: return "The Bluetooth switch, and connecting your devices"
        case .notifications: return "Sends alerts to Notification Center too"
        case .fullDisk: return "Shows which Focus is on, and how much an app leaves behind when it goes"
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: return "accessibility"
        case .screenRecording: return "rectangle.dashed.badge.record"
        case .calendars: return "calendar"
        case .reminders: return "checklist"
        case .microphone: return "mic.fill"
        case .speech: return "waveform"
        case .systemAudio: return "hifispeaker.fill"
        case .camera: return "camera.fill"
        case .automation: return "music.note"
        case .location: return "location.fill"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .notifications: return "bell.badge.fill"
        case .fullDisk: return "internaldrive.fill"
        }
    }

    /// The list in System Settings → Privacy & Security.
    fileprivate var anchor: String {
        switch self {
        case .accessibility: return "Privacy_Accessibility"
        case .screenRecording: return "Privacy_ScreenCapture"
        case .calendars: return "Privacy_Calendars"
        case .reminders: return "Privacy_Reminders"
        case .microphone: return "Privacy_Microphone"
        case .speech: return "Privacy_SpeechRecognition"
        case .systemAudio: return "Privacy_ScreenCapture"
        case .camera: return "Privacy_Camera"
        case .automation: return "Privacy_Automation"
        case .location: return "Privacy_LocationServices"
        case .bluetooth: return "Privacy_Bluetooth"
        case .notifications: return ""
        case .fullDisk: return "Privacy_AllFiles"
        }
    }

    /// The page where it's allowed, and beside it what to click there.
    func openSettings() {
        if self == .notifications { SystemSettingsLink.openPane("com.apple.Notifications-Settings.extension") } else { SystemSettingsLink.open(anchor) }
        PermissionGuide.shared.show(self)
    }
}

/// Whether NotchIsland may use the other apps: their windows and menus, and the keyboard.
///
/// Since macOS 27.3 that can be allowed for a few apps only, and the usual question answers "yes" to that as well. What
/// NotchIsland does with it concerns every app, so there it asks about all of them.
enum OtherApps {
    private static let all: CFDictionary? = {
        func word(_ name: String) -> CFString? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)?.load(as: Unmanaged<CFString>.self).takeUnretainedValue()
        }
        guard let target = word("kAXTrustedCheckOptionTargetBundleIdentifier"), let everyone = word("kAXTrustedCheckTargetAllApplications") else { return nil }
        return [target: everyone] as CFDictionary
    }()

    static var areAllowed: Bool { all.map { AXIsProcessTrustedWithOptions($0) } ?? AXIsProcessTrusted() }
    /// Allowed for some of them, which is of no use here.
    static var areAllowedInPart: Bool { all != nil && AXIsProcessTrusted() && !areAllowed }
    /// There, an app that has once heard "no" goes on hearing it about the keyboard until it starts again.
    static var needRestart: Bool { all != nil && areAllowed && !CGPreflightPostEventAccess() }
}

/// The one place that knows what is allowed and asks for it. Every "Allow" button in the app comes here.
///
/// macOS shows each of its questions only once. A button that merely repeats the question does nothing at all the
/// second time, so when no question can appear this opens the right page of System Settings instead. Then it keeps
/// looking for a few minutes, so switches and warnings in the app follow the moment you've allowed something.
final class PermissionCenter: ObservableObject {
    enum State: Equatable { case allowed, notAsked, denied, unknown }

    static let shared = PermissionCenter()

    @Published private(set) var states: [Permission: State] = [:]
    /// Asked for since the app started: the button then says where to go next.
    @Published private(set) var asked: Set<Permission> = []
    /// Other apps, but not all of them.
    @Published private(set) var isAllowedInPart = false
    /// Being asked for just now: macOS's question is on its way, or a player is waiting for your answer to it.
    @Published private(set) var waiting: Set<Permission> = []
    /// Neither Music nor Spotify has ever been opened on this Mac, so there's nothing yet that macOS could ask about.
    @Published private(set) var hasNoPlayer = false
    /// Called on the main queue when something has just been allowed or withdrawn.
    let changed = PassthroughSubject<Permission, Never>()

    private let location = CLLocationManager()
    /// Making one is how the question about Bluetooth is put.
    private var radio: CBCentralManager?
    /// (Kept: a store that's let go while macOS is asking takes the question with it.)
    private let events = EKEventStore()
    private var watcher: Timer?
    private var watchUntil = Date.distantPast
    private var hasLooked = false
    private var hasCleared = false
    private var cancellables = Set<AnyCancellable>()
    /// `tccutil`, one after another.
    static let queue = DispatchQueue(label: "notchisland.permissions", qos: .userInitiated)
    /// Everything about Music and Spotify. While macOS is asking about one of them, even looking waits for your answer, and nothing
    /// else has to wait with it.
    static let answers = DispatchQueue(label: "notchisland.permissions.players", qos: .userInitiated)
    private var isLooking = false, looksAgain = false

    private init() {
        // Back from System Settings.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .merge(with: DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.accessibility.api")))
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        // (While neither player is open macOS doesn't say, so its last answer counts.)
        if UserDefaults.standard.bool(forKey: "playersAllowed") { states[.automation] = .allowed }
        refresh()
    }

    func state(_ permission: Permission) -> State { states[permission] ?? .unknown }
    func isAllowed(_ permission: Permission) -> Bool { state(permission) == .allowed }

    /// macOS runs an app opened straight from the disk image or Downloads from a hidden, changing place. Nothing you
    /// allow there lasts, so it has to be in Applications first.
    static var isMisplaced: Bool {
        let path = Bundle.main.bundlePath
        return path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/")
    }

    /// Screen Recording only counts from the next start of the app.
    var needsRelaunch: Bool { asked.contains(.screenRecording) && !isAllowed(.screenRecording) }

    // MARK: Looking

    func refresh() {
        var now = states
        now[.accessibility] = OtherApps.areAllowed ? .allowed : .notAsked
        now[.screenRecording] = CGPreflightScreenCaptureAccess() ? .allowed : .notAsked
        now[.calendars] = Self.state(EKEventStore.authorizationStatus(for: .event))
        now[.reminders] = Self.state(EKEventStore.authorizationStatus(for: .reminder))
        now[.microphone] = Self.state(AVCaptureDevice.authorizationStatus(for: .audio))
        now[.camera] = Self.state(AVCaptureDevice.authorizationStatus(for: .video))
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: now[.speech] = .allowed
        case .notDetermined: now[.speech] = .notAsked
        default: now[.speech] = .denied
        }
        switch location.authorizationStatus {
        case .notDetermined: now[.location] = .notAsked
        case .denied, .restricted: now[.location] = .denied
        default: now[.location] = .allowed
        }
        now[.bluetooth] = Self.bluetooth
        // (Being allowed to record the screen isn't enough: macOS 26 asks about the sound all the same.)
        now[.systemAudio] = Self.systemAudio
        let focus = NSHomeDirectory() + "/Library/DoNotDisturb/DB/Assertions.json"
        now[.fullDisk] = FileManager.default.isReadableFile(atPath: focus) ? .allowed : .notAsked
        take(now)
        let inPart = OtherApps.areAllowedInPart
        if isAllowedInPart != inPart { isAllowedInPart = inPart }

        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let state: State
            switch settings.authorizationStatus {
            case .notDetermined: state = .notAsked
            case .denied: state = .denied
            default: state = .allowed
            }
            DispatchQueue.main.async { self?.take([.notifications: state]) }
        }
        lookAtPlayers()
    }

    /// (One look at a time, and one more if it was wanted meanwhile: while macOS is asking, it only comes back with your answer.)
    private func lookAtPlayers() {
        guard !waiting.contains(.automation) else { return }
        guard !isLooking else { looksAgain = true; return }
        isLooking = true
        Self.answers.async { [weak self] in
            let state = Self.automation(asking: false), isEarly = state == .unknown && Self.lastPlayer == nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLooking = false
                self.take([.automation: state])
                if self.hasNoPlayer != isEarly { self.hasNoPlayer = isEarly }
                if self.looksAgain { self.looksAgain = false; self.lookAtPlayers() }
            }
        }
    }

    private func take(_ new: [Permission: State]) {
        var next = states
        // (What can't be told just now stays as it was.)
        for (key, value) in new where value != .unknown || next[key] == nil { next[key] = value }
        guard next != states else { hasLooked = true; return }
        let before = states
        states = next
        if let players = next[.automation], players != before[.automation] { UserDefaults.standard.set(players == .allowed, forKey: "playersAllowed") }
        let first = !hasLooked
        hasLooked = true
        guard !first else { return }
        // macOS's question has been answered: back to the app you were in, unless a window is open here.
        if asked.contains(where: { before[$0] == .notAsked && next[$0] != .notAsked }) { Front.giveBack() }
        for permission in Permission.allCases {
            // (Learning how things are for the first time isn't a change.)
            guard let was = before[permission], was != .unknown, (was == .allowed) != (next[permission] == .allowed) else { continue }
            changed.send(permission)
        }
    }

    // macOS has no public way to look this one up or to ask for it: it asks when an app begins to listen. That
    // would be in the middle of a song, so the island looks first, and leaves asking to you.
    private static let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_NOW)
    private static var systemAudio: State {
        typealias Look = @convention(c) (CFString, CFDictionary?) -> Int
        guard #available(macOS 14.2, *), let tcc, let look = dlsym(tcc, "TCCAccessPreflight") else { return .unknown }
        switch unsafeBitCast(look, to: Look.self)("kTCCServiceAudioCapture" as CFString, nil) {
        case 0: return .allowed
        case 1: return .denied
        default: return .notAsked
        }
    }
    private static func askForSystemAudio(_ done: @escaping (Bool) -> Void) {
        typealias Ask = @convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void
        guard let tcc, let ask = dlsym(tcc, "TCCAccessRequest") else { return done(false) }
        unsafeBitCast(ask, to: Ask.self)("kTCCServiceAudioCapture" as CFString, nil, done)
    }

    /// (Looking at this never puts the question. Reading whether Bluetooth is on does.)
    static var bluetooth: State {
        switch CBManager.authorization {
        case .allowedAlways: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private static func state(_ status: EKAuthorizationStatus) -> State {
        switch status {
        case .fullAccess: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private static func state(_ status: AVAuthorizationStatus) -> State {
        switch status {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    private static let players = ["com.apple.Music", "com.spotify.client"]
    private static func isRunning(_ app: String) -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty }

    /// The player you used last, if you've ever used one. (Every Mac has Music. The first time it's opened it puts its welcome over
    /// whatever you're doing and won't quit before you've been through that, so it has to be you who opens it.)
    private static var lastPlayer: URL? {
        let used = players.compactMap { id -> (app: URL, time: Date)? in
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let item = MDItemCreateWithURL(nil, app as CFURL),
                  let time = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date else { return nil }
            return (app, time)
        }
        return used.max { $0.time < $1.time }?.app
    }

    /// Whether Music and Spotify may be controlled. Only running apps can say. (Not on the main queue: it can wait.)
    private static func automation(asking: Bool) -> State {
        var result = State.unknown
        for app in players where isRunning(app) {
            switch player(app, asking: asking) {
            case .allowed: if result == .unknown { result = .allowed }
            case .notAsked: if result != .denied { result = .notAsked }
            case .denied: result = .denied
            case .unknown: break
            }
        }
        return result
    }

    /// The same for one of them. If macOS has yet to ask you about it, asking means waiting for your answer.
    static func player(_ app: String, asking: Bool) -> State {
        let target = NSAppleEventDescriptor(bundleIdentifier: app)
        return withExtendedLifetime(target) {
            guard let address = target.aeDesc else { return .unknown }
            switch AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, asking) {
            case noErr: return .allowed
            case OSStatus(errAEEventNotPermitted): return .denied
            case -1744: return .notAsked   // errAEEventWouldRequireUserConsent
            default: return .unknown
            }
        }
    }

    /// Looks once a second for a while: you're on your way through System Settings.
    func watch() {
        watchUntil = Date().addingTimeInterval(240)
        guard watcher == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            self.refresh()
            if Date() > self.watchUntil || self.asked.allSatisfy({ self.isAllowed($0) }) {
                timer.invalidate()
                self.watcher = nil
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        watcher = t
    }

    // MARK: Asking

    func ask(_ permission: Permission) {
        refresh()
        guard !isAllowed(permission), !waiting.contains(permission) else { return }
        let again = asked.contains(permission)
        asked.insert(permission)
        watch()
        Front.leave()
        // A question from an app without a Dock icon can end up behind the window you're working in.
        NSApp.activate(ignoringOtherApps: true)

        switch permission {
        case .accessibility:
            // (By now it's on the list. The new lists offer it below their + button when it has just asked.)
            if again, !Permission.hasNewLists { return permission.openSettings() }
            waiting.insert(permission)
            let prompt: () -> Void = {
                let before = PermissionGuide.questions().map(\.number)
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                Task { await self.lead(to: permission, past: before) }
            }
            // An entry from an earlier build is switched on but has no effect, and no switching helps. Once per start, clear
            // it, so that the entry in System Settings belongs to this very app. (One for a few apps only can be widened.)
            guard !hasCleared, !OtherApps.areAllowedInPart else { return prompt() }
            hasCleared = true
            Self.queue.async {
                if !OtherApps.areAllowed { PermissionRepair.clear(["Accessibility"]) }
                DispatchQueue.main.async(execute: prompt)
            }
        case .screenRecording:
            if again { return permission.openSettings() }
            let before = PermissionGuide.questions().map(\.number)
            _ = CGRequestScreenCaptureAccess()
            Task { await lead(to: permission, past: before) }
        case .calendars:
            question(permission) { done in events.requestFullAccessToEvents { granted, _ in done(granted) } }
        case .reminders:
            question(permission) { done in events.requestFullAccessToReminders { granted, _ in done(granted) } }
        case .microphone:
            question(permission) { done in AVCaptureDevice.requestAccess(for: .audio, completionHandler: done) }
        case .camera:
            question(permission) { done in AVCaptureDevice.requestAccess(for: .video, completionHandler: done) }
        case .speech:
            question(permission) { done in SFSpeechRecognizer.requestAuthorization { done($0 == .authorized) } }
        case .systemAudio:
            question(permission) { done in Self.askForSystemAudio(done) }
        case .notifications:
            question(permission) { done in UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in done(granted) } }
        case .location:
            if state(.location) == .notAsked && !again { location.requestWhenInUseAuthorization() } else { permission.openSettings() }
        case .bluetooth:
            guard state(.bluetooth) == .notAsked, !again else { return permission.openSettings() }
            radio = CBCentralManager(delegate: nil, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        case .automation:
            Task { await askAboutPlayers() }
        case .fullDisk:
            // Trying is what puts the app on the list.
            _ = try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + "/Library/DoNotDisturb/DB/Assertions.json"))
            permission.openSettings()
        }
    }

    /// macOS only asks about a player that's running. With neither open, the one you used last is started out of sight, and quits
    /// again afterwards. (Without that the button led to a list NotchIsland wasn't on.)
    @MainActor private func askAboutPlayers() async {
        waiting.insert(.automation)
        // (The one from the last time may still be on its way out.)
        while Front.guest != nil { try? await Task.sleep(for: .milliseconds(100)) }
        var guest: NSRunningApplication?
        if !Self.players.contains(where: Self.isRunning) {
            guard let app = await Self.away({ Self.lastPlayer }) else {
                hasNoPlayer = true
                waiting.remove(.automation)
                return
            }
            let quietly = NSWorkspace.OpenConfiguration()
            (quietly.activates, quietly.hides, quietly.addsToRecentItems) = (false, true, false)
            Front.guest = Bundle(url: app)?.bundleIdentifier
            guest = try? await NSWorkspace.shared.openApplication(at: app, configuration: quietly)
        }
        let (state, wasQuick) = await Self.away {
            let started = Date()
            while guest != nil, Self.automation(asking: false) == .unknown, Date().timeIntervalSince(started) < 15 { Thread.sleep(forTimeInterval: 0.2) }
            // An old "no", or an answer given to an earlier build, is cleared so that macOS asks again.
            if Self.automation(asking: false) == .denied { PermissionRepair.clear(["AppleEvents"]) }
            let begun = Date(), state = Self.automation(asking: true)
            return (state, Date().timeIntervalSince(begun) < 0.5)
        }
        // (One you've gone to in the meantime is yours, and stays.)
        if Front.guest != nil { guest?.terminate() }
        waiting.remove(.automation)
        take([.automation: state])
        // (A "no" that took a moment was yours.)
        if state != .allowed, wasQuick { Permission.automation.openSettings() } else { Front.answered() }
        // Nobody may speak to it before it's gone: that would bring it back.
        for _ in 0..<50 where guest?.isTerminated == false { try? await Task.sleep(for: .milliseconds(100)) }
        Front.guest = nil
    }

    private static func away<T>(_ work: @escaping () -> T) async -> T {
        await withCheckedContinuation { done in answers.async { done.resume(returning: work()) } }
    }

    /// macOS's question for these only leads on to System Settings, and the guide goes along from there.
    ///
    /// System Settings mustn't be opened behind its back: the question would stay where it is, and NotchIsland only gets on the
    /// list a good half second after it has appeared, while System Settings reads that list once, when it opens. But when no
    /// question comes, you've answered it before (or it's a version that doesn't put it), and there's only the switch.
    @MainActor private func lead(to permission: Permission, past before: [Int]) async {
        let begun = Date(), isSilent = permission == .accessibility && Permission.hasNewLists
        var patience = isSilent ? 0.9 : 1.5
        waiting.insert(permission)
        defer { waiting.remove(permission) }
        while Date().timeIntervalSince(begun) < patience {
            if !isSilent, let question = PermissionGuide.questions().first(where: { !before.contains($0.number) }) {
                return PermissionGuide.shared.show(permission, beside: question.number)
            }
            // (On a slow Mac it takes seconds from the start of the program that puts it to its window. One that's been there for
            // longer may have nothing to ask.)
            if !isSilent, let start = Self.questionerStart { patience = start > begun.addingTimeInterval(-3) ? 10 : 5 }
            try? await Task.sleep(for: .milliseconds(100))
        }
        permission.openSettings()
    }

    /// Since when the small program of macOS's own that puts these questions has been there, if it is.
    private static var questionerStart: Date? {
        var request: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())], size = 0
        guard sysctl(&request, 4, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var all = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = all.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&request, 4, &all, &size, nil, 0) == 0 else { return nil }
        // (macOS keeps the first sixteen letters of its name.)
        let own = all.prefix(size / MemoryLayout<kinfo_proc>.stride).filter { withUnsafeBytes(of: $0.kp_proc.p_comm) { $0.starts(with: "universalAccessA".utf8) } }
        return own.map { Date(timeIntervalSince1970: Double($0.kp_proc.p_un.__p_starttime.tv_sec)) }.max()
    }

    /// Puts macOS's own question. When it answers "no" straight away, no question appeared: you've answered it before,
    /// and only System Settings can change that.
    private func question(_ permission: Permission, _ put: (@escaping (Bool) -> Void) -> Void) {
        guard state(permission) != .denied else { return permission.openSettings() }
        let begun = Date()
        put { granted in
            DispatchQueue.main.async { [weak self] in
                self?.refresh()
                if !granted, Date().timeIntervalSince(begun) < 0.5 { permission.openSettings() } else { Front.answered() }
            }
        }
    }

    /// Starts the app afresh, and back on the page about permissions if that's where you were.
    static func relaunch() {
        let isOpen = NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "sleep 0.8; /usr/bin/open \"$0\"" + (isOpen ? "; sleep 1; /usr/bin/open 'notchisland://settings?page=permissions'" : ""), Bundle.main.bundlePath]
        guard (try? shell.run()) != nil else { return }
        NSApp.terminate(nil)
    }
}
