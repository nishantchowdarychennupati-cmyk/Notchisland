import AppKit
import Combine
import SwiftUI

/// Short-lived pop-outs shown beside the notch while the island is closed.
enum Peek: Equatable {
    case charging(Int)
    case lowBattery(Int)
    case timerDone
    case pomodoro(String)
    case event(title: String, minutes: Int)
    case shelfAdded(Int)
    case volume(Float, muted: Bool)
    case brightness(Float)
    case device(name: String, symbol: String)
    case track(title: String, artist: String)
    case shortcut(name: String, ok: Bool)
    case copied
    case captured(video: Bool)
    case notification(title: String, body: String)
    case focus(on: Bool, name: String?)
    case downloaded(name: String)
    case score(String)
    case agent(project: String, needsInput: Bool)
    case review(String)
    /// A short message with an icon (capture countdown, "Text copied", colour codes…).
    case info(symbol: String, text: String)
    case unlocked
    case accessoryLow(name: String, symbol: String, level: Int)
    case drive(name: String)
    case network(on: Bool, name: String)
    case desktop(index: Int, count: Int)
    case takeBreak
    case morning
    case rain(minutes: Int)
    /// ⌘Q is being held, or was let go too soon.
    case quitting(QuitHint)
    /// An alert with its own words and buttons.
    case notice(Notice)

    /// Identity used for transitions: values of the same kind update in place (e.g. a volume bar).
    var key: String {
        switch self {
        case .charging: return "charging"
        case .lowBattery: return "low"
        case .timerDone: return "done"
        case .pomodoro: return "pomodoro"
        case .event: return "event"
        case .shelfAdded: return "shelf"
        case .volume: return "volume"
        case .brightness: return "brightness"
        case .device: return "device"
        case .track: return "track"
        case .shortcut: return "shortcut"
        case .copied: return "copied"
        case .captured: return "captured"
        case .notification: return "notification"
        case .focus: return "focus"
        case .downloaded: return "downloaded"
        case .score: return "score"
        case .agent: return "agent"
        case .review: return "review"
        case .info: return "info"
        case .unlocked: return "unlocked"
        case .accessoryLow: return "accessory"
        case .drive: return "drive"
        case .network: return "network"
        case .desktop: return "desktop"
        case .takeBreak: return "break"
        case .morning: return "morning"
        case .rain: return "rain"
        case .quitting: return "quitting"
        case .notice(let notice): return "notice-" + notice.id
        }
    }

    /// Volume or brightness level, for alerts that are one.
    var level: Float? {
        switch self {
        case .volume(let level, let muted): return muted ? 0 : level
        case .brightness(let level): return level
        default: return nil
        }
    }

    /// Alerts that shouldn't get lost if something else interrupts them.
    var isImportant: Bool {
        switch self {
        case .lowBattery, .timerDone, .pomodoro, .event, .notification, .agent, .review, .captured, .accessoryLow, .drive, .takeBreak, .notice: return true
        default: return false
        }
    }

    /// How long a few words are beside the notch.
    static func width(of text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)]).width) }

    /// Width added on each side of the notch.
    var side: CGFloat {
        switch self {
        case .volume, .brightness: return 104
        case .device, .track: return 116
        case .notification: return 150
        case .agent, .review, .notice: return 120
        case .info(_, let text): return min(max(108, Self.width(of: text) + 20), 168)
        case .score: return 110
        case .shortcut, .pomodoro, .downloaded: return 100
        case .focus: return 92
        case .network: return 104
        case .desktop: return 88
        case .quitting: return 94
        default: return 78
        }
    }
}

/// What the closed island shows beside the notch.
enum CompactContent: Equatable {
    case none
    case peek(Peek)
    case cameraRecording
    case screenRecording
    case recording
    case micLive
    case agent
    case eventSoon
    case timer
    case stopwatch
    case download
    case convert
    /// Several copied things, waiting for their ⌘V.
    case paste
    case media
    case sports
    /// A second player going on beside the one in front: the film while a song plays.
    case otherMedia
    case shelf
    case weather

    var key: String {
        switch self {
        case .none: return "none"
        case .peek(let p): return "peek-" + p.key
        case .cameraRecording: return "camrec"
        case .screenRecording: return "screenrec"
        case .recording: return "recording"
        case .micLive: return "mic"
        case .agent: return "agent"
        case .eventSoon: return "eventsoon"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .download: return "download"
        case .convert: return "convert"
        case .paste: return "paste"
        case .media: return "media"
        case .sports: return "sports"
        case .otherMedia: return "othermedia"
        case .shelf: return "shelf"
        case .weather: return "weather"
        }
    }

    /// The live activities you can rank, in the default order.
    static let rankable: [CompactContent] = [.cameraRecording, .screenRecording, .recording, .micLive, .agent,
                                             .eventSoon, .timer, .stopwatch, .paste, .convert, .download, .media, .sports]

    var title: String {
        switch self {
        case .cameraRecording: return "Camera Recording"
        case .screenRecording: return "Screen Recording"
        case .recording: return "Dictation"
        case .micLive: return "Microphone in Use"
        case .agent: return "Claude Code"
        case .eventSoon: return "Event Starting Soon"
        case .timer: return "Timer & Focus"
        case .stopwatch: return "Stopwatch"
        case .download: return "Downloads"
        case .convert: return "Converting"
        case .paste: return "Pasting in Order"
        case .media: return "Music"
        case .sports: return "Live Score"
        case .otherMedia: return "Other Player"
        case .shelf: return "File Shelf"
        case .weather: return "Weather"
        case .peek: return "Alert"
        case .none: return "Nothing"
        }
    }

    var symbol: String {
        switch self {
        case .cameraRecording: return "video.fill"
        case .screenRecording: return "record.circle"
        case .recording: return "mic.fill"
        case .micLive: return "mic.circle.fill"
        case .agent: return "sparkles"
        case .eventSoon: return "calendar.badge.clock"
        case .timer: return "timer"
        case .stopwatch: return "stopwatch"
        case .download: return "arrow.down.circle"
        case .convert: return "arrow.2.squarepath"
        case .paste: return "square.stack.3d.up.fill"
        case .media: return "music.note"
        case .sports: return "sportscourt"
        case .otherMedia: return "play.rectangle.on.rectangle"
        case .shelf: return "tray.full"
        case .weather: return "cloud.sun"
        case .peek: return "bell"
        case .none: return "circle"
        }
    }
}

/// What changes with every movement of your fingers or the pointer. It's kept apart from the model so that a
/// gesture redraws only the island's outline, never everything inside it.
final class IslandMotion: ObservableObject {
    /// Pull on the island: 0…1 stretches the closed one, 0…-1 squeezes the open one.
    @Published var pull: CGFloat = 0
    /// Sideways give while a swipe or a drag is about to skip a song: -1…1.
    @Published var lean: CGFloat = 0
    /// 0…1 as the pointer approaches the closed notch, for the "rubber band" stretch.
    @Published var approach: CGFloat = 0
    /// The mouse button is down on the closed island or a card.
    @Published var isPressed = false
}

/// Where the pointer is while it's behind the camera, measured from the middle of the notch. Only the swelling there follows it.
final class PointerTrail: ObservableObject {
    @Published private(set) var x: CGFloat = 0
    @Published private(set) var isInside = false
    private var entered = Date.distantPast
    /// It has only just gone in: it swells right there, and doesn't come over from where it was the last time.
    var isNew: Bool { Date().timeIntervalSince(entered) < 0.05 }

    /// Nil: it isn't behind the camera.
    func follow(_ now: CGFloat?) {
        if now != nil, !isInside { entered = Date() }
        if let now, now != x { x = now }
        if isInside != (now != nil) { isInside = now != nil }
    }
}

/// How far a swipe is between two tabs. Only the tab bar follows it.
final class TabSwipe: ObservableObject {
    @Published var progress: Double = 0 {
        didSet {
            let way = progress == 0 ? 0 : progress > 0 ? 1 : -1
            if way != self.way { self.way = way; towards.send(way) }
        }
    }
    private var way = 0
    /// The fingers have set off towards the next tab (1) or the one before (-1).
    let towards = PassthroughSubject<Int, Never>()
}

/// The tab you've chosen. By itself, because it moves with every notch of the wheel: only the marker, the name and the
/// page's dimming follow it. If the model announced it, the whole island would be redrawn for every icon you pass.
final class TabCursor: ObservableObject {
    @Published var tab: IslandTab = .home
    /// The next one, once your fingers are more than half way to it: its icon is lit then, and the name goes with the light.
    @Published var near: IslandTab?
    /// You're running along the row, and the page hasn't followed yet.
    @Published var isPassing = false
}

final class IslandModel: ObservableObject {
    @Published var isOpen = false
    /// The open island's content exists and is waiting, invisibly, for the opening animation. Building a
    /// whole tab takes longer than one frame, so it's done while the pointer is still arriving and opening
    /// itself only has to animate.
    @Published private(set) var isPrimed = false
    /// Follows your fingers and the pointer, frame by frame.
    let motion = IslandMotion()
    var pull: CGFloat { get { motion.pull } set { motion.pull = newValue } }
    var lean: CGFloat { get { motion.lean } set { motion.lean = newValue } }
    var approach: CGFloat { get { motion.approach } set { motion.approach = newValue } }
    var isPressed: Bool { get { motion.isPressed } set { motion.isPressed = newValue } }
    /// -1...1 while a continuous swipe is between tabs; drives the sliding tab indicator.
    let tabSwipe = TabSwipe()
    var swipeProgress: Double {
        get { tabSwipe.progress }
        set {
            tabSwipe.progress = newValue
            let near = abs(newValue) < 0.5 ? nil : neighbour(newValue > 0 ? 1 : -1)
            if cursor.near != near { cursor.near = near }
        }
    }
    /// Kept open until you unpin it.
    @Published var isPinned = false
    /// Activities you've put away until they end (right-click → Hide).
    @Published private(set) var hiddenActivities: Set<String> = []
    let trail = PointerTrail()
    /// The display the island is on.
    var display: CGDirectDisplayID = 0
    func isOn(_ screen: NSScreen) -> Bool { screen.displayID == display }
    /// What the mouse wheel turns, and where it is.
    let wheelTargets = WheelTargets()
    /// The press on the closed island turned into a drag, so letting go isn't a click.
    var wasDragged = false
    let cursor = TabCursor()
    var tab: IslandTab {
        get { cursor.tab }
        set {
            if cursor.tab != newValue { cursor.tab = newValue }
            turnPage()
        }
    }
    /// The module you see. It's the tab you chose, except while you run along the row: then the marker and the name go
    /// with you, and the page follows once you rest. Building (and starting) everything you pass by froze the island.
    @Published private(set) var page: IslandTab = .home {
        didSet { if page != oldValue { UserDefaults.standard.set(page.rawValue, forKey: "lastTab") } }
    }
    private var pageWork: DispatchWorkItem?
    private var lastTabChange: TimeInterval = 0

