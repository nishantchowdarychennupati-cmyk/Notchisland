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
        case .accessibility: return "Volume and brightness in the notch, notifications, window snap, direct paste, cleaning mode"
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
        case .fullDisk: return "Shows which Focus is on"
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
    /// macOS is about to ask, or has asked, and there's no answer yet.
    @Published private(set) var waiting: Permission?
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
    /// `tccutil` and questions that wait for an answer, one after another.
    static let queue = DispatchQueue(label: "notchisland.permissions", qos: .userInitiated)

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
        Self.queue.async { [weak self] in
            let state = Self.automation(asking: false)
            DispatchQueue.main.async { self?.take([.automation: state]) }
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

    /// Whether Music and Spotify may be controlled. Only running apps can say. (Not on the main queue: it can wait.)
    private static func automation(asking: Bool) -> State {
        var result = State.unknown
        for app in ["com.apple.Music", "com.spotify.client"] where !NSRunningApplication.runningApplications(withBundleIdentifier: app).isEmpty {
            let target = NSAppleEventDescriptor(bundleIdentifier: app)
            guard let address = target.aeDesc else { continue }
            let answer = AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, asking)
            if answer == noErr {
                if result == .unknown { result = .allowed }
            } else if answer == OSStatus(errAEEventNotPermitted) {
                result = .denied
            } else if answer == OSStatus(-1744) {   // errAEEventWouldRequireUserConsent
                if result != .denied { result = .notAsked }
            }
        }
        return result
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
        guard !isAllowed(permission) else { return }
        let again = asked.contains(permission)
        asked.insert(permission)
        watch()
        // A question from an app without a Dock icon can end up behind the window you're working in.
        NSApp.activate(ignoringOtherApps: true)

        switch permission {
        case .accessibility:
            // (By now it's on the list. The new lists offer it below their + button when it has just asked.)
            if again, !Permission.hasNewLists { return permission.openSettings() }
            let prompt: () -> Void = {
                let before = PermissionGuide.questions().map(\.number)
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                self.lead(to: permission, past: before)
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
            lead(to: permission, past: before)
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
            guard waiting != permission else { return }
            waiting = permission
            withPlayer { [weak self] guest in
                // An old "no", or an answer given to an earlier build, is cleared so that macOS asks again.
                if Self.automation(asking: false) == .denied { PermissionRepair.clear(["AppleEvents"]) }
                let begun = Date(), state = Self.automation(asking: true), wasQuick = Date().timeIntervalSince(begun) < 0.5
                DispatchQueue.main.async {
                    if let guest, guest == Front.guest { guest.terminate() }
                    self?.waiting = nil
                    self?.take([.automation: state])
                    // (A "no" that took a moment was yours.)
                    if state != .allowed, wasQuick { permission.openSettings() } else { Front.giveBack(orComeBack: guest != nil) }
                }
            }
        case .fullDisk:
            // Trying is what puts the app on the list.
            _ = try? Data(contentsOf: URL(fileURLWithPath: NSHomeDirectory() + "/Library/DoNotDisturb/DB/Assertions.json"))
            permission.openSettings()
        }
    }

    /// macOS only asks about a player that's running. With neither open, the one you used last is started out of sight, to be quit
    /// again afterwards. (Without that the button led to a list NotchIsland wasn't on.)
    private func withPlayer(_ work: @escaping (NSRunningApplication?) -> Void) {
        let players = ["com.spotify.client", "com.apple.Music"]
        func lastUsed(_ app: URL) -> Date { MDItemCreateWithURL(nil, app as CFURL).flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date } ?? .distantPast }
        guard players.allSatisfy({ NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty }),
              let url = players.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).max(by: { lastUsed($0) < lastUsed($1) })
        else { return Self.queue.async { work(nil) } }
        let how = NSWorkspace.OpenConfiguration()
        how.activates = false
        how.hides = true
        how.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: how) { [weak self] app, _ in
            if let app {
                DispatchQueue.main.async {
                    Front.guest = app
                    self?.keepAway(app)
                }
            }
            Self.queue.async {
                let begun = Date()
                while app != nil, Self.automation(asking: false) == .unknown, Date().timeIntervalSince(begun) < 15 { Thread.sleep(forTimeInterval: 0.2) }
                work(app)
            }
        }
    }

    /// The first time it's ever opened, Music puts its welcome over whatever you're doing, though it's told to stay out of sight,
    /// and it won't quit while that's there. So it's hidden as soon as it shows, until a moment after your answer.
    private func keepAway(_ guest: NSRunningApplication, for rest: Int = 30) {
        let isOver = waiting != .automation, sinceAnswer = isOver ? Double(30 - rest) / 10 : 1
        // Unless you've opened it yourself: then a click or a key has just brought it up. (Not the one that was your answer.)
        let isYours = guest.isActive && [CGEventType.leftMouseDown, .keyDown].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < min(sinceAnswer, 0.6)
        }
        guard !guest.isTerminated, rest > 0, !isYours else { return Front.guest = nil }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        if windows.contains(where: { $0[kCGWindowOwnerPID as String] as? pid_t == guest.processIdentifier && $0[kCGWindowLayer as String] as? Int == 0 }) { guest.hide() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.keepAway(guest, for: isOver ? rest - 1 : rest) }
    }

    /// macOS's question for these only leads on to System Settings, and the guide goes along from there.
    ///
    /// System Settings mustn't be opened behind its back: the question would stay where it is, and NotchIsland only gets on the
    /// list a good half second after it has appeared, while System Settings reads that list once, when it opens. But when no
    /// question comes, you've answered it before (or it's a version that doesn't put it), and there's only the switch.
    private func lead(to permission: Permission, past before: [Int], since begun: Date = Date()) {
        let isSilent = permission == .accessibility && Permission.hasNewLists
        if !isSilent, let question = PermissionGuide.questions().first(where: { !before.contains($0.number) }) {
            return PermissionGuide.shared.show(permission, beside: question.number)
        }
        // (On a slow Mac it takes seconds from the start of the program that puts it to its window.)
        let patience = isSilent ? 0.9 : Self.isQuestionComing(since: begun) ? 10 : 1.5
        guard Date().timeIntervalSince(begun) < patience else { return permission.openSettings() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.lead(to: permission, past: before, since: begun) }
    }

    /// The small program of macOS's own that puts these questions has just been started.
    private static func isQuestionComing(since begun: Date) -> Bool {
        var request: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())], size = 0
        guard sysctl(&request, 4, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var all = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride + 8)
        size = all.count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&request, 4, &all, &size, nil, 0) == 0 else { return false }
        return all.prefix(size / MemoryLayout<kinfo_proc>.stride).contains { process in
            // (macOS keeps the first sixteen letters of its name.)
            withUnsafeBytes(of: process.kp_proc.p_comm) { $0.starts(with: "universalAccessA".utf8) }
                && Double(process.kp_proc.p_un.__p_starttime.tv_sec) > begun.timeIntervalSince1970 - 3
        }
    }

    /// Puts macOS's own question. When it answers "no" straight away, no question appeared: you've answered it before,
    /// and only System Settings can change that.
    private func question(_ permission: Permission, _ put: (@escaping (Bool) -> Void) -> Void) {
        guard state(permission) != .denied else { return permission.openSettings() }
        let begun = Date()
        put { granted in
            DispatchQueue.main.async { [weak self] in
                self?.refresh()
                if !granted, Date().timeIntervalSince(begun) < 0.5 { permission.openSettings() } else { Front.giveBack() }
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
