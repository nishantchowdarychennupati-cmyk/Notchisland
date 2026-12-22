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
        }
    }

    /// Width added on each side of the notch.
    var side: CGFloat {
        switch self {
        case .volume, .brightness: return 104
        case .device, .track: return 116
        case .notification: return 150
        case .agent, .review: return 120
        case .info: return 108
        case .score: return 110
        case .shortcut, .pomodoro, .downloaded: return 100
        case .focus: return 92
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
    case media
    case sports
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
        case .media: return "media"
        case .sports: return "sports"
        case .shelf: return "shelf"
        case .weather: return "weather"
        }
    }

    /// The live activities you can rank, in the default order.
    static let rankable: [CompactContent] = [.cameraRecording, .screenRecording, .recording, .micLive, .agent,
                                             .eventSoon, .timer, .stopwatch, .download, .media, .sports]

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
        case .media: return "Music"
        case .sports: return "Live Score"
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
        case .media: return "music.note"
        case .sports: return "sportscourt"
        case .shelf: return "tray.full"
        case .weather: return "cloud.sun"
        case .peek: return "bell"
        case .none: return "circle"
        }
    }
}

final class IslandModel: ObservableObject {
    @Published var isOpen = false
    @Published var tab: IslandTab = .home {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: "lastTab") }
    }
    /// The live activity you chose to keep in front (by key), when several are running.
    @Published var chosenActivity: String?
    /// True while files are being dragged over the island from another app (shows the drop zones).
    @Published var isFileDragActive = false
    /// -1...1 while a continuous swipe is between tabs; drives the sliding tab indicator.
    @Published var swipeProgress: Double = 0
    @Published var timerMode: TimerMode = .timer
    @Published var isDropTargeted = false
    @Published var isHovering = false
    /// True while the pointer is in the menu bar beside a live activity: the activity tucks back
    /// into the notch so the menu bar items underneath can be seen and clicked.
    @Published var yieldsToMenuBar = false
    /// Direction of the last tab change, used for directional transitions.
    @Published private(set) var tabForward = true
    @Published var hasNotch = true
    @Published var notchSize = CGSize(width: 200, height: 32)
    /// Widest the open island may get on this screen (set when the panel is positioned).
    @Published var maxOpenWidth: CGFloat = 1100
    @Published private(set) var peek: Peek?
    /// Opened with the keyboard shortcut: stays open until dismissed (shortcut again or a click elsewhere).
    @Published var keyboardHold = false
    /// 0…1 as the pointer approaches the closed notch, for the "rubber band" stretch.
    @Published var approach: CGFloat = 0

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
    let snapper = WindowSnapper()
    let audioTap = AudioTap()
    let notifier = Notifier()
    let mediaKeys = MediaKeyInterceptor()
    let terminal = QuickTerminal()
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
    private var lowBatteryShown = false
    private var cancellables = Set<AnyCancellable>()
    private var lastLiveKey = ""
    private var lastWeatherKey = ""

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

        wireEvents()
        wireServices()

        // Calendar access is asked for from the Agenda module's own button, not with a prompt at launch.
    }

    // MARK: - Event wiring

    private func wireEvents() {
        battery.onPluggedIn = { [weak self] level in
            guard let self, self.prefs.chargingAlert else { return }
            self.lowBatteryShown = false
            self.showPeek(.charging(level), for: 3)
        }
        timer.onFinish = { [weak self] in
            guard let self else { return }
            NSSound(named: self.prefs.timerSound)?.play()
            self.showPeek(.timerDone, for: 6)
            self.notifier.post(.timers, title: "Timer done", body: "Your timer has finished.", prefs: self.prefs)
        }
        timer.onPhaseChange = { [weak self] kind in
            guard let self else { return }
            NSSound(named: self.prefs.timerSound)?.play()
            self.showPeek(.pomodoro(kind.isBreak ? "Break time" : "Focus"), for: 5)
            self.notifier.post(.timers, title: kind.isBreak ? "Break time" : "Back to focus",
                               body: kind.isBreak ? "Nice work — take a short break." : "Your next focus session has started.",
                               prefs: self.prefs)
        }
        calendar.onEventSoon = { [weak self] title, minutes in
            guard let self, self.prefs.calendarAlerts else { return }
            self.showPeek(.event(title: title, minutes: minutes), for: 6)
            self.notifier.post(.calendar, title: title, body: "Starts in \(minutes) min", prefs: self.prefs)
        }
        audio.onVolumeChange = { [weak self] volume, muted in
            guard let self, self.prefs.hudVolume else { return }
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
        watchedFolder.onNewFiles = { [weak self] urls in
            guard let self else { return }
            self.shelf.add(urls)
            if !self.isOpen {
                self.showPeek(.info(symbol: "tray.and.arrow.down.fill",
                                    text: urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) new files on the shelf"), for: 2.5)
            }
        }
        mediaKeys.handler = { [weak self] key, fine in
            self?.handleMediaKey(key, fine: fine) ?? false
        }
        brightness.onChange = { [weak self] value in
            guard let self, self.prefs.hudBrightness else { return }
            self.showPeek(.brightness(value), for: 1.6)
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
            if !self.isOpen { self.showPeek(.captured(video: isVideo), for: 2.5) }
        }
        timer.onFocusCompleted = { [weak self] minutes in
            self?.focusStats.record(minutes: minutes)
        }
        screenCapture.onCaptured = { [weak self] url, isVideo in
            guard let self else { return }
            self.captures.add(url, isVideo: isVideo)
            if self.prefs.captureToShelf && self.prefs.isEnabled(.shelf) { self.shelf.add([url]) }
            self.showPeek(.captured(video: isVideo), for: 2.5)
        }
        screenCapture.onMessage = { [weak self] symbol, text in
            self?.showPeek(.info(symbol: symbol, text: text), for: text.hasPrefix("Recording in") ? 1.1 : 2.2)
        }
        downloads.onFinished = { [weak self] url in
            guard let self else { return }
            if self.prefs.downloadsToShelf { self.shelf.add([url]) }
            self.lastDownload = url
            if !self.isOpen { self.showPeek(.downloaded(name: url.lastPathComponent), for: 4.5) }
            self.notifier.post(.downloads, title: "Download finished", body: url.lastPathComponent, prefs: self.prefs)
        }
        live.onScoreChange = { [weak self] text in
            self?.showPeek(.score(text), for: 6)
        }
        focus.onChange = { [weak self] on, name in
            guard let self, self.prefs.focusAlerts else { return }
            self.showPeek(.focus(on: on, name: name), for: 3)
        }
        notifications.onNotification = { [weak self] title, body in
            self?.showPeek(.notification(title: title, body: body), for: 5)
        }
        browser.onAgentEvent = { [weak self] json in
            guard let self, self.prefs.aiCodingEnabled else { return }
            self.agents.handle(json)
        }
        agents.onEvent = { [weak self] project, state, _ in
            guard let self, self.prefs.aiCodingAlerts, state != .working else { return }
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
            if !self.isOpen { self.showPeek(.copied, for: 2) }
        }

        battery.$level
            .combineLatest(battery.$isPluggedIn)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] level, plugged in self?.checkLowBattery(level: level, plugged: plugged) }
            .store(in: &cancellables)

        // Re-publish child changes so geometry and accent stay in sync.
        let children: [ObservableObjectPublisher] = [
            media.objectWillChange, timer.objectWillChange, battery.objectWillChange,
            calendar.objectWillChange, shelf.objectWillChange, prefs.objectWillChange,
            power.objectWillChange, stopwatch.objectWillChange,
            teleprompter.objectWillChange, camera.objectWillChange, weather.objectWillChange,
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
    }

    /// Starts and stops services so that only what's on screen (or switched on) uses power.
    private func wireServices() {
        Publishers.CombineLatest3($isOpen, $tab, $moduleWindows)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] open, tab, _ in self?.updateVisibleServices(open: open, tab: tab) }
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

    private var lastActivityKeys: Set<String> = []

    /// When something new starts (a recording, a timer, an agent…), your earlier pick steps aside so the
    /// new activity can take the front according to your priority order — like on iPhone.
    private func noticeNewActivities() {
        let keys = Set(activities.map(\.key))
        let started = keys.subtracting(lastActivityKeys).subtracting([CompactContent.media.key])
        if chosenActivity != nil, !started.isEmpty, !lastActivityKeys.isEmpty {
            withAnimation(islandSpring) { chosenActivity = nil }
        }
        if let chosen = chosenActivity, !keys.contains(chosen) { chosenActivity = nil }
        lastActivityKeys = keys
    }

    private func updateAudioTap() {
        let visualizerShowing = (!isOpen && (compact == .media || card?.key == "track")) || (isOpen && tab == .home)
        let wanted = prefs.visualizerReactive && prefs.visualizer != .off && animateVisualizer
            && visualizerShowing && !power.isScreenAsleep
        if wanted != audioTap.isActive { audioTap.setRunning(wanted) }
    }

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
        if prefs.browserMedia || prefs.aiCodingEnabled { browser.start() } else { browser.stop() }
        // Incognito pauses anything that records what you do.
        if prefs.screenTimeEnabled && !prefs.incognito { screenTime.start() } else { screenTime.stop() }
        if prefs.notificationMirror && awake { notifications.start() } else { notifications.stop() }
        if prefs.focusAlerts && awake { focus.start() } else { focus.stop() }

        let wantsWeather = prefs.weatherEnabled && (prefs.isEnabled(.world) || prefs.weatherInNotch || prefs.weatherInHeader)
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

    func open(tab: IslandTab? = nil) {
        guard prefs.islandEnabled else { return }
        if let tab {
            self.tab = tab
        } else if !isOpen, !prefs.rememberTab, prefs.isEnabled(prefs.defaultTab) {
            self.tab = prefs.defaultTab
        }
        if !prefs.isEnabled(self.tab) { self.tab = .home }
        guard !isOpen else { return }
        isOpen = true
        if prefs.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    func close() {
        keyboardHold = false
        guard isOpen else { return }
        isOpen = false
        // A volume/brightness change made while open has already been shown; don't replay it on close.
        if let key = peek?.key, key == "volume" || key == "brightness" {
            peekWork?.cancel()
            peek = nil
        }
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

    /// Volume or brightness level to show as an overlay while the island is open.
    var openHUD: Peek? {
        guard isOpen, let peek else { return nil }
        switch peek {
        case .volume: return tab == .home ? nil : peek   // Now Playing already has its own volume slider
        case .brightness: return peek
        default: return nil
        }
    }

    /// The global shortcut: opens (and holds open) or closes the island, optionally on a given tab.
    func toggleFromKeyboard(tab target: IslandTab? = nil) {
        guard prefs.islandEnabled else { return }
        if isOpen && (target == nil || target == tab) {
            close()
            return
        }
        if let target { select(target) }
        open(tab: target)
        keyboardHold = true
    }

    /// Clicking a mirrored notification opens it in its app.
    func activateNotification() {
        notifications.activateLast()
        peek = nil
    }

    /// Opens a module in its own window (right-click a tab, or the notch).
    func openModuleWindow(_ tab: IslandTab) {
        close()
        if tab == .mirror { openCameraWindowHandler?() } else { openModuleWindowHandler?(tab) }
    }

    func openNotes() {
        close()
        openNotesHandler?()
    }

    /// Selects a tab, remembering the direction for the transition.
    func select(_ newTab: IslandTab) {
        guard newTab != tab else { return }
        // Direction follows the order you see in the tab bar (which you can rearrange).
        let all = prefs.enabledTabs.contains(tab) ? prefs.enabledTabs : IslandTab.allCases
        tabForward = (all.firstIndex(of: newTab) ?? 0) > (all.firstIndex(of: tab) ?? 0)
        // A quick, well-damped spring for tab changes so fast switching never piles up animations.
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(reduce ? .easeInOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.9)) { tab = newTab }
        if prefs.tabHaptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    /// Moves to the next/previous enabled tab (used by trackpad swipes). Returns false at the ends.
    @discardableResult
    func switchTab(by offset: Int) -> Bool {
        let tabs = prefs.enabledTabs
        guard tabs.count > 1, let index = tabs.firstIndex(of: tab) else { return false }
        var next = index + offset
        if prefs.wrapTabs {
            next = (next % tabs.count + tabs.count) % tabs.count
        } else if next < 0 || next >= tabs.count {
            return false
        }
        select(tabs[next])
        return true
    }

    func openSettings() {
        close()
        openSettingsHandler?()
    }

    /// Opens the large floating camera window.
    func openCameraWindow() {
        close()
        openCameraWindowHandler?()
    }

    func openTeleprompterEditor() {
        teleprompter.pause()
        close()
        openTeleprompterEditorHandler?()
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

    func showPeek(_ peek: Peek, for seconds: TimeInterval) {
        guard !power.isScreenAsleep else { return }
        self.peek = peek
        endPeek(after: seconds, holds: 12)
    }

    /// A card stays while the pointer is on it, so there's time to read it or press its button
    /// (but not forever, in case the pointer was simply left there).
    private func endPeek(after seconds: TimeInterval, holds: Int) {
        peekWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.card != nil && self.isHovering && holds > 0 {
                self.endPeek(after: 1, holds: holds - 1)
            } else {
                self.peek = nil
            }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func dismissPeek() {
        peekWork?.cancel()
        peek = nil
    }

    // MARK: - Alert cards

    /// Battery levels of the device that just connected, e.g. "L 80% · R 75% · Case 60%".
    @Published private(set) var deviceBattery = ""
    private(set) var lastDownload: URL?

    /// The alert to show as a card under the notch, if it's that kind of alert.
    var card: Peek? {
        guard prefs.alertCards, !isOpen, !yieldsToMenuBar, let peek, peek.isCard else { return nil }
        return peek
    }

    var cardSize: CGSize {
        CGSize(width: min(max(notchSize.width + 170, 370), maxOpenWidth), height: notchSize.height + 72)
    }

    /// Clicking a card takes you to what it's about.
    func activateCard(_ card: Peek) {
        dismissPeek()
        switch card {
        case .notification: notifications.activateLast()
        case .downloaded:
            if let lastDownload { NSWorkspace.shared.activateFileViewerSelecting([lastDownload]) }
        case .track: open(tab: .home)
        case .event: open(tab: .agenda)
        case .timerDone, .pomodoro: open(tab: .timer)
        case .charging, .lowBattery, .device: open(tab: .system)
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

    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard prefs.isEnabled(.shelf) else { return false }
        return shelf.handleDrop(providers) { [weak self] count in
            guard let self, count > 0 else { return }
            self.tab = .shelf
            if !self.isOpen { self.showPeek(.shelfAdded(count), for: 2.5) }
        }
    }

    // MARK: - Geometry

    /// Every live activity happening right now, most important first.
    var activities: [CompactContent] {
        var list: [CompactContent] = []
        if camera.isRecording { list.append(.cameraRecording) }
        if screenCapture.isRecording { list.append(.screenRecording) }
        if dictation.isRecording { list.append(.recording) }
        if prefs.micIndicator && mic.isInUse { list.append(.micLive) }
        if prefs.aiCodingEnabled && !agents.working.isEmpty { list.append(.agent) }
        if prefs.eventCountdown, let next = calendar.upcoming.first,
           next.startDate > Date(), next.startDate.timeIntervalSinceNow < 15 * 60 { list.append(.eventSoon) }
        if timer.isRunning && prefs.timerActivity { list.append(.timer) }
        if stopwatch.isRunning && prefs.timerActivity { list.append(.stopwatch) }
        if prefs.downloadActivity && !downloads.items.isEmpty { list.append(.download) }
        if prefs.mediaActivity, let track = media.current, track.isPlaying || prefs.showPausedMedia { list.append(.media) }
        if prefs.sportsEnabled && prefs.sportsInNotch, let game = live.game, game.isLive { list.append(.sports) }
        // Your priority order (Settings → Live Activities) decides which one leads.
        let order = prefs.activityPriority
        func rank(_ a: CompactContent) -> Int {
            order.firstIndex(of: a.key) ?? (100 + (CompactContent.rankable.firstIndex(of: a) ?? 50))
        }
        return list.sorted { rank($0) < rank($1) }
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

    /// The next activity, shown as a small bubble beside the island (like iPhone's split Dynamic Island).
    var secondaryActivity: CompactContent? {
        guard prefs.activityBubble, !isOpen, peek == nil, !yieldsToMenuBar else { return nil }
        let list = activities
        guard list.count > 1 else { return nil }
        // The next one after the activity in front, in your priority order.
        let index = list.firstIndex(of: primaryActivity) ?? 0
        return list[(index + 1) % list.count]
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
        withAnimation(islandSpring) { chosenActivity = activity.key }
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
        switch compact {
        case .none: return 0
        case .peek(let p): return p.side
        case .cameraRecording, .screenRecording: return 70
        case .recording: return 60
        case .micLive: return 58
        case .agent: return 96
        case .eventSoon: return 80
        case .timer: return 70
        case .stopwatch: return 70
        case .download: return 62
        case .media: return closedLyricLines == nil ? 44 : 72
        case .sports: return 86
        case .shelf: return 40
        case .weather: return 48
        }
    }

    /// Size of the island when open, whatever its current state. The open content is always laid out at
    /// this size, so it keeps still while the island grows or shrinks around it.
    var openSize: CGSize {
        var width = max(CGFloat(prefs.expandedWidth), notchSize.width + 300)
        // Widen just enough for every tab to fit beside the notch.
        let tabBar = TabSwitcher.idealWidth(tabs: prefs.enabledTabs.count) + TabSwitcher.sidePadding
        width = max(width, min(notchSize.width + 2 * tabBar, maxOpenWidth))
        // The Camera tab widens to fit the preview plus its controls (up to the screen's width).
        if tab == .mirror { width = min(max(width, cameraContentWidth), maxOpenWidth) }
        return CGSize(width: width, height: notchSize.height + 25 + contentHeight)
    }

    /// Size of the island body (excluding the small flares at the top corners).
    var currentSize: CGSize {
        if isOpen { return openSize }
        if card != nil { return cardSize }
        let lyric: CGFloat = closedLyricLines == nil ? 0 : 26
        let grow = isHovering && prefs.hoverGrow
        // "Rubber band": the island leans out a little as the pointer approaches.
        let stretch = prefs.hoverStretch && !isHovering ? approach : 0
        return CGSize(
            width: notchSize.width + 2 * compactSide + (grow ? 14 : 0) + stretch * 12,
            height: notchSize.height + lyric + (grow ? 3 : 0) + stretch * 4
        )
    }

    /// Height of the tab content area; the Mirror and Teleprompter tabs can be taller.
    var contentHeight: CGFloat {
        switch tab {
        case .mirror: return max(cameraHeight, CGFloat(prefs.contentHeight))
        case .teleprompter: return CGFloat(max(prefs.tpHeight, prefs.contentHeight))
        // Room for the filter strip above the cards.
        case .clipboard: return CGFloat(prefs.contentHeight) + 30
        default: return CGFloat(prefs.contentHeight)
        }
    }

    // MARK: Camera tab sizing

    /// Everything beside the preview in the Camera tab: two control columns, gaps and side padding.
    private static let cameraControlsWidth: CGFloat = MirrorView.controlsWidth + 36

    private var cameraRingInset: CGFloat {
        prefs.mirrorRingLight ? 10 * CGFloat(prefs.mirrorRingIntensity) + 4 : 0
    }

    /// Preview height to use: the chosen size, reduced only if it wouldn't fit across the screen.
    var cameraHeight: CGFloat {
        let aspect = prefs.mirrorShape.aspect
        let ring = cameraRingInset
        let available = maxOpenWidth - Self.cameraControlsWidth
        // Preview width for height h (the tab draws it 6 pt shorter): (h - 6 - 2·ring) · aspect + 2·ring
        let fittingHeight = (available - 2 * ring) / aspect + 2 * ring + 6
        return max(100, min(CGFloat(prefs.mirrorSize), fittingHeight))
    }

    /// Island width the Camera tab needs at the current preview size.
    var cameraContentWidth: CGFloat {
        let ring = cameraRingInset
        let previewWidth = (cameraHeight - 6 - 2 * ring) * prefs.mirrorShape.aspect + 2 * ring
        return previewWidth + Self.cameraControlsWidth + 8
    }

    var topRadius: CGFloat { isOpen ? 14 : (card != nil ? 10 : 6) }
    var bottomRadius: CGFloat {
        if isOpen { return CGFloat(prefs.cornerRadius) }
        return card != nil ? 26 : (closedLyricLines != nil ? 14 : 10)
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