    private func turnPage() {
        pageWork?.cancel()
        let now = ProcessInfo.processInfo.systemUptime, isPassing = now - lastTabChange < 0.32
        lastTabChange = now
        guard isOpen, isPassing else {
            arrive()
            return
        }
        if page != tab, !cursor.isPassing { cursor.isPassing = true }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(Self.pageSpring) { self?.arrive() }
        }
        pageWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func arrive() {
        if cursor.isPassing { cursor.isPassing = false }
        if page != tab { page = tab }
    }

    /// A quick, well-damped spring for tab changes so fast switching never piles up animations.
    private static var pageSpring: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.9)
    }
    /// The live activity you chose to keep in front (by key), when several are running.
    @Published var chosenActivity: String?
    /// True while files are being dragged over the island from another app (shows the drop zones).
    @Published var isFileDragActive = false {
        didSet {
            guard isFileDragActive != oldValue else { return }
            if isFileDragActive {
                let now = Self.dragged()
                ring.hold(now.urls, kind: now.kind, count: now.count)
            } else if !ring.isPicking { ring.letGo() }
        }
    }
    /// Copied things that wait for their ⌘V, one after the other.
    lazy var pasteQueue = PasteQueue { [weak self] in self?.clipboard.place($0) }
    /// Tells of changes on monitors that BetterDisplay controls.
    private var betterDisplay: BetterDisplayLink?
    /// The page with every module, over the tab you're on.
    @Published var showsAllModules = false
    /// The row at the top. A module that isn't in it stands at its end while it's open, like an app in the Dock.
    var rowTabs: [IslandTab] { let row = prefs.enabledTabs; return row.contains(tab) ? row : row + [tab] }
    let row = RowPlace()
    /// The formats around the notch while you hold files.
    let ring = RingModel()
    /// The island is as tall as the ring while that's shown.
    var showsRing: Bool { (tab == .shelf && isFileDragActive && prefs.dropRing) || (tab == .convert && ring.isPicking) }
    @Published var timerMode: TimerMode = .timer
    @Published var isDropTargeted = false
    @Published var isHovering = false {
        didSet {
            guard isHovering != oldValue else { return }
            if isHovering { prime() } else { scheduleUnprime() }
        }
    }
    /// Search has grown out of the island and stands in front of it.
    @Published var isCovered = false
    /// The open island makes way for Search: what's in it goes, and it takes on the size of what comes in its place.
    @Published var yieldsTo: CGSize?
    var isYielding: Bool { yieldsTo != nil }
    /// Search stands where the island is. Until it's gone, pointing there means Search.
    var isBehindSearch = false
    /// The pointer is on its way to the notch, a finger's breadth from it. What will be in the open island is built now, so
    /// that nothing is left to do when it opens.
    var isNear = false {
        didSet {
            guard isNear != oldValue else { return }
            if isNear { prime() } else if !isHovering { scheduleUnprime() }
        }
    }
    /// True while the pointer is in the menu bar beside a live activity: the activity tucks back
    /// into the notch so the menu bar items underneath can be seen and clicked.
    @Published var yieldsToMenuBar = false
    /// Direction of the last tab change, used for directional transitions.
    @Published private(set) var tabForward = true
    @Published var hasNotch = true
    @Published var notchSize = CGSize(width: 200, height: 32)
    /// While you pull a corner of the island: how big it is right now.
    @Published var liveSize: CGSize?
    /// The window with the video effects is open: you've gone there, or are on your way.
    enum EffectsHold { case off, waiting, there }
    var effectsHold = EffectsHold.off
    /// Widest the open island may get on this screen (set when the panel is positioned).
    @Published var maxOpenWidth: CGFloat = 1100
    @Published private(set) var peek: Peek?
    /// Opened with the keyboard shortcut: stays open until dismissed (shortcut again or a click elsewhere).
    @Published var keyboardHold = false

    let prefs = Preferences.shared
    let power = PowerManager()
    let media: MediaController
    let battery = BatteryMonitor()
    let timer = QuickTimer()
    let stopwatch = Stopwatch()
    let calendar: CalendarService
    let shelf = ShelfStore()
    let clipboard: ClipboardStore
    let audio = SystemAudio()
    let brightness = BrightnessController()
    let stats = SystemStats()
    let camera: CameraController
    let captures = CaptureStore()
    let keepAwake = KeepAwake()
    let shortcuts = ShortcutsService()
    let lyrics = LyricsService()
    let teleprompter = Teleprompter()
    let dictation: DictationService
    let weather: WeatherService
    let notes = NotesStore()
    let focusStats = FocusStats()
    let themes: ThemeStore
    let focus = FocusMonitor()
    let mic = MicMonitor()
    let screenCapture: ScreenCaptureService
    let downloads = DownloadMonitor()
    let browser = BrowserBridge()
    let live: LiveActivitiesService
    let notifications = NotificationMirror()
    let updater = Updater()
    let screenTime = ScreenTimeTracker()
    let bluetooth = BluetoothService()
    let codeHosting = CodeHostingService()
    let agents = AgentMonitor()
    let questions = AgentQuestions()
    private(set) lazy var apps = AppShelf(prefs: prefs)
    private(set) lazy var search = SearchPanel(model: self)
    let snapper = WindowSnapper()
    let audioTap = AudioTap()
    let notifier = Notifier()
    let mediaKeys = MediaKeyInterceptor()
    let quitKey = HoldToQuit()
    let terminal = QuickTerminal()
    let switches = SystemSwitches()
    let watch = SystemWatch()
    let posture = PostureWatch()
    private(set) lazy var breaks = BreakKeeper(mic: mic)
    private(set) lazy var jobs = JobCenter(agents: agents, downloads: downloads, battery: battery)
    /// Set while the desk display needs a forecast.
    var deskNeedsWeather = false
    var openDesk: (() -> Void)?
    func updateDeskHelpers() { updateBackgroundServices() }
    /// The desk display has gone and taken its feeds with it: whatever else shows them needs them back.
    func deskClosed() { updateVisibleServices(open: isOpen || isOpening, tab: page) }
    let mixer = AppMixer()
    let sounds = FocusSounds()
    let codeUsage = CodeUsageReader()
    let pacer = VoicePacer()
    let cameraWatch = CameraWatch()
    let cleaning = CleaningMode()
    private(set) lazy var sleepTimer = SleepTimer(audio: audio, media: media)
    private(set) lazy var assistant = Assistant(model: self)
    /// The player shows the whole song's words instead of its controls.
    @Published var showsFullLyrics = false
    /// (Only for songs that have timed words; others keep the normal player.)
    var isShowingAllLyrics: Bool {
        guard showsFullLyrics, media.current != nil, case .synced = lyrics.state else { return false }
        return true
    }
    let watchedFolder = FolderWatcher()
    /// Shake-to-summon file basket (created on first use).
    private(set) lazy var basket = BasketManager(model: self)
    /// Modules open in their own windows (they count as visible for services that only run on screen).
    @Published var moduleWindows: Set<IslandTab> = []

    /// Set by the app delegate so views can open the settings and teleprompter editor windows.
    var openSettingsHandler: (() -> Void)?
    var openTeleprompterEditorHandler: (() -> Void)?
    var openCameraWindowHandler: (() -> Void)?
    var openNotesHandler: (() -> Void)?
    var openModuleWindowHandler: ((IslandTab) -> Void)?

    private var peekWork: DispatchWorkItem?
    private var servicesWork: DispatchWorkItem?
    private var servicesOpen = false
    private var servicesTab: IslandTab?
    private var lowBatteryShown = false
    var cancellables = Set<AnyCancellable>()
    private var lastLiveKey = ""
    private var lastWeatherKey = ""
    private var lastHelpersKey = ""

    init() {
        let prefs = Preferences.shared
        media = MediaController(prefs: prefs)
        calendar = CalendarService(prefs: prefs)
        clipboard = ClipboardStore(prefs: prefs)
        dictation = DictationService(prefs: prefs)
        camera = CameraController(prefs: prefs)
        weather = WeatherService(prefs: prefs)
        themes = ThemeStore(prefs: prefs)
        screenCapture = ScreenCaptureService(prefs: prefs)
        live = LiveActivitiesService(prefs: prefs)
        // Start on the tab you last used (if enabled), otherwise the default tab.
        if prefs.rememberTab, let raw = UserDefaults.standard.string(forKey: "lastTab"),
           let last = IslandTab(rawValue: raw), prefs.isEnabled(last) {
            tab = last
        } else {
            tab = prefs.defaultTab
        }
        page = tab

        wireEvents()
        wireServices()
        wireHelpers()
        wireConverter()

        // Calendar access is asked for from the Agenda module's own button, not with a prompt at launch.
    }

    // MARK: - Event wiring

    private func wireEvents() {
        battery.onPluggedIn = { [weak self] level in
            guard let self, self.prefs.chargingAlert else { return }
            self.lowBatteryShown = false
            self.showPeek(.charging(level), for: 3)
        }
        timer.onFinish = { [weak self] name in
            guard let self else { return }
            NSSound(named: self.prefs.timerSound)?.play()
            self.finishedTimer = name
            self.showPeek(.timerDone, for: 8)
            self.notifier.post(.timers, title: name.isEmpty ? "Timer done" : name, body: "Your timer has finished.", prefs: self.prefs)
        }
        timer.onPhaseChange = { [weak self] kind in
            guard let self else { return }
            NSSound(named: self.prefs.timerSound)?.play()
            self.showPeek(.pomodoro(kind.isBreak ? "Break time" : "Focus"), for: 5)
            self.notifier.post(.timers, title: kind.isBreak ? "Break time" : "Back to focus",
                               body: kind.isBreak ? "Nice work — take a short break." : "Your next focus session has started.",
                               prefs: self.prefs)
        }
        calendar.onEventSoon = { [weak self] event, minutes in
            guard let self, self.prefs.calendarAlerts else { return }
            self.showPeek(.event(title: event.title, minutes: minutes), for: 7)
            self.notifier.post(.calendar, title: event.title, body: "Starts in \(minutes) min", prefs: self.prefs)
        }
        audio.onVolumeChange = { [weak self] volume, muted in
            guard let self, self.prefs.hudVolume, !self.sleepTimer.isFading else { return }
            self.showPeek(.volume(volume, muted: muted), for: 1.6)
        }
        audio.onOutputChange = { [weak self] name, symbol in
            guard let self, self.prefs.hudDevices else { return }
            self.deviceBattery = ""
            self.showPeek(.device(name: name, symbol: symbol), for: 4)
            // AirPods / Beats: follow up with battery levels once System Information reports them.
            if self.prefs.airpodsBattery && (symbol.contains("airpods") || symbol.contains("beats")) {
                AirPodsBattery.read(deviceName: name) { [weak self] text in
                    guard let self, let text, self.peek?.key == "device" else { return }
                    self.deviceBattery = text
                    // Beside the notch there's only room for one of the two.
                    self.showPeek(.device(name: self.prefs.alertCards ? name : text, symbol: symbol), for: 4.5)
                }
            }
        }
        audio.onHeadphonesGone = { [weak self] name in
            guard let self, self.prefs.pauseOnUnplug, self.media.isPlaying || self.media.players.contains(where: \.isPlaying) else { return false }
            self.media.pauseAll()
            self.notify(Notice(id: "unplugged", symbol: "headphones", color: .cyan, title: "Paused", detail: "\(name) disconnected",
                               choices: [.init(title: "Play Here", isMain: true)]), for: 7) { [weak self] pressed in
                if pressed == 0 { self?.media.setPlaying(true) } else { self?.open(tab: .home) }
            }
            return true
        }
        screenTime.onLimit = { [weak self] id, name, minutes in
            guard let self, !self.prefs.incognito else { return }
            self.notify(Notice(id: "limit-" + id, symbol: "hourglass.bottomhalf.filled", color: .orange, title: "Time’s Up for \(name)",
                               detail: "\(ScreenTimeTracker.words(minutes)) today",
                               choices: [.init(title: "Quit"), .init(title: "+15 min", isMain: true)], isCautious: true), for: 20) { [weak self] pressed in
                switch pressed {
                case 1: self?.screenTime.allow(15, more: id)
                case 0: NSRunningApplication.runningApplications(withBundleIdentifier: id).forEach { $0.terminate() }
                default: self?.open(tab: .screenTime)
                }
            }
            NSSound(named: "Submarine")?.play()
        }
        watchedFolder.onNewFiles = { [weak self] urls in
            guard let self else { return }
            self.shelf.add(urls)
            self.showPeek(.info(symbol: "tray.and.arrow.down.fill",
                                text: urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) new files on the shelf"), for: 2.5)
        }
        mediaKeys.handler = { [weak self] key, fine in
            self?.handleMediaKey(key, fine: fine) ?? false
        }
        wireApps()
        quitKey.show = { [weak self] hint, seconds in
            guard let self else { return }
            if hint.phase == .quitting, self.prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
            self.showPeek(.quitting(hint), for: seconds)
        }
        betterDisplay = BetterDisplayLink { [weak self] isVolume, level, isMuted in
            guard let self, isVolume ? self.prefs.hudVolume : self.prefs.hudBrightness else { return }
            self.showPeek(isVolume ? .volume(level, muted: isMuted) : .brightness(level), for: 1.6)
        }
        brightness.onChange = { [weak self] value in
            guard let self, self.prefs.hudBrightness else { return }
            self.showPeek(.brightness(value), for: 1.6)
        }
        media.onTrouble = { [weak self] trouble in
            guard let self, !self.isOpen else { return }
            switch trouble {
            case .refused(let source): self.showPeek(.info(symbol: "hand.raised.fill", text: "Allow control of \(source.appName)"), for: 4)
            case .silent(let name, _): self.showPeek(.info(symbol: "exclamationmark.triangle.fill", text: "\(name.isEmpty ? "Player" : name) didn’t answer"), for: 3)
            }
        }
        media.onTrackChange = { [weak self] title, artist in
            guard let self, self.prefs.trackChangeAlert, self.prefs.mediaActivity, !self.isOpen, !self.prefs.incognito else { return }
            if let peek = self.peek, peek.key != "track" { return }
            self.showPeek(.track(title: title, artist: artist), for: 3.5)
        }
        shortcuts.onFinish = { [weak self] name, ok in
            self?.showPeek(.shortcut(name: name, ok: ok), for: 2.5)
        }
        camera.onCaptured = { [weak self] url, isVideo in
            guard let self else { return }
            self.captures.add(url, isVideo: isVideo)
            self.lastCapture = Capture(url: url, isVideo: isVideo, isScreen: false)
            self.showPeek(.captured(video: isVideo), for: 5)
        }
        timer.onFocusCompleted = { [weak self] minutes in
            self?.focusStats.record(minutes: minutes)
        }
        screenCapture.onCaptured = { [weak self] url, isVideo in
            guard let self else { return }
            self.captures.add(url, isVideo: isVideo)
            if self.prefs.captureToShelf && self.prefs.isEnabled(.shelf) { self.shelf.add([url]) }
            self.lastCapture = Capture(url: url, isVideo: isVideo, isScreen: true)
            // (With the picture open in front of you, nobody has to tell you that there is one.)
            if self.prefs.captureOpenAfter, FileKind(url) == .photo { return }
            self.showPeek(.captured(video: isVideo), for: 6)
        }
        screenCapture.onCode = { [weak self] code in
            self?.notify(Notice(id: "code", symbol: "qrcode", color: .cyan, title: code.title, detail: code.detail,
                                choices: code.link == nil ? [] : [.init(title: "Open", isMain: true)]), for: code.link == nil ? 5 : 12) { pressed in
                if pressed == 0, let link = code.link { Front.open(link) }
            }
        }
        screenCapture.onMessage = { [weak self] symbol, text in
            self?.showPeek(.info(symbol: symbol, text: text), for: text.hasPrefix("Recording in") ? 1.1 : 2.2)
        }
        downloads.onFinished = { [weak self] url in
            guard let self else { return }
            if self.prefs.downloadsToShelf { self.shelf.add([url]) }
            self.lastDownload = url
            self.showPeek(.downloaded(name: url.lastPathComponent), for: 5)
            self.notifier.post(.downloads, title: "Download finished", body: url.lastPathComponent, prefs: self.prefs)
        }
        live.onScoreChange = { [weak self] text in
            self?.showPeek(.score(text), for: 6)
        }
        focus.onChange = { [weak self] on, name in
            guard let self, self.prefs.focusAlerts else { return }
            self.showPeek(.focus(on: on, name: name), for: 3)
        }
        notifications.onNotification = { [weak self] banner in
            self?.show(banner)
        }
        browser.onJob = { [weak self] in self?.jobs.handle($0) }
        browser.onAgentEvent = { [weak self] json in
            guard let self, self.prefs.aiCodingEnabled || AgentTool.anyAdded else { return }
            self.agents.handle(json)
            // It got on with things, so whatever it was asking has been settled.
            if let id = json["session_id"] as? String, let event = json["hook_event_name"] as? String,
               ["UserPromptSubmit", "Stop", "SessionEnd"].contains(event) { self.questions.leave(session: id) }
        }
        browser.onAgentQuestion = { [weak self] id, json, reply in
            // Nobody would see it here: straight to the terminal.
            guard let self, self.prefs.islandEnabled, self.isVisible || self.prefs.alertCards, !self.power.isScreenAsleep else { return reply(nil) }
            self.questions.ask(id, json, reply: reply)
        }
        browser.onAgentQuestionGone = { [weak self] id in self?.questions.forget(id) }
        questions.onQuestion = { [weak self] in self?.show($0) }
        questions.onGone = { [weak self] in self?.retract("ask-" + $0.id) }
        agents.onEvent = { [weak self] project, state, _ in
            guard let self, self.prefs.aiCodingAlerts, state != .working else { return }
            // The question itself is on show already.
            if state == .needsInput, self.questions.open.contains(where: { $0.project == project }) { return }
            self.showPeek(.agent(project: project, needsInput: state == .needsInput), for: state == .needsInput ? 8 : 4)
            if state == .needsInput { NSSound(named: "Tink")?.play() }
            self.notifier.post(.agent, title: state == .needsInput ? "Claude needs you" : "Claude finished",
                               body: project, prefs: self.prefs)
        }
        codeHosting.onNewReview = { [weak self] title in
            guard let self else { return }
            self.showPeek(.review(title), for: 5)
            self.notifier.post(.reviews, title: "Review requested", body: title, prefs: self.prefs)
        }
        media.browser = browser
        browser.onState = { [weak self] state in
            guard let self else { return }
            self.media.updateBrowser(self.prefs.browserMedia ? state : nil)
        }
        dictation.onFinished = { [weak self] text in
            guard let self, self.prefs.dictationAutoCopy else { return }
            self.clipboard.copyText(text)
            self.showPeek(.copied, for: 2)
        }

        battery.$level
            .combineLatest(battery.$isPluggedIn)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level, plugged in
                self?.checkLowBattery(level: level, plugged: plugged)
                self?.checkCharged(level: level, plugged: plugged)
            }
            .store(in: &cancellables)

        // Re-publish child changes so geometry and accent stay in sync.
        let children: [ObservableObjectPublisher] = [
            media.objectWillChange, timer.objectWillChange, battery.objectWillChange,
            calendar.objectWillChange, shelf.objectWillChange, prefs.objectWillChange,
            power.objectWillChange, stopwatch.objectWillChange,
            camera.objectWillChange, weather.objectWillChange,
            notes.objectWillChange, focus.objectWillChange, mic.objectWillChange, screenCapture.objectWillChange,
            downloads.objectWillChange, live.objectWillChange, focusStats.objectWillChange,
            agents.objectWillChange, snapper.objectWillChange, screenTime.objectWillChange,
            keepAwake.objectWillChange, lyrics.objectWillChange
        ]
        for publisher in children {
            publisher.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        }
        // Dictation publishes its mic level many times a second; only starting/stopping matters to the
        // island as a whole (the level dots and the Actions tab observe the service directly).
        dictation.$isRecording.removeDuplicates().dropFirst()
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        // Reduce Transparency, Reduce Motion and Increase Contrast take effect the moment they're changed.
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    /// Starts and stops services so that only what's on screen (or switched on) uses power.
    private func wireServices() {
        Publishers.CombineLatest3($isOpen, $page, $moduleWindows)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Where things stand now, not at each step on the way: choosing the Teleprompter and opening
                // are two changes, and acting on the first alone paused the script that was about to play.
                guard let self else { return }
                let open = self.isOpen || self.isOpening
                self.servicesWork?.cancel()
                guard open, !self.servicesOpen || self.servicesTab != self.page else { return self.startServices() }
                // Opening, or from one module to another: what a module reads (events, sensors, folders) comes once it's in
                // place. In the middle of the movement it cost frames. The camera takes a moment anyway, so it's off at once.
                self.camera.setDemand("island", self.page == .mirror)
                let work = DispatchWorkItem { [weak self] in self?.startServices() }
                self.servicesWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
            }
            .store(in: &cancellables)

        prefs.objectWillChange.merge(with: power.objectWillChange)
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateBackgroundServices() }
            .store(in: &cancellables)

        updateBackgroundServices()

        // The music visualizer listens to the real sound only while it's on screen and music plays.
        // (Throttled rather than debounced, so a steady stream of updates can't starve it.)
        objectWillChange
            .throttle(for: .milliseconds(300), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] _ in
                self?.updateAudioTap()
                self?.loadClosedLyrics()
                self?.noticeNewActivities()
            }
            .store(in: &cancellables)
    }

    // MARK: - Helpers (10.0)

    /// What the timer that just ended was for.
    private(set) var finishedTimer = ""
    /// Drives connected lately. Each card looks up its own, so Eject never means another one.
    private(set) var drives: [SystemWatch.Drive] = []
    func drive(named name: String) -> SystemWatch.Drive? { drives.last { $0.name == name } }
    func remember(_ drive: SystemWatch.Drive) { drives = Array((drives + [drive]).suffix(6)) }

    /// Something was just allowed in System Settings, or withdrawn: what waits for it starts now, without a relaunch.
    private func permissionChanged(_ permission: Permission) {
        switch permission {
        case .accessibility:
            // A tap on the keyboard whose permission is gone holds up every key.
            if !OtherApps.areAllowed {
                mediaKeys.stop()
                quitKey.stop()
                notifications.stop()
            }
            updateBackgroundServices()
            if OtherApps.needRestart, !screenCapture.isRecording, !camera.isRecording {
                showPeek(.info(symbol: "checkmark.circle.fill", text: "Allowed. Starting again…"), for: 5)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { PermissionCenter.relaunch() }
                return
            }
        case .calendars, .reminders: calendar.reload()
        case .camera: camera.permissionChanged()
        case .automation: media.refreshAll()
        case .fullDisk:
            focus.stop()
            updateBackgroundServices()
        case .location: if prefs.weatherEnabled { weather.refresh() }
        case .notifications: notifier.refreshStatus()
        case .screenRecording, .systemAudio:
            audioTap.resetAvailability()
            updateAudioTap()
        case .microphone, .speech: dictation.clear()
        case .bluetooth:
            switches.refresh()
            bluetooth.refresh()
        }
        if PermissionCenter.shared.isAllowed(permission), PermissionCenter.shared.asked.contains(permission) {
            // (Its name in macOS 27 is longer than the island.)
            showPeek(.info(symbol: "checkmark.circle.fill", text: permission == .accessibility ? "Allowed" : "\(permission.title) allowed"), for: 2.2)
        }
    }

    func sendToAppleNotes() {
        AppleNotes.add(notes.scratchpad) { [weak self] trouble in
            self?.showPeek(.info(symbol: trouble == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", text: trouble ?? "Sent to Notes"), for: trouble == nil ? 2 : 4)
        }
    }

    /// Runs the "Focus on" or "Focus off" shortcut you've picked; without one, opens Focus settings.
    func toggleFocus() {
        let name = focus.isOn == true ? prefs.focusOffShortcut : prefs.focusOnShortcut
        guard !name.isEmpty else { return SystemSettingsLink.openPane("com.apple.Focus-Settings.extension") }
        shortcuts.run(name)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.focus.read(announce: false) }
    }

    private func wireHelpers() {
        PermissionCenter.shared.changed.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.permissionChanged($0) }
            .store(in: &cancellables)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { Intelligence.check() }
        // Accessibility was just allowed (or withdrawn): start what was waiting for it, without a relaunch.
        DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.accessibility.api"))
            .debounce(for: .milliseconds(700), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateBackgroundServices() }
            .store(in: &cancellables)
        watch.onAccessoryLow = { [weak self] item in
            guard let self, self.prefs.accessoryAlerts else { return }
            self.showPeek(.accessoryLow(name: item.name, symbol: item.symbol, level: item.level), for: 6)
        }
        watch.onNetworkChange = { [weak self] online, name in
            self?.showPeek(.network(on: online, name: name), for: online ? 2 : 3.5)
        }
        watch.onDrive = { [weak self] in self?.connected($0) }
        watch.onBreakDue = { [weak self] in
            guard let self, !self.mic.isInUse else { return }
            self.showPeek(.takeBreak, for: 22)
        }
        weather.onRainSoon = { [weak self] minutes in
            guard let self, self.prefs.rainAlerts else { return }
            self.showPeek(.rain(minutes: minutes), for: 7)
        }
        // Focus: an app you've asked to keep away from is put back where it came from.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .sink { [weak self] app in
                guard let self, self.prefs.focusShield, case .focus = self.timer.kind, self.timer.isRunning, !self.timer.isPaused,
                      let id = app.bundleIdentifier, self.prefs.focusBlocked.contains(id) else { return }
                app.hide()
                self.showPeek(.info(symbol: "brain.head.profile", text: "Stay focused"), for: 2.6)
            }
            .store(in: &cancellables)
        for own in [dictation.$isRecording, assistant.ear.$isRecording, pacer.$isListening] {
            own.removeDuplicates().dropFirst().filter { !$0 }.sink { [weak self] _ in
                self?.ownMicEnded = Date()
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { self?.objectWillChange.send() }
            }
            .store(in: &cancellables)
        }
        // Starting and stopping matters to the island as a whole; the details are watched by their own views.
        let changes: [AnyPublisher<Void, Never>] = [
            assistant.$phase.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            sounds.$isOn.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            sleepTimer.$endsAt.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            cameraWatch.$isInUse.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            pacer.$isListening.removeDuplicates().map { _ in () }.eraseToAnyPublisher(),
            // (The script's position changes with every bit of scrolling; the island only cares whether it's running.)
            teleprompter.$isPlaying.removeDuplicates().map { _ in () }.eraseToAnyPublisher()
        ]
        for change in changes {
            change.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        }
    }

    /// When NotchIsland last stopped listening. The microphone takes a moment to switch off after that, which
    /// shouldn't look like a call.
    private var ownMicEnded = Date.distantPast

    /// Another app is using the camera, so this is a video call.
    var isOnCamera: Bool { cameraWatch.isInUse && !camera.isRunning }

    func startFocus() {
        timer.startPomodoro(.init(focus: Double(prefs.pomodoroFocus), shortBreak: Double(prefs.pomodoroShortBreak),
                                  longBreak: Double(prefs.pomodoroLongBreak), rounds: prefs.pomodoroRounds))
    }

    func startCleaning() {
        close()
        // Locking the keyboard needs a permission. Ask first: the question would be hidden behind the black screen.
        guard WindowSnapper.hasPermission else {
            PermissionCenter.shared.ask(.accessibility)
            return showPeek(.info(symbol: "hand.raised.fill", text: "Needs your permission first"), for: 4)
        }
        cleaning.start()
    }

    /// Once each morning, when you first unlock the Mac: the weather and what's ahead.
    func greet() {
        let hour = Calendar.current.component(.hour, from: Date())
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        guard prefs.morningBrief, (5..<12).contains(hour), UserDefaults.standard.double(forKey: "morningShown") != today,
              weather.current != nil || !calendar.upcoming.isEmpty else { return }
        UserDefaults.standard.set(today, forKey: "morningShown")
        showPeek(.morning, for: 8)
    }

    private var lastActivityKeys: Set<String> = []

    /// When something new starts (a recording, a timer, an agent…), your earlier pick steps aside so the
    /// new activity can take the front according to your priority order — like on iPhone.
    private func noticeNewActivities() {
        // A hidden activity that has ended may show again next time.
        let running = Set(runningActivities.map(\.key))
        let stillHidden = hiddenActivities.intersection(running)
        if stillHidden != hiddenActivities { hiddenActivities = stillHidden }
        let keys = Set(activities.map(\.key))
        let started = keys.subtracting(lastActivityKeys).subtracting([CompactContent.media.key, CompactContent.otherMedia.key])
        if chosenActivity != nil, !started.isEmpty, !lastActivityKeys.isEmpty {
            withAnimation(islandSpring) { chosenActivity = nil }
        }
        if let chosen = chosenActivity, !keys.contains(chosen) { chosenActivity = nil }
        lastActivityKeys = keys
    }

    private func updateAudioTap() {
        let visualizerShowing = (!isOpen && (compact == .media || card?.key == "track")) || (isOpen && page == .home)
        let wanted = prefs.visualizerReactive && prefs.visualizer != .off && animateVisualizer
            && visualizerShowing && !power.isScreenAsleep && PermissionCenter.shared.isAllowed(.systemAudio)
        if wanted != audioTap.isActive { audioTap.setRunning(wanted) }
    }

    private func startServices() {
        servicesOpen = isOpen || isOpening
        servicesTab = page
        updateVisibleServices(open: servicesOpen, tab: page)
    }

    /// These only work while you look at them.
    private static let desks: [(IslandTab, (Bool) -> Void)] = [(.news, { NewsDesk.shared.setVisible($0) }), (.house, { HomeDesk.shared.setVisible($0) }), (.mail, { MailDesk.shared.setVisible($0) })]
    private var busyDesks = Set<IslandTab>()

    private func updateVisibleServices(open: Bool, tab: IslandTab) {
        var shown = moduleWindows
        if open { shown.insert(tab) }
        let visible: IslandTab? = open ? tab : nil
        media.setVisible(shown.contains(.home) || shown.contains(.dashboard))
        bluetooth.setVisible(shown.contains(.bluetooth))
        codeHosting.setActive(prefs.codeHostingEnabled && (prefs.isEnabled(.code) || shown.contains(.code)),
                              visible: shown.contains(.code))
        if shown.contains(.system) || shown.contains(.dashboard) {
            stats.start(interval: prefs.statsInterval)
            brightness.check(announce: false)
        } else {
            stats.stop()
        }
        camera.setDemand("island", visible == .mirror)
        if visible == .mirror || visible == .capture { captures.reload(photoFolder: prefs.photoFolderURL, videoFolder: prefs.videoFolderURL) }
        if visible == .actions { shortcuts.loadIfNeeded() }
        if shown.contains(.controls) {
            switches.refresh()
            brightness.check(announce: false)
        }
        if shown.contains(.code) { codeUsage.refresh() }
        if shown.contains(.clipboard) { Intelligence.check() }
        if shown.contains(.system) || shown.contains(.controls) { watch.readAccessories() }
        mixer.setVisible(shown.contains(.system))
        for (tab, show) in Self.desks where shown.contains(tab) != busyDesks.contains(tab) {
            if shown.contains(tab) { busyDesks.insert(tab) } else { busyDesks.remove(tab) }
            show(shown.contains(tab))
        }
        if shown.contains(.apps) || apps.isVisible { apps.isVisible = shown.contains(.apps) }
        if visible != .teleprompter && pacer.isListening { pacer.stop() }
        if !open {
            // Next time it opens on the player again, not in the middle of the words.
            if showsFullLyrics { showsFullLyrics = false }
            if assistant.phase == .answered { assistant.dismiss() }
        }
        // Keep your place: pause the teleprompter when it goes out of view.
        if visible != .teleprompter && teleprompter.isActive { teleprompter.pause() }
        if visible == .agenda { calendar.reload() }
        if visible == .shelf { shelf.pruneMissing() }
    }

    private func updateBackgroundServices() {
        let awake = !power.isScreenAsleep
        if prefs.isEnabled(.clipboard) && awake { clipboard.start() } else { clipboard.stop() }
        if prefs.hudBrightness && awake { brightness.startMonitoring() } else { brightness.stopMonitoring() }
        if prefs.downloadActivity && awake { downloads.start() } else { downloads.stop() }
        media.setSystemWide(prefs.systemMedia)
        watchedFolder.watch(prefs.isEnabled(.shelf) ? prefs.shelfWatchFolder : "")
        mediaKeys.wantsVolume = prefs.hudVolume
        mediaKeys.wantsBrightness = prefs.hudBrightness && brightness.isAvailable
        if prefs.replaceSystemHUD && (prefs.hudVolume || prefs.hudBrightness) { mediaKeys.start() } else { mediaKeys.stop() }
        quitKey.seconds = prefs.quitHoldTime
        quitKey.atOnce = Set(prefs.quitAtOnce)
        if prefs.holdToQuit { quitKey.start() } else { quitKey.stop() }
        if prefs.browserMedia || prefs.aiCodingEnabled || prefs.agentAnswers || AgentTool.anyAdded || NotchCommand.isInstalled { browser.start() } else { browser.stop() }
        // Incognito pauses anything that records what you do.
        if prefs.screenTimeEnabled && !prefs.incognito { screenTime.start() } else { screenTime.stop() }
        if prefs.notificationMirror && awake { notifications.start() } else { notifications.stop() }
        if prefs.focusAlerts && awake { focus.start() } else { focus.stop() }
        watch.watchNetwork(prefs.networkAlerts && awake)
        watch.onDesktop = prefs.desktopAlerts ? { [weak self] index, count in
            guard let self, count > 1, !self.isOpen else { return }
            self.showPeek(.desktop(index: index, count: count), for: 1.1)
        } : nil
        let helpers = "\(prefs.accessoryAlerts && awake)"
        if helpers != lastHelpersKey {
            lastHelpersKey = helpers
            watch.watchAccessories(prefs.accessoryAlerts && awake)
        }

        let wantsWeather = prefs.weatherEnabled && (prefs.isEnabled(.world) || prefs.weatherInNotch || prefs.weatherInHeader || prefs.rainAlerts || deskNeedsWeather)
        weather.setActive(wantsWeather && awake)
        let weatherKey = "\(prefs.weatherEnabled)|\(prefs.weatherUseLocation)|\(prefs.weatherCity)|\(prefs.weatherUnit.rawValue)"
        if weatherKey != lastWeatherKey {
            if !lastWeatherKey.isEmpty && wantsWeather { weather.refresh() }
            lastWeatherKey = weatherKey
        }

        // Only restart live activities when their own settings change (not on every preference tweak).
        let liveKey = "\(prefs.sportsEnabled)|\(prefs.sportsLeague.rawValue)|\(prefs.sportsTeam)|\(prefs.flightNumber)|\(awake)"
        if liveKey != lastLiveKey {
            lastLiveKey = liveKey
            if awake { live.restart() }
        }
    }

    // MARK: - Media keys (replacing the macOS volume/brightness popup)

    /// One step is 1/16 like macOS; ⌥⇧ gives quarter steps.
    private func handleMediaKey(_ key: MediaKeyInterceptor.Key, fine: Bool) -> Bool {
        let step: Float = fine ? 1 / 64 : 1 / 16
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard audio.canSetVolume else { return false }   // let macOS handle e.g. HDMI monitors
            if key == .mute {
                audio.toggleMute()
            } else {
                let current = audio.volume
                let next = (current + (key == .volumeUp ? step : -step) * 1.0001)
                let snapped = (next / step).rounded() * step
                audio.setVolume(min(max(snapped, 0), 1))
                if snapped <= 0 && !audio.isMuted { audio.toggleMute() }
            }
            // Holding the key at 0 % or 100 % doesn't change anything, so show the HUD anyway.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                self.showPeek(.volume(self.audio.volume, muted: self.audio.isMuted), for: 1.6)
            }
            return true
        case .brightnessUp, .brightnessDown:
            guard brightness.isAvailable else { return false }
            let next = brightness.brightness + (key == .brightnessUp ? step : -step)
            brightness.set((next / step).rounded() * step)
            showPeek(.brightness(brightness.brightness), for: 1.6)
            return true
        }
    }

    // MARK: - Open / close

    private var isOpening = false
    private var unprimeWork: DispatchWorkItem?

    /// Builds the open content out of sight (the pointer has reached the notch and is likely to open it).
    func prime() {
        unprimeWork?.cancel()
        unprimeWork = nil
        if !isPrimed && prefs.islandEnabled { isPrimed = true }
    }

    /// Builds the open island once for nothing, so that the first time you open it is as quick as the rest.
    func rehearse() {
        prime()
        scheduleUnprime()
    }

    /// Lets the hidden content go once it's clear nobody is about to need it.
    private func scheduleUnprime() {
        unprimeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isOpen, !self.isOpening, !self.isHovering, !self.isNear else { return }
            self.isPrimed = false
        }
        unprimeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Typed to be translated. (Otherwise it's what you've copied.)
    @Published var toTranslate = ""

    func translate(_ text: String, to language: String? = nil) {
        if let language, prefs.translateTarget != language { prefs.translateTarget = language }
        toTranslate = text
        open(tab: .translate)
        keyboardHold = true
    }

    func open(tab: IslandTab? = nil) {
        guard prefs.islandEnabled else { return }
        if isBehindSearch { search.hide() }
        var target = self.tab
        if let tab {
            target = tab
        } else if !isOpen, !prefs.rememberTab {
            target = prefs.defaultTab
        }
        // (Asked for by name, a tab opens even when it's not in the row.)
        if tab == nil, !prefs.isEnabled(target) { target = .home }
        if isOpen {
            select(target)
            return
        }
        let ready = isPrimed && target == self.tab
        if target != self.tab {
            // Nobody can see the change, so don't animate it underneath the opening.
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) { self.tab = target }
        }
        guard !isOpening else { return }
        if ready {
            finishOpening()
        } else {
            // Opened without warning (a shortcut, a click on an alert): build first, animate a frame later.
            isOpening = true
            prime()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                guard let self, self.isOpening else { return }
                self.finishOpening()
            }
        }
    }

    /// True while the album art travels between the closed island and the player.
    @Published private(set) var artworkInFlight = false
    private var landing: DispatchWorkItem?

    /// Lets the album art fly across instead of fading out in one place and in at another.
    private func flyArtwork(for seconds: TimeInterval) {
        guard tab == .home, !assistant.isBusy, prefs.compactArtwork, media.current != nil, peek == nil, primaryActivity == .media,
              !yieldsToMenuBar, !reduceEffects, !(prefs.artworkSpin && animateVisualizer),
              !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        artworkInFlight = true
        landing?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.artworkInFlight = false }
        landing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func landArtwork() {
        landing?.cancel()
        if artworkInFlight { artworkInFlight = false }
    }

    private func finishOpening() {
        isOpening = false
        unprimeWork?.cancel()
        isPressed = false
        pull = 0
        if lean != 0 { lean = 0 }
        flyArtwork(for: 0.75)
        isOpen = true
        if prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    func close() {
        keyboardHold = false
        effectsHold = .off
        if isPinned { isPinned = false }
        if isOpening {
            isOpening = false
            scheduleUnprime()
        }
        // Closing it is also how you say "never mind".
        if assistant.isBusy { assistant.dismiss() }
        if ring.isPicking { ring.letGo() }
        guard isOpen else { return }
        HoverPeek.shared.hovering(nil)
        isOpen = false
        if showsAllModules { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in if self?.isOpen == false { self?.showsAllModules = false } } }
        pull = 0
        scheduleUnprime()
        // Whatever the open island was showing has been seen; don't replay it as a card on the way out.
        if peek != nil { dismissPeek() }
        flyArtwork(for: 0.5)
    }

    private var capsLockOn = NSEvent.modifierFlags.contains(.capsLock)

    /// Shows "Caps Lock On/Off" in the notch when it changes.
    func checkCapsLock() {
        let on = NSEvent.modifierFlags.contains(.capsLock)
        guard on != capsLockOn else { return }
        capsLockOn = on
        guard prefs.hudCapsLock else { return }
        showPeek(.info(symbol: on ? "capslock.fill" : "capslock", text: on ? "Caps Lock On" : "Caps Lock Off"), for: 1.6)
    }

    /// The alert to show at the top of the open island (unless the tab you're on already shows it).
    var openToast: Peek? {
        guard isOpen, let peek else { return nil }
        switch peek {
        case .volume: return tab == .home || tab == .system ? nil : peek
        case .brightness: return tab == .system ? nil : peek
        case .track: return tab == .home ? nil : peek
        case .shelfAdded: return tab == .shelf ? nil : peek
        case .captured: return tab == .mirror ? nil : peek
        case .pomodoro: return tab == .timer && timerMode == .timer ? nil : peek
        default: return peek
        }
    }

    /// The global shortcut: opens (and holds open) or closes the island, optionally on a given tab.
    func toggleFromKeyboard(tab target: IslandTab? = nil) {
        guard prefs.islandEnabled else { return }
        if isOpen && (target == nil || target == tab) {
            close()
            return
        }
        open(tab: target)
        keyboardHold = true
    }

    /// Clicking a mirrored notification opens it in its app.
    func activateNotification() {
        if case .notification(let title, let body) = peek, let banner = banner(title: title, body: body) { notifications.activate(banner) }
        dismissPeek()
    }

    /// A window of its own comes once the island is back in the notch, or Search. Building one takes a moment, and in the middle of
    /// closing you'd see that moment.
    private func afterClosing(_ open: @escaping () -> Void) {
        let isClosing = isOpen || isCovered
        close()
        guard isClosing else { return open() }
        MainLoop.perform(after: 0.34 / max(prefs.animationSpeed, 0.7), open)
    }

    /// Opens a module in its own window (right-click a tab, or the notch).
    func openModuleWindow(_ tab: IslandTab) {
        if tab == .mirror { return openCameraWindow() }
        afterClosing { [weak self] in self?.openModuleWindowHandler?(tab) }
    }

    func openNotes() { afterClosing { [weak self] in self?.openNotesHandler?() } }

    /// Selects a tab, remembering the direction for the transition.
    func select(_ newTab: IslandTab) {
        if showsAllModules { showsAllModules = false }
        guard newTab != tab else { return }
        if assistant.isBusy { assistant.dismiss() }
        // Direction follows the order you see in the tab bar (which you can rearrange).
        let all = prefs.enabledTabs.contains(tab) ? prefs.enabledTabs : IslandTab.allCases
        tabForward = (all.firstIndex(of: newTab) ?? 0) > (all.firstIndex(of: tab) ?? 0)
        landArtwork()
        withAnimation(Self.pageSpring) { tab = newTab }
        if prefs.tabHaptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// The tab on that side. (The row ends, unless it goes round.)
    func neighbour(_ offset: Int) -> IslandTab? {
        let tabs = rowTabs
        guard tabs.count > 1, let index = tabs.firstIndex(of: tab) else { return nil }
        let next = index + offset
        if prefs.wrapTabs { return tabs[(next % tabs.count + tabs.count) % tabs.count] }
        return tabs.indices.contains(next) ? tabs[next] : nil
    }

    /// Moves to the next/previous enabled tab (used by trackpad swipes). Returns false at the ends.
    @discardableResult
    func switchTab(by offset: Int) -> Bool {
        guard let next = neighbour(offset) else { return false }
        select(next)
        return true
    }

    /// Settings, on the page you need.
    func openSettings(at page: SettingsPane) {
        SettingsDoor.shared.pane = page
        openSettings()
    }

    func openSettings() { afterClosing { [weak self] in self?.openSettingsHandler?() } }

    /// Opens the large floating camera window.
    func openCameraWindow() {
        // (So that the camera doesn't go off and on again in between.)
        camera.setDemand("window", true)
        afterClosing { [weak self] in self?.openCameraWindowHandler?() }
    }

    func openTeleprompterEditor() {
        teleprompter.pause()
        afterClosing { [weak self] in self?.openTeleprompterEditorHandler?() }
    }

    /// Shows the current script in the island and starts reading (used by the editor window).
    func playTeleprompterInNotch() {
        teleprompter.reset()
        // Start first (the countdown counts as playing), so the island stays open even though
        // the pointer is over the editor window rather than the notch.
        teleprompter.play(speed: prefs.tpSpeed, countdown: max(prefs.tpCountdown, 1))
        open(tab: .teleprompter)
    }

    // MARK: - Alerts

    /// Alerts take turns. When a few arrive together (you plug in, your AirPods connect, a message lands)
    /// each one is shown for long enough to read instead of being cut off by the next. Quick feedback such
    /// as the volume always shows at once, and an alert it interrupts comes back afterwards.
    private struct Alert {
        let peek: Peek
        let seconds: TimeInterval
        let queued = Date()
    }

    private var waiting: [Alert] = []
    private var peekShownAt = Date.distantPast
    private var peekUntil = Date.distantPast

    func showPeek(_ new: Peek, for seconds: TimeInterval) {
        guard !power.isScreenAsleep else { return }
        if let current = peek, current.key != new.key {
            let left = peekUntil.timeIntervalSinceNow
            // ("Reading…" holds on for as long as it may take. What comes of it doesn't wait for that.)
            var isWorking = false
            if case .info = current, left > 4 { isWorking = true }
            if new.isCard && left > 0.25 && !isWorking {
                waiting.removeAll { $0.peek.key == new.key }
                waiting.append(Alert(peek: new, seconds: seconds))
                if waiting.count > 4 { waiting.removeFirst() }
                // Make room soon, but not before the current one could be read.
                if current.isCard {
                    let readable = peekShownAt.addingTimeInterval(2.6).timeIntervalSinceNow
                    // One that's waiting for an answer comes back afterwards.
                    if case .notice(let notice) = current, !notice.choices.isEmpty { waiting.append(Alert(peek: current, seconds: max(left, 4))) }
                    endPeek(after: min(max(readable, 0.05), left), holds: 12)
                }
                return
            }
            if !new.isCard && current.isImportant && left > 0.8 {
                waiting.insert(Alert(peek: current, seconds: max(left, 2)), at: 0)
            }
        }
        present(new, for: seconds)
    }

    private func present(_ new: Peek, for seconds: TimeInterval) {
        if peek?.key != new.key { peekShownAt = Date() }
        if let level = new.level, let before = peek?.level, before == level, peek?.key == new.key, level <= 0.001 || level >= 0.999 {
            hudBump += 1
        }
        peek = new
        endPeek(after: seconds, holds: 12)
    }

    /// What Claude Code wants to do, with Allow and Deny.
    private func show(_ question: AgentQuestions.Question) {
        let read = !question.isShownInFull
        notify(Notice(id: "ask-" + question.id, symbol: "sparkles", color: Color(red: 0.93, green: 0.55, blue: 0.4), title: "\(question.title) in \(question.project)?",
                      detail: question.what, isCode: question.isCode,
                      choices: [.init(title: "Deny"), .init(title: read ? "Read It" : "Allow", isMain: true)], isCautious: true),
               for: AgentQuestions.patience) { [weak self] pressed in
            guard let self else { return }
            switch pressed {
            case 0: self.answer(question, .deny)
            case 1 where !read: self.answer(question, .allow)
            default: self.answer(question, .leave)
            }
        }
        if prefs.aiCodingAlerts { NSSound(named: "Tink")?.play() }
    }

    /// Your answer, from the card or the Code tab. Leaving it takes you to the terminal, where it's still being asked.
    func answer(_ question: AgentQuestions.Question, _ answer: AgentQuestions.Answer) {
        questions.answer(question.id, answer)
        if answer == .leave { agents.openTerminal() } else { agents.carryOn(question.session) }
    }

    // MARK: - Alerts with buttons

    private var noticeActions: [String: (Int?) -> Void] = [:]

    /// Shows an alert with its own words. `act` is given the number of the button that was pressed, or nil for a click on
    /// the card itself.
    func notify(_ notice: Notice, for seconds: TimeInterval, act: ((Int?) -> Void)? = nil) {
        noticeActions[notice.id] = act
        showPeek(.notice(notice), for: seconds)
    }

    func choose(_ index: Int?, in notice: Notice) {
        if notice.isCautious, Date().timeIntervalSince(peekShownAt) < 0.8 { return }
        let act = noticeActions[notice.id]
        retract(notice.id)
        act?(index)
    }

    /// Takes such an alert away again, on show or still waiting for its turn.
    func retract(_ id: String) {
        noticeActions[id] = nil
        waiting.removeAll { $0.peek.key == "notice-" + id }
        if peek?.key == "notice-" + id { dismissPeek() }
    }

    /// Goes up when a volume or brightness key is pressed with the level already at its limit, so the
    /// bar can nudge against the end instead of doing nothing.
    @Published private(set) var hudBump = 0

    /// A card stays while the pointer is on it, so there's time to read it or press its button
    /// (but not forever, in case the pointer was simply left there).
    private func endPeek(after seconds: TimeInterval, holds: Int) {
        peekWork?.cancel()
        peekUntil = Date().addingTimeInterval(seconds)
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.card != nil && self.isHovering && holds > 0 {
                self.endPeek(after: 1, holds: holds - 1)
            } else {
                self.dismissPeek()
            }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// Flicked up: not now. A question goes back to where it was asked.
    func flickAway() {
        if case .notice(let notice) = peek {
            if let question = questions.open.first(where: { "ask-" + $0.id == notice.id }) { return questions.answer(question.id, .leave) }
            return retract(notice.id)
        }
        dismissPeek()
    }

    /// Ends the current alert and moves on to the next one waiting, if it's still news.
    func dismissPeek() {
        peekWork?.cancel()
        while !waiting.isEmpty {
            let next = waiting.removeFirst()
            guard Date().timeIntervalSince(next.queued) < (next.peek.isImportant ? 60 : 15) else { continue }
            present(next.peek, for: next.seconds)
            return
        }
        peek = nil
    }

    // MARK: - Alert cards

    /// Battery levels of the device that just connected, e.g. "L 80% · R 75% · Case 60%".
    @Published private(set) var deviceBattery = ""
    private(set) var lastDownload: URL?
    /// The last few banners. Each card finds its own here, so its buttons always act on the message it shows.
    private var banners: [NotificationMirror.Banner] = []

    func banner(title: String, body: String) -> NotificationMirror.Banner? { banners.last { $0.title == title && $0.body == body } }

    private func show(_ banner: NotificationMirror.Banner) {
        banners.append(banner)
        if banners.count > 8 { banners.removeFirst() }
        let new = Peek.notification(title: banner.title, body: banner.body)
        // (Kept for later all the same, just not shown to everyone who's watching.)
        let box = Toolbox.shared, matters = box.s.people.contains { banner.title.localizedCaseInsensitiveContains($0) }
        if box.veil.isWatched || (!matters && !banner.isCall && banner.appID.map(box.s.mutedApps.contains) == true) { return }
        guard banner.isCall else { return showPeek(new, for: matters ? 15 : 5) }
        // Someone's ringing: that can't wait its turn, and it stays until it's answered or stops.
        if let current = peek, current.isImportant, current.key != new.key { waiting.insert(Alert(peek: current, seconds: 4), at: 0) }
        present(new, for: 30)
        followCall(banner, card: new)
    }

    private func followCall(_ banner: NotificationMirror.Banner, card: Peek, since: Date = Date()) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            // (Turning the volume down puts the card aside for a moment; it's still the same call.)
            guard let self, self.peek == card || self.waiting.contains(where: { $0.peek == card }) else { return }
            guard self.notifications.isShowing(banner), Date().timeIntervalSince(since) < 120 else {
                self.waiting.removeAll { $0.peek == card }
                if self.peek == card { self.dismissPeek() }
                return
            }
            // It rings for longer than a card usually stays.
            if self.peek == card, self.peekUntil.timeIntervalSinceNow < 4 { self.endPeek(after: 8, holds: 12) }
            self.followCall(banner, card: card, since: since)
        }
    }

    func perform(_ action: NotificationMirror.Action, on banner: NotificationMirror.Banner) {
        // Reply opens the banner's reply box, which keeps it on screen; then you say what to answer.
        notifications.perform(action)
        dismissPeek()
        guard action.isReply else { return }
        assistant.listen(prompt: "Say your reply to \(banner.title)") { [weak self] text in
            guard let self else { return }
            self.assistant.offer(.init(symbol: "arrowshape.turn.up.left.fill", color: .green, title: text, text: "To \(banner.title)", action: "Send"), for: 20) {
                self.notifications.sendReply(text, to: banner) { sent in
                    if sent { return self.showPeek(.info(symbol: "paperplane.fill", text: "Sent"), for: 1.8) }
                    // The banner has gone, or its app doesn't take replies this way.
                    self.clipboard.copyText(text)
                    if let id = banner.appID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                        NSWorkspace.shared.openApplication(at: url, configuration: .init())
                    }
                    self.showPeek(.info(symbol: "doc.on.clipboard.fill", text: "Copied: press ⌘V"), for: 3.5)
                }
            }
        }
    }

    struct Capture: Equatable {
        let url: URL
        let isVideo: Bool
        /// A screenshot or screen recording, rather than something from the camera.
        let isScreen: Bool
    }
    private(set) var lastCapture: Capture?

    /// The alert to show as a card under the notch, if it's that kind of alert.
    var card: Peek? {
        guard prefs.alertCards, !isOpen, !yieldsToMenuBar, let peek, peek.isCard else { return nil }
        return peek
    }

    var cardSize: CGSize {
        // A command has to be readable in full.
        if case .notice(let notice) = peek, notice.isCode {
            return CGSize(width: min(max(notchSize.width + 320, 540), maxOpenWidth), height: notchSize.height + 92)
        }
        // (One about an app goes on for a while, with two buttons at times: as wide from beginning to end. Long words need the room too.)
        if case .notice(let notice) = peek, notice.app != nil || notice.choices.count > 1 || notice.detail.count > 80 {
            return CGSize(width: min(max(notchSize.width + 230, 440), maxOpenWidth), height: notchSize.height + 76)
        }
        return CGSize(width: min(max(notchSize.width + 180, 384), maxOpenWidth), height: notchSize.height + 76)
    }

    /// Clicking a card takes you to what it's about.
    func activateCard(_ card: Peek) {
        if case .notice(let notice) = card { return choose(nil, in: notice) }
        dismissPeek()
        switch card {
        case .notification(let title, let body): if let banner = banner(title: title, body: body) { notifications.activate(banner) }
        case .downloaded:
            if let lastDownload { NSWorkspace.shared.activateFileViewerSelecting([lastDownload]) }
        case .captured:
            // (A screenshot can be drawn on at once, as with macOS's own little picture in the corner.)
            if let lastCapture { if lastCapture.isScreen, FileKind(lastCapture.url) == .photo { PhotoEditor.open(lastCapture.url, .marks) } else { Front.open(lastCapture.url) } }
        case .track: open(tab: .home)
        case .event: open(tab: .agenda)
        case .timerDone, .pomodoro: open(tab: .timer)
        case .charging, .lowBattery, .device, .accessoryLow: open(tab: .system)
        case .drive(let name): if let drive = drive(named: name) { Front.open(drive.url) }
        case .rain: open(tab: .world)
        case .morning: open(tab: .agenda)
        case .takeBreak: break
        case .agent, .review: open(tab: .code)
        default: open()
        }
    }

    // MARK: - Lyrics under the notch

    /// Synced lyrics to show under the closed notch, while music is the activity in front.
    var closedLyricLines: [LyricLine]? {
        guard prefs.closedLyrics, !isOpen, peek == nil, !yieldsToMenuBar, primaryActivity == .media, media.isPlaying,
              case .synced(let lines) = lyrics.state else { return nil }
        return lines
    }

    /// The song's name, when it's to stay there. Lyrics come first.
    var closedTitle: String? {
        guard prefs.closedTitle, closedLyricLines == nil, !isOpen, peek == nil, !yieldsToMenuBar, primaryActivity == .media, let track = media.current, track.isPlaying, !prefs.incognito else { return nil }
        return track.artist.isEmpty ? track.title : "\(track.title) — \(track.artist)"
    }
    /// There's a line of words under the closed notch.
    var showsClosedLine: Bool { closedLyricLines != nil || closedTitle != nil }

    private func loadClosedLyrics() {
        guard prefs.closedLyrics, prefs.mediaActivity, !prefs.incognito, media.isPlaying, !power.isScreenAsleep,
              let track = media.current else { return }
        lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
    }

    private func checkLowBattery(level: Int, plugged: Bool) {
        guard battery.hasBattery else { return }
        if plugged || level > prefs.lowBatteryThreshold {
            lowBatteryShown = false
            return
        }
        if prefs.lowBatteryAlert && !lowBatteryShown {
            lowBatteryShown = true
            showPeek(.lowBattery(level), for: 5)
            notifier.post(.battery, title: "Low battery", body: "\(level)% left — plug in soon.", prefs: prefs)
        }
    }

    /// It was below the limit on this charge.
    private var isFilling = false

    /// "Charged to 80%", once each time it's plugged in and only if it really got there on this charge.
    private func checkCharged(level: Int, plugged: Bool) {
        let limit = prefs.chargeAlert
        guard battery.hasBattery, plugged, limit > 0 else { return isFilling = false }
        if level < limit { return isFilling = true }
        guard isFilling else { return }
        isFilling = false
        notify(Notice(id: "charged", symbol: "battery.100percent.bolt", color: .green, title: level >= 100 ? "Fully Charged" : "Charged to \(level)%",
                      detail: level >= 100 ? "You can unplug it now" : "Unplugging now is good for the battery"), for: 7) { [weak self] _ in self?.open(tab: .system) }
        notifier.post(.battery, title: level >= 100 ? "Fully charged" : "Charged to \(level)%", body: "You can unplug your Mac.", prefs: prefs)
    }

    /// Files from the usual dialog. The open island would lie over the top of it, so it closes meanwhile. With something chosen,
    /// or pinned, it comes back to where you were.
    func filesFromDialog(_ button: String, _ message: String = "") -> [URL] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.message = message
        panel.prompt = button
        let (wasOpen, wasPinned, place) = (isOpen, isPinned, tab)
        close()
        let files = panel.isAnswered() ? panel.urls : []
        if wasOpen, wasPinned || !files.isEmpty {
            open(tab: place)
            isPinned = wasPinned
            keyboardHold = true
        }
        return files
    }

    func addToShelf() {
        let files = filesFromDialog("Keep Here")
        if !files.isEmpty { shelf.add(files) }
    }

    /// What you've copied in Finder. False if there are no files on the clipboard.
    func pasteToShelf() -> Bool {
        let files = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { shelf.add(files) }
        return !files.isEmpty
    }

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard prefs.isEnabled(.shelf) else { return false }
        return shelf.handleDrop(providers) { [weak self] count in
            guard let self, count > 0 else { return }
            if !self.isOpen { self.tab = .shelf }
            self.showPeek(.shelfAdded(count), for: 2.5)
        }
    }

    // MARK: - Geometry

    /// The live activities to show, most important first.
    var activities: [CompactContent] {
        let list = runningActivities.filter { !hiddenActivities.contains($0.key) }
        guard list.count > 1 else { return list }
        // Your priority order (Settings → Live Activities) decides which one leads.
        let order = prefs.activityPriority
        func rank(_ a: CompactContent) -> Int {
            order.firstIndex(of: a.key) ?? (100 + (CompactContent.rankable.firstIndex(of: a) ?? 50))
        }
        return list.sorted { rank($0) < rank($1) }
    }

    /// Puts an activity away until it ends.
    func hide(_ activity: CompactContent) {
        withAnimation(islandCloseSpring) {
            hiddenActivities.insert(activity.key)
            if chosenActivity == activity.key { chosenActivity = nil }
        }
    }

    /// Everything happening right now, in no particular order.
    private var runningActivities: [CompactContent] {
        var list: [CompactContent] = []
        if camera.isRecording { list.append(.cameraRecording) }
        if screenCapture.isRecording { list.append(.screenRecording) }
        if dictation.isRecording { list.append(.recording) }
        // (Not when it's NotchIsland itself that is listening.)
        if prefs.micIndicator && mic.isInUse && !dictation.isRecording && !assistant.isListening && !pacer.isListening
            && Date().timeIntervalSince(ownMicEnded) > 2 { list.append(.micLive) }
        if prefs.aiCodingEnabled && !agents.working.isEmpty { list.append(.agent) }
        if prefs.eventCountdown, let next = nextEvent, next.start.timeIntervalSinceNow < 15 * 60 { list.append(.eventSoon) }
        if timer.isRunning && prefs.timerActivity { list.append(.timer) }
        if stopwatch.isRunning && prefs.timerActivity { list.append(.stopwatch) }
        if prefs.downloadActivity && !downloads.items.isEmpty { list.append(.download) }
        if Converter.shared.progress != nil { list.append(.convert) }
        if pasteQueue.isActive { list.append(.paste) }
        if prefs.mediaActivity, let track = media.current, track.isPlaying || prefs.showPausedMedia {
            list.append(.media)
            if media.other != nil && !hiddenActivities.contains(CompactContent.media.key) { list.append(.otherMedia) }
        }
        if prefs.sportsEnabled && prefs.sportsInNotch, let game = live.game, game.isLive { list.append(.sports) }
        return list
    }

    /// The next event that hasn't started yet.
    var nextEvent: AgendaEvent? {
        let now = Date()
        return calendar.upcoming.first { $0.start > now }
    }

    /// Ordered list of every rankable activity for the priority editor.
    var activityPriorityList: [CompactContent] {
        let order = prefs.activityPriority
        return CompactContent.rankable.sorted {
            (order.firstIndex(of: $0.key) ?? 100 + (CompactContent.rankable.firstIndex(of: $0) ?? 0))
                < (order.firstIndex(of: $1.key) ?? 100 + (CompactContent.rankable.firstIndex(of: $1) ?? 0))
        }
    }

    func moveActivity(_ index: Int, by offset: Int) {
        var list = activityPriorityList.map(\.key)
        let target = index + offset
        guard list.indices.contains(index), list.indices.contains(target) else { return }
        list.swapAt(index, target)
        prefs.activityPriority = list
    }

    /// Shown only when no live activity is running.
    private var ambient: CompactContent {
        if prefs.isEnabled(.shelf) && prefs.shelfBadge && !shelf.items.isEmpty { return .shelf }
        if prefs.weatherEnabled && prefs.weatherInNotch && weather.current != nil { return .weather }
        return .none
    }

    /// The activity in front: the one you picked (while it's still running), otherwise the most important.
    var primaryActivity: CompactContent {
        let list = activities
        if let chosen = chosenActivity, let match = list.first(where: { $0.key == chosen }) { return match }
        return list.first ?? ambient
    }

    /// The next activities, shown as small bubbles beside the island (up to three at once, as on iPhone).
    var bubbles: [CompactContent] {
        guard prefs.activityBubble, !isOpen, peek == nil, !yieldsToMenuBar else { return [] }
        let list = activities
        guard list.count > 1 else { return [] }
        // The ones after the activity in front, in your priority order.
        let index = list.firstIndex(of: primaryActivity) ?? 0
        return (1..<min(list.count, 3)).map { list[(index + $0) % list.count] }
    }

    var compact: CompactContent {
        if let peek { return .peek(peek) }
        return primaryActivity
    }

    /// Swipe on the closed island (or click the bubble) to bring another activity to the front.
    func cycleActivity(by offset: Int) {
        let list = activities
        guard list.count > 1 else { return }
        let index = list.firstIndex(of: primaryActivity) ?? 0
        let next = list[((index + offset) % list.count + list.count) % list.count]
        chooseActivity(next)
    }

    func chooseActivity(_ activity: CompactContent) {
        if activity == .otherMedia {
            // The two players change places.
            guard let other = media.other else { return }
            withAnimation(islandSpring) {
                media.show(other.source)
                chosenActivity = CompactContent.media.key
            }
        } else {
            withAnimation(islandSpring) { chosenActivity = activity.key }
        }
        if prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Width added on each side of the notch while closed (0 while stepping aside for the menu bar).
    var compactSide: CGFloat {
        yieldsToMenuBar && !isOpen ? 0 : fullCompactSide
    }

    /// Width the current live activity wants beside the notch.
    var fullCompactSide: CGFloat {
        let side = activitySide
        return side > 0 ? side + CGFloat(prefs.closedRoom) : 0
    }

    private var activitySide: CGFloat {
        switch compact {
        case .none: return 0
        case .peek(let p): return p.side
        case .cameraRecording, .screenRecording: return 70
        case .recording: return 60
        case .micLive: return 66
        case .agent: return 96
        case .eventSoon: return 80
        case .timer: return timer.remaining >= 3600 ? 84 : 70
        case .stopwatch: return 70
        case .download, .convert: return 62
        case .paste: return 56
        case .media: return showsClosedLine ? 72 : 44
        case .sports: return 86
        case .otherMedia: return 44
        case .shelf: return 40
        case .weather: return 48
        }
    }

    /// Size of the island body (excluding the small flares at the top corners).
    var currentSize: CGSize {
        if isOpen {
            if let yieldsTo { return yieldsTo }
            // Swiping up squeezes the island a little before it lets go.
            let squeeze = min(pull, 0)
            let full = openSize
            return CGSize(width: full.width + squeeze * 14, height: full.height + squeeze * 24)
        }
        if card != nil {
            // Gives way as you flick it up.
            let squeeze = min(pull, 0), full = cardSize
            return CGSize(width: full.width + squeeze * 18, height: full.height + squeeze * 26)
        }
        let lyric: CGFloat = showsClosedLine ? 26 : 0
        let grow = isHovering && prefs.hoverGrow
        // "Rubber band": the island leans out a little as the pointer approaches.
        let stretch = prefs.hoverStretch && !isHovering ? approach : 0
        // Pulling down with two fingers stretches it further, until it lets go and opens.
        let drawn = max(pull, 0)
        let width = notchSize.width + 2 * compactSide + (grow ? 14 : 0) + stretch * 12 + drawn * 26 + abs(lean) * 12
        let height = notchSize.height + lyric + (grow ? 3 : 0) + stretch * 4 + drawn * 30
        return CGSize(width: width, height: isFloating ? height - 2 : height)
    }

    /// There's no camera housing on this screen, so the island floats just under the top edge as a pill,
    /// like the Dynamic Island on newer MacBook Pros.
    var isFloating: Bool { !hasNotch && prefs.floatingPill }

    /// Space between the top of the screen and the floating island.
    var floatGap: CGFloat {
        guard isFloating else { return 0 }
        return isOpen ? 6 : (card != nil ? 5 : 2)
    }

    /// The bubbles beside the closed island are as high as it is.
    var bubbleSize: CGFloat { isFloating ? notchSize.height - 4 : notchSize.height }

    var topRadius: CGFloat { isFloating ? 0 : (isOpen ? 14 : (card != nil ? 10 : 6)) }
    var bottomRadius: CGFloat {
        if isOpen { return isYielding ? SearchPanel.radius : CGFloat(prefs.cornerRadius) }
        if isFloating && card == nil { return showsClosedLine || pull > 0 ? 18 : 40 }
        return card != nil ? 28 : (showsClosedLine ? 16 : 10 + max(pull, 0) * 8)
    }

    /// Hide the closed pill on screens without a notch when there's nothing to show (unless you asked for a pill).
    var isVisible: Bool { hasNotch || isOpen || compactSide > 0 || prefs.noNotchPill }

    /// Fewer moving parts in Low Power Mode, if the user wants that.
    var reduceEffects: Bool { prefs.lowPowerReduce && power.isLowPowerMode }

    var animateVisualizer: Bool {
        guard media.isPlaying, !reduceEffects else { return false }
        switch prefs.visualizerAnimation {
        case .always: return true
        case .pluggedIn: return battery.isPluggedIn
        case .never: return false
        }
    }

    var accent: Color {
        switch prefs.accentMode {
        case .artwork:
            if let color = media.accentColor { return Color(nsColor: color) }
            return Color(nsColor: .controlAccentColor)
        case .system:
            return Color(nsColor: .controlAccentColor)
        case .custom:
            return Color(hex: prefs.customAccentHex) ?? .orange
        }
    }
}
