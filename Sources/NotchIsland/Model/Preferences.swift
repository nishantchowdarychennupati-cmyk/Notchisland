import AppKit
import SwiftUI

// MARK: - Option types

enum OpenMode: String, CaseIterable, Identifiable {
    case hover, click
    var id: Self { self }
    var title: String { self == .hover ? "On Hover" : "On Click" }
}

enum DisplayChoice: String, CaseIterable, Identifiable {
    case builtIn, main, active, all
    var id: Self { self }
    var title: String {
        switch self {
        case .builtIn: return "Built-in Display"
        case .main: return "Main Display"
        case .active: return "Display with the Pointer"
        case .all: return "Every Display"
        }
    }
}

enum IslandStyle: String, CaseIterable, Identifiable {
    case black, clear, glass
    var id: Self { self }
    var title: String {
        switch self {
        case .black: return "Notch Black"
        case .clear: return "Clear Glass"
        case .glass: return "Tinted Glass"
        }
    }
    var isGlass: Bool { self != .black }
}

enum AccentMode: String, CaseIterable, Identifiable {
    case artwork, system, custom
    var id: Self { self }
    var title: String {
        switch self {
        case .artwork: return "From Album Art"
        case .system: return "System Accent"
        case .custom: return "Custom"
        }
    }
}

enum VisualizerStyle: String, CaseIterable, Identifiable {
    case bars, wave, pulse, off
    var id: Self { self }
    var title: String {
        switch self {
        case .bars: return "Bars"
        case .wave: return "Wave"
        case .pulse: return "Pulse"
        case .off: return "Static"
        }
    }
}

enum VisualizerAnimation: String, CaseIterable, Identifiable {
    case always, pluggedIn, never
    var id: Self { self }
    var title: String {
        switch self {
        case .always: return "Always"
        case .pluggedIn: return "Only When Charging"
        case .never: return "Never"
        }
    }
}

enum PreferredPlayer: String, CaseIterable, Identifiable {
    case auto, music, spotify, system
    var id: Self { self }
    var title: String {
        switch self {
        case .auto: return "Automatic"
        case .music: return "Apple Music"
        case .spotify: return "Spotify"
        case .system: return "Other Apps"
        }
    }
}

enum AnimationStyle: String, CaseIterable, Identifiable {
    case dynamic, snappy, bouncy, smooth, gentle
    var id: Self { self }
    var title: String {
        switch self {
        case .dynamic: return "Dynamic"
        case .snappy: return "Snappy"
        case .bouncy: return "Bouncy"
        case .smooth: return "Smooth"
        case .gentle: return "Gentle"
        }
    }

    var animation: Animation {
        switch self {
        // Like Apple's own island: off at once, and it arrives without a wobble.
        case .dynamic: return .spring(response: 0.42, dampingFraction: 0.86)
        case .snappy: return .spring(response: 0.3, dampingFraction: 0.86)
        case .bouncy: return .spring(response: 0.46, dampingFraction: 0.62)
        case .smooth: return .spring(response: 0.48, dampingFraction: 1)
        case .gentle: return .spring(response: 0.6, dampingFraction: 0.95)
        }
    }

    /// Growing sideways is a touch quicker and steadier than growing down, so the island pours out of the
    /// notch instead of scaling up like a picture.
    var spreading: Animation {
        switch self {
        case .dynamic: return .spring(response: 0.36, dampingFraction: 0.9)
        case .snappy: return .spring(response: 0.26, dampingFraction: 0.9)
        case .bouncy: return .spring(response: 0.4, dampingFraction: 0.68)
        case .smooth: return .spring(response: 0.42, dampingFraction: 1)
        case .gentle: return .spring(response: 0.54, dampingFraction: 0.96)
        }
    }

    /// Closing is quicker than opening and never overshoots, so the island tucks into the notch
    /// instead of bouncing past it.
    var closing: Animation {
        switch self {
        case .dynamic: return .spring(response: 0.34, dampingFraction: 0.96)
        case .snappy: return .spring(response: 0.26, dampingFraction: 0.96)
        case .bouncy: return .spring(response: 0.38, dampingFraction: 0.84)
        case .smooth: return .spring(response: 0.38, dampingFraction: 0.96)
        case .gentle: return .spring(response: 0.5, dampingFraction: 1)
        }
    }
}

enum GlowStyle: String, CaseIterable, Identifiable {
    case off, accent, rainbow
    var id: Self { self }
    var title: String {
        switch self {
        case .off: return "Off"
        case .accent: return "Accent"
        case .rainbow: return "Rainbow"
        }
    }
}

enum IslandTab: String, CaseIterable, Identifiable {
    // `home` keeps its stored name so existing settings carry over; it's shown as "Now Playing".
    case home, dashboard, timer, world, agenda, notes, shelf, clipboard, system, teleprompter, mirror, actions,
         screenTime, bluetooth, translate, code, capture, terminal, controls, convert, apps,
         tools, workspaces, passwords, news, house, habits, mail
    var id: Self { self }

    var title: String {
        switch self {
        case .home: return "Now Playing"
        case .dashboard: return "Dashboard"
        case .controls: return "Controls"
        case .convert: return "Convert"
        case .apps: return "Apps"
        case .screenTime: return "Screen Time"
        case .bluetooth: return "Bluetooth"
        case .translate: return "Translate"
        case .code: return "Code & AI"
        case .capture: return "Capture"
        case .terminal: return "Terminal"
        case .timer: return "Timer"
        case .world: return "World"
        case .notes: return "Notes"
        case .agenda: return "Agenda"
        case .shelf: return "Files"
        case .clipboard: return "Clipboard"
        case .system: return "System"
        case .teleprompter: return "Teleprompter"
        case .mirror: return "Camera"
        case .actions: return "Shortcuts & Dictation"
        case .tools: return "Tools"
        case .workspaces: return "Workspaces"
        case .passwords: return "Passwords & Codes"
        case .news: return "News & Markets"
        case .house: return "Smart Home"
        case .habits: return "Habits & Hours"
        case .mail: return "Mail"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "music.note"
        case .dashboard: return "square.grid.2x2.fill"
        case .controls: return "switch.2"
        case .convert: return "arrow.2.squarepath"
        case .apps: return "square.grid.3x3.fill"
        case .screenTime: return "hourglass"
        case .bluetooth: return "dot.radiowaves.left.and.right"
        case .translate: return "character.bubble.fill"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .capture: return "camera.viewfinder"
        case .terminal: return "apple.terminal.fill"
        case .timer: return "timer"
        case .world: return "globe"
        case .notes: return "note.text"
        case .agenda: return "calendar"
        case .shelf: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .system: return "cpu"
        case .teleprompter: return "text.alignleft"
        case .mirror: return "camera.fill"
        case .actions: return "wand.and.stars"
        case .tools: return "wrench.and.screwdriver.fill"
        case .workspaces: return "macwindow.on.rectangle"
        case .passwords: return "key.fill"
        case .news: return "newspaper.fill"
        case .house: return "house.fill"
        case .habits: return "checkmark.circle.fill"
        case .mail: return "envelope.fill"
        }
    }

    /// For small places.
    var shortTitle: String {
        switch self {
        case .home: return "Music"
        case .teleprompter: return "Prompter"
        case .actions: return "Shortcuts"
        case .code: return "Code"
        case .passwords: return "Passwords"
        case .news: return "News"
        case .house: return "Home"
        case .habits: return "Habits"
        default: return title
        }
    }

    /// Order until you arrange them yourself: the everyday modules first.
    static let standardOrder: [IslandTab] = [.home, .controls, .apps, .shelf, .convert, .clipboard, .agenda, .timer, .notes, .capture, .system, .dashboard, .world,
                                             .mirror, .teleprompter, .actions, .screenTime, .bluetooth, .translate,
                                             .code, .terminal,
                                             .tools, .workspaces, .mail, .passwords, .news, .house, .habits]

    /// In the row of a fresh install: what's used every day. Everything else is behind the ⋯ at its end.
    static let defaultOn: [IslandTab] = [.home, .controls, .apps, .shelf, .convert, .clipboard, .agenda, .timer, .notes, .capture, .system]
    /// Before version 11 the row had all of these, which was a lot of tiny icons.
    static let oldDefault: Set<IslandTab> = Set(allCases).subtracting([.bluetooth, .translate, .code, .terminal, .convert, .tools, .workspaces, .passwords, .news, .house, .habits, .mail])
}

// MARK: - Preferences store

/// Global animation used by the island, following the user's chosen style and Reduce Motion.
var islandSpring: Animation {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .easeInOut(duration: 0.18) }
    return Preferences.shared.animationStyle.animation.speed(Preferences.shared.animationSpeed)
}

/// Sideways growth of the island (see `AnimationStyle.spreading`).
var islandSpreadSpring: Animation {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .easeInOut(duration: 0.18) }
    return Preferences.shared.animationStyle.spreading.speed(Preferences.shared.animationSpeed)
}

/// Counterpart of `islandSpring` for closing.
var islandCloseSpring: Animation {
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { return .easeInOut(duration: 0.18) }
    return Preferences.shared.animationStyle.closing.speed(Preferences.shared.animationSpeed)
}

/// All user settings, persisted in UserDefaults.
final class Preferences: ObservableObject {
    static let shared = Preferences()
    static let timerSounds = ["Glass", "Hero", "Ping", "Purr", "Submarine", "Funk", "Blow", "Tink"]

    private var isLoading = false
    private func save(_ value: Any, _ key: String) {
        guard !isLoading else { return }
        UserDefaults.standard.set(value, forKey: key)
    }

    // General
    @Published var openMode: OpenMode = .hover { didSet { save(openMode.rawValue, "openMode") } }
    @Published var hoverDelay: Double = 0.12 { didSet { save(hoverDelay, "hoverDelay") } }
    @Published var closeDelay: Double = 0.35 { didSet { save(closeDelay, "closeDelay") } }
    @Published var haptics: Bool = true { didSet { save(haptics, "haptics") } }
    @Published var islandEnabled: Bool = true { didSet { save(islandEnabled, "islandEnabled") } }
    @Published var showMenuBarIcon: Bool = true { didSet { save(showMenuBarIcon, "showMenuBarIcon") } }
    @Published var showInFullScreen: Bool = true { didSet { save(showInFullScreen, "showInFullScreen") } }
    @Published var displayChoice: DisplayChoice = .builtIn { didSet { save(displayChoice.rawValue, "displayChoice") } }
    @Published var menuBarFriendly: Bool = true { didSet { save(menuBarFriendly, "menuBarFriendly") } }
    @Published var activityBubble: Bool = true { didSet { save(activityBubble, "activityBubble") } }
    @Published var noNotchPill: Bool = false { didSet { save(noNotchPill, "noNotchPill") } }
    /// On screens without a camera housing, float as a pill instead of hanging from the top edge.
    @Published var floatingPill: Bool = true { didSet { save(floatingPill, "floatingPill") } }
    /// The wheel turns whatever is under the pointer: tabs, volume, the song, the timer…
    @Published var mouseWheel: Bool = true { didSet { save(mouseWheel, "mouseWheel") } }
    /// Press and drag the closed island: down to open, sideways to skip.
    @Published var mouseDrag: Bool = true { didSet { save(mouseDrag, "mouseDrag") } }
    /// Middle click plays or pauses; the side buttons skip songs or change tabs.
    @Published var mouseButtons: Bool = true { didSet { save(mouseButtons, "mouseButtons") } }
    /// Wait until the pointer slows down, so passing by the notch doesn't open it.
    @Published var hoverIntent: Bool = true { didSet { save(hoverIntent, "hoverIntent") } }
    @Published var openFromNotchOnly: Bool = true { didSet { save(openFromNotchOnly, "openFromNotchOnly") } }
    @Published var yieldToMenuBar: Bool = true { didSet { save(yieldToMenuBar, "yieldToMenuBar") } }
    @Published var passThroughKey: PassThroughKey = .command { didSet { save(passThroughKey.rawValue, "passThroughKey") } }

    // Voice, alerts and helpers (10.0)
    @Published var assistantEnabled: Bool = true { didSet { save(assistantEnabled, "assistantEnabled") } }
    /// Press and hold the closed island to talk to it.
    @Published var holdToSpeak: Bool = true { didSet { save(holdToSpeak, "holdToSpeak") } }
    @Published var accessoryAlerts: Bool = true { didSet { save(accessoryAlerts, "accessoryAlerts") } }
    @Published var networkAlerts: Bool = true { didSet { save(networkAlerts, "networkAlerts") } }
    @Published var driveAlerts: Bool = true { didSet { save(driveAlerts, "driveAlerts") } }
    /// Open a disk image with an app on it, and the notch offers to install it.
    @Published var installOffers: Bool = true { didSet { save(installOffers, "installOffers") } }
    @Published var desktopAlerts: Bool = true { didSet { save(desktopAlerts, "desktopAlerts") } }
    @Published var rainAlerts: Bool = true { didSet { save(rainAlerts, "rainAlerts") } }
    @Published var morningBrief: Bool = true { didSet { save(morningBrief, "morningBrief") } }
    /// Hides these apps when you open them during a Focus session.
    @Published var focusShield: Bool = false { didSet { save(focusShield, "focusShield") } }
    @Published var focusBlocked: [String] = [] { didSet { save(focusBlocked, "focusBlocked") } }
    /// 1 = as designed; higher is quicker.
    @Published var animationSpeed: Double = 1 { didSet { save(animationSpeed, "animationSpeed") } }
    @Published var tpFollowVoice: Bool = false { didSet { save(tpFollowVoice, "tpFollowVoice") } }
    @Published var lockPlayerSize: LockPlayerSize = .full { didSet { save(lockPlayerSize.rawValue, "lockPlayerSize") } }
    @Published var lockBackground: LockBackground = .wallpaper { didSet { save(lockBackground.rawValue, "lockBackground") } }
    @Published var lockLyrics: Bool = true { didSet { save(lockLyrics, "lockLyrics") } }
    /// The same background behind the desktop icons while something plays.
    @Published var desktopBackground: Bool = false { didSet { save(desktopBackground, "desktopBackground") } }
    @Published var recordScene: RecordScene = .day { didSet { save(recordScene.rawValue, "recordScene") } }
    /// Morning light by day, the lamp in the evening, and rain when it rains.
    @Published var sceneFollows: Bool = false { didSet { save(sceneFollows, "sceneFollows") } }
    /// Covers look like card that has been handled.
    @Published var sceneWorn: Bool = true { didSet { save(sceneWorn, "sceneWorn") } }
    /// 33 turns a minute, like the real thing, or slower.
    @Published var sceneCalm: Bool = false { didSet { save(sceneCalm, "sceneCalm") } }
    /// Double-click the turntable on the desktop to play or pause.
    @Published var sceneClicks: Bool = true { didSet { save(sceneClicks, "sceneClicks") } }
    @Published var sceneCrackle: Double = 0 { didSet { save(sceneCrackle, "sceneCrackle") } }
    @Published var sceneFraming: SceneFraming = .wide { didSet { save(sceneFraming.rawValue, "sceneFraming") } }
    /// On the desktop: just the turntable, on your own wallpaper.
    @Published var sceneSeeThrough: Bool = false { didSet { save(sceneSeeThrough, "sceneSeeThrough") } }
    @Published var sceneSize: Double = 0.7 { didSet { save(sceneSize, "sceneSize") } }
    @Published var sceneTitle: Bool = true { didSet { save(sceneTitle, "sceneTitle") } }
    /// Each scene remembers its own way of showing the words.
    @Published var sceneLyrics: [String: String] = [:] { didSet { save(sceneLyrics, "sceneLyrics") } }
    @Published var scenePhoto: String = "" { didSet { save(scenePhoto, "scenePhoto") } }
    /// Displays that keep their ordinary wallpaper.
    @Published var sceneHiddenDisplays: [String] = [] { didSet { save(sceneHiddenDisplays, "sceneHiddenDisplays") } }
    @Published var snow: Bool = false { didSet { save(snow, "snow") } }
    var lyricsInScene: SceneLyrics {
        get { sceneLyrics[recordScene.rawValue].flatMap(SceneLyrics.init(rawValue:)) ?? .off }
        set { sceneLyrics[recordScene.rawValue] = newValue.rawValue }
    }
    /// Only the time of your next event, never its name.
    @Published var lockScreenEvent: Bool = true { didSet { save(lockScreenEvent, "lockScreenEvent") } }
    /// Recent files on the shelf. Off until asked for: macOS may want permission to look in your folders.
    @Published var shelfRecents: Bool = false { didSet { save(shelfRecents, "shelfRecents") } }
    /// Lines of lyrics fill as they're sung.
    @Published var lyricsSweep: Bool = true { didSet { save(lyricsSweep, "lyricsSweep") } }

    // Appearance
    @Published var islandStyle: IslandStyle = .clear { didSet { save(islandStyle.rawValue, "islandStyle") } }
    /// How much the glass is darkened behind the content (0 = perfectly clear).
    @Published var glassDim: Double = 0.32 { didSet { save(glassDim, "glassDim") } }
    @Published var accentMode: AccentMode = .artwork { didSet { save(accentMode.rawValue, "accentMode") } }
    @Published var customAccentHex: String = "#FF9F0A" { didSet { save(customAccentHex, "customAccentHex") } }
    @Published var expandedWidth: Double = 820 { didSet { save(expandedWidth, "expandedWidth") } }
    /// How much of its space a module's text and buttons fill. Less leaves room for more.
    @Published var contentZoom: Double = 1 { didSet { save(contentZoom, "contentZoom") } }
    /// Each module keeps the size you give it, instead of one for all.
    @Published var ownSizes = false { didSet { save(ownSizes, "ownSizes") } }
    @Published var moduleSizes: [String: [Double]] = [:] { didSet { save(moduleSizes, "moduleSizes") } }
    /// More room beside the notch for what's going on, on each side.
    @Published var closedRoom: Double = 0 { didSet { save(closedRoom, "closedRoom") } }
    /// The pill that stands in for the notch on screens without one.
    @Published var pillWidth: Double = 180 { didSet { save(pillWidth, "pillWidth") } }
    @Published var cornerRadius: Double = 32 { didSet { save(cornerRadius, "cornerRadius") } }
    @Published var showShadow: Bool = true { didSet { save(showShadow, "showShadow") } }
    @Published var roundedFont: Bool = false { didSet { save(roundedFont, "roundedFont") } }
    @Published var visualizer: VisualizerStyle = .bars { didSet { save(visualizer.rawValue, "visualizer") } }
    @Published var compactArtwork: Bool = true { didSet { save(compactArtwork, "compactArtwork") } }

    // Animation
    @Published var animationStyle: AnimationStyle = .dynamic { didSet { save(animationStyle.rawValue, "animationStyle") } }
    @Published var glowStyle: GlowStyle = .off { didSet { save(glowStyle.rawValue, "glowStyle") } }
    @Published var hoverGrow: Bool = true { didSet { save(hoverGrow, "hoverGrow") } }
    @Published var alertBounce: Bool = true { didSet { save(alertBounce, "alertBounce") } }
    @Published var artworkSpin: Bool = false { didSet { save(artworkSpin, "artworkSpin") } }

    // Tabs
    @Published var enabledTabsRaw: [String] = IslandTab.defaultOn.map(\.rawValue) { didSet { save(enabledTabsRaw, "enabledTabs") } }
    @Published var defaultTab: IslandTab = .home { didSet { save(defaultTab.rawValue, "defaultTab") } }
    @Published var shelfOpenOnDrag: Bool = true { didSet { save(shelfOpenOnDrag, "shelfOpenOnDrag") } }

    // Live activities
    @Published var mediaActivity: Bool = true { didSet { save(mediaActivity, "mediaActivity") } }
    @Published var showPausedMedia: Bool = false { didSet { save(showPausedMedia, "showPausedMedia") } }
    @Published var trackChangeAlert: Bool = true { didSet { save(trackChangeAlert, "trackChangeAlert") } }
    @Published var chargingAlert: Bool = true { didSet { save(chargingAlert, "chargingAlert") } }
    @Published var lowBatteryAlert: Bool = true { didSet { save(lowBatteryAlert, "lowBatteryAlert") } }
    @Published var lowBatteryThreshold: Int = 20 { didSet { save(lowBatteryThreshold, "lowBatteryThreshold") } }
    /// Tells you when the battery has reached this level while charging (0 = never).
    @Published var chargeAlert: Int = 100 { didSet { save(chargeAlert, "chargeAlert") } }
    /// Pauses when your headphones disconnect, instead of carrying on out loud.
    @Published var pauseOnUnplug: Bool = true { didSet { save(pauseOnUnplug, "pauseOnUnplug") } }
    @Published var timerActivity: Bool = true { didSet { save(timerActivity, "timerActivity") } }
    @Published var calendarAlerts: Bool = true { didSet { save(calendarAlerts, "calendarAlerts") } }
    @Published var calendarAlertMinutes: Int = 5 { didSet { save(calendarAlertMinutes, "calendarAlertMinutes") } }
    @Published var shelfBadge: Bool = true { didSet { save(shelfBadge, "shelfBadge") } }

    // HUDs
    @Published var hudVolume: Bool = true { didSet { save(hudVolume, "hudVolume") } }
    @Published var hudCapsLock: Bool = true { didSet { save(hudCapsLock, "hudCapsLock") } }
    @Published var hudBrightness: Bool = true { didSet { save(hudBrightness, "hudBrightness") } }
    @Published var hudDevices: Bool = true { didSet { save(hudDevices, "hudDevices") } }
    /// Swallow the volume/brightness keys so the island's HUD replaces the macOS popup (needs Accessibility).
    @Published var replaceSystemHUD: Bool = false { didSet { save(replaceSystemHUD, "replaceSystemHUD") } }
    /// Read Now Playing from every app through MediaRemote, not just Music, Spotify and the browser extension.
    @Published var systemMedia: Bool = true { didSet { save(systemMedia, "systemMedia") } }
    /// Show a media card on the lock screen while something is playing.
    @Published var lockScreenMedia: Bool = true { didSet { save(lockScreenMedia, "lockScreenMedia") } }
    /// Timer and charging status on the lock screen.
    @Published var lockScreenStatus: Bool = true { didSet { save(lockScreenStatus, "lockScreenStatus") } }
    /// A short padlock animation in the notch when you unlock the Mac.
    @Published var unlockAnimation: Bool = true { didSet { save(unlockAnimation, "unlockAnimation") } }
    /// Shake the pointer while dragging files to summon a floating basket.
    @Published var basketEnabled: Bool = true { didSet { save(basketEnabled, "basketEnabled") } }
    /// 0 firm, 1 normal, 2 light shake.
    @Published var basketSensitivity: Int = 1 { didSet { save(basketSensitivity, "basketSensitivity") } }
    /// Show a heart to love/favourite the current Apple Music track.
    @Published var musicLoveButton: Bool = true { didSet { save(musicLoveButton, "musicLoveButton") } }
    /// New files in this folder go straight onto the shelf (empty = off).
    @Published var shelfWatchFolder: String = "" { didSet { save(shelfWatchFolder, "shelfWatchFolder") } }
    /// One-click commands in the Terminal module.
    @Published var terminalFavorites: [String] = QuickTerminal.defaultFavorites { didSet { save(terminalFavorites, "terminalFavorites") } }

    // Widgets
    @Published var batteryInHeader: Bool = true { didSet { save(batteryInHeader, "batteryInHeader") } }
    @Published var batteryPercent: Bool = true { didSet { save(batteryPercent, "batteryPercent") } }
    @Published var timerPreset1: Int = 5 { didSet { save(timerPreset1, "timerPreset1") } }
    @Published var timerPreset2: Int = 15 { didSet { save(timerPreset2, "timerPreset2") } }
    @Published var timerPreset3: Int = 25 { didSet { save(timerPreset3, "timerPreset3") } }
    @Published var timerSound: String = "Glass" { didSet { save(timerSound, "timerSound") } }
    @Published var pomodoroFocus: Int = 25 { didSet { save(pomodoroFocus, "pomodoroFocus") } }
    @Published var pomodoroShortBreak: Int = 5 { didSet { save(pomodoroShortBreak, "pomodoroShortBreak") } }
    @Published var pomodoroLongBreak: Int = 15 { didSet { save(pomodoroLongBreak, "pomodoroLongBreak") } }
    @Published var pomodoroRounds: Int = 4 { didSet { save(pomodoroRounds, "pomodoroRounds") } }
    @Published var showReminders: Bool = true { didSet { save(showReminders, "showReminders") } }

    // Media
    @Published var preferredPlayer: PreferredPlayer = .auto { didSet { save(preferredPlayer.rawValue, "preferredPlayer") } }
    @Published var showProgress: Bool = true { didSet { save(showProgress, "showProgress") } }
    @Published var artworkGlow: Bool = true { didSet { save(artworkGlow, "artworkGlow") } }

    // Clipboard
    @Published var clipboardLimit: Int = 150 { didSet { save(clipboardLimit, "clipboardLimit") } }
    @Published var clipboardPersist: Bool = false { didSet { save(clipboardPersist, "clipboardPersist") } }
    @Published var clipboardIgnoreConcealed: Bool = true { didSet { save(clipboardIgnoreConcealed, "clipboardIgnoreConcealed") } }
    @Published var clipboardPasteDirectly: Bool = false { didSet { save(clipboardPasteDirectly, "clipboardPasteDirectly") } }
    /// Keep copied images (screenshots, pictures) in the history too.
    @Published var clipboardImages: Bool = true { didSet { save(clipboardImages, "clipboardImages") } }
    /// Take the trackers out of links as they're copied.
    @Published var clipboardCleanLinks: Bool = false { didSet { save(clipboardCleanLinks, "clipboardCleanLinks") } }
    /// Your clipboard tags.
    @Published var clipboardTags: [String] = ["Work", "Personal", "Code"] { didSet { save(clipboardTags, "clipboardTags") } }
    /// Cards tilt in 3D under the pointer.
    @Published var parallax: Bool = true { didSet { save(parallax, "parallax") } }
    /// Pinned shelf files (kept when the shelf is cleared).
    @Published var shelfPinned: [String] = [] { didSet { save(shelfPinned, "shelfPinned") } }
    /// Hover a shelf or basket file for a moment to see a big preview.
    @Published var hoverPeek: Bool = true { didSet { save(hoverPeek, "hoverPeek") } }
    /// Apps that make the island fade away while they're in front.
    @Published var autoHideApps: [String] = [] { didSet { save(autoHideApps, "autoHideApps") } }
    @Published var holdToQuit: Bool = false { didSet { save(holdToQuit, "holdToQuit") } }
    @Published var quitHoldTime: Double = 0.8 { didSet { save(quitHoldTime, "quitHoldTime") } }
    @Published var quitAtOnce: [String] = [] { didSet { save(quitAtOnce, "quitAtOnce") } }
    /// Mask the physical notch with a black bar across the menu bar.
    @Published var hideNotch: Bool = false { didSet { save(hideNotch, "hideNotch") } }
    /// Global shortcuts: ⌃⌥V clipboard, ⌃⌥B baskets, ⌃⌥F shelf.
    @Published var droppyHotKeys: Bool = true { didSet { save(droppyHotKeys, "droppyHotKeys") } }
    /// Collapse baskets to a small pill when you're not using them.
    @Published var basketAutoCollapse: Bool = true { didSet { save(basketAutoCollapse, "basketAutoCollapse") } }
    /// Incognito: pause clipboard history, Screen Time and track pop-ups.
    @Published var incognito: Bool = false { didSet { save(incognito, "incognito") } }
    @Published var snippets: [String] = ["Thanks so much!", "Let me get back to you on this."] { didSet { save(snippets, "snippets") } }

    // Mirror, shortcuts, dictation
    @Published var mirrorFlip: Bool = true { didSet { save(mirrorFlip, "mirrorFlip") } }
    @Published var pinnedShortcuts: [String] = [] { didSet { save(pinnedShortcuts, "pinnedShortcuts") } }
    @Published var dictationAutoCopy: Bool = true { didSet { save(dictationAutoCopy, "dictationAutoCopy") } }
    @Published var dictationOnDevice: Bool = true { didSet { save(dictationOnDevice, "dictationOnDevice") } }

    // Weather & world clocks
    @Published var weatherEnabled: Bool = false { didSet { save(weatherEnabled, "weatherEnabled") } }
    @Published var weatherUseLocation: Bool = true { didSet { save(weatherUseLocation, "weatherUseLocation") } }
    @Published var weatherCity: String = "" { didSet { save(weatherCity, "weatherCity") } }
    @Published var weatherUnit: TemperatureUnit = .localeDefault { didSet { save(weatherUnit.rawValue, "weatherUnit") } }
    @Published var weatherInNotch: Bool = true { didSet { save(weatherInNotch, "weatherInNotch") } }
    @Published var weatherInHeader: Bool = true { didSet { save(weatherInHeader, "weatherInHeader") } }
    @Published var worldClocks: [String] = ["America/New_York", "Europe/London", "Asia/Tokyo"] { didSet { save(worldClocks, "worldClocks") } }

    // Live activities: sports & flights
    @Published var sportsEnabled: Bool = false { didSet { save(sportsEnabled, "sportsEnabled") } }
    @Published var sportsLeague: SportsLeague = .epl { didSet { save(sportsLeague.rawValue, "sportsLeague") } }
    @Published var sportsTeam: String = "" { didSet { save(sportsTeam, "sportsTeam") } }
    @Published var sportsInNotch: Bool = true { didSet { save(sportsInNotch, "sportsInNotch") } }
    @Published var flightNumber: String = "" { didSet { save(flightNumber, "flightNumber") } }

    // Keyboard shortcuts
    @Published var hotKey: HotKeyChoice = .controlOptionSpace { didSet { save(hotKey.rawValue, "hotKey") } }
    @Published var tabHotKeys: Bool = true { didSet { save(tabHotKeys, "tabHotKeys") } }
    @Published var muteHotKey: Bool = true { didSet { save(muteHotKey, "muteHotKey") } }

    // System integrations
    @Published var notificationMirror: Bool = false { didSet { save(notificationMirror, "notificationMirror") } }
    @Published var focusAlerts: Bool = true { didSet { save(focusAlerts, "focusAlerts") } }
    @Published var focusOnShortcut: String = "" { didSet { save(focusOnShortcut, "focusOnShortcut") } }
    @Published var focusOffShortcut: String = "" { didSet { save(focusOffShortcut, "focusOffShortcut") } }
    @Published var browserMedia: Bool = true { didSet { save(browserMedia, "browserMedia") } }
    @Published var micIndicator: Bool = true { didSet { save(micIndicator, "micIndicator") } }
    @Published var airpodsBattery: Bool = true { didSet { save(airpodsBattery, "airpodsBattery") } }
    @Published var downloadActivity: Bool = true { didSet { save(downloadActivity, "downloadActivity") } }
    @Published var downloadsToShelf: Bool = false { didSet { save(downloadsToShelf, "downloadsToShelf") } }
    @Published var screenRecordClicks: Bool = true { didSet { save(screenRecordClicks, "screenRecordClicks") } }
    @Published var screenRecordAudio: Bool = false { didSet { save(screenRecordAudio, "screenRecordAudio") } }

    // Capture (screenshots & screen recording)
    @Published var shotFormat: String = "png" { didSet { save(shotFormat, "shotFormat") } }
    @Published var shotDelay: Int = 0 { didSet { save(shotDelay, "shotDelay") } }
    /// "file", "clipboard" or "both".
    @Published var shotDestination: String = "file" { didSet { save(shotDestination, "shotDestination") } }
    @Published var shotCursor: Bool = false { didSet { save(shotCursor, "shotCursor") } }
    @Published var shotSound: Bool = true { didSet { save(shotSound, "shotSound") } }
    @Published var shotShadow: Bool = true { didSet { save(shotShadow, "shotShadow") } }
    @Published var captureToShelf: Bool = false { didSet { save(captureToShelf, "captureToShelf") } }
    @Published var captureOpenAfter: Bool = false { didSet { save(captureOpenAfter, "captureOpenAfter") } }
    /// "display", "area" or "window".
    @Published var recSource: String = "display" { didSet { save(recSource, "recSource") } }
    @Published var recSystemAudio: Bool = true { didSet { save(recSystemAudio, "recSystemAudio") } }
    @Published var recCursor: Bool = true { didSet { save(recCursor, "recCursor") } }
    @Published var recFPS: Int = 60 { didSet { save(recFPS, "recFPS") } }
    @Published var recHEVC: Bool = true { didSet { save(recHEVC, "recHEVC") } }
    @Published var recCountdown: Bool = true { didSet { save(recCountdown, "recCountdown") } }
    @Published var recExcludeIsland: Bool = true { didSet { save(recExcludeIsland, "recExcludeIsland") } }
    @Published var captureHotKeys: Bool = true { didSet { save(captureHotKeys, "captureHotKeys") } }
    @Published var recentColors: [String] = [] { didSet { save(recentColors, "recentColors") } }

    // Polish
    @Published var hoverStretch: Bool = true { didSet { save(hoverStretch, "hoverStretch") } }
    @Published var alertWobble: Bool = false { didSet { save(alertWobble, "alertWobble") } }
    @Published var autoCheckUpdates: Bool = true { didSet { save(autoCheckUpdates, "autoCheckUpdates") } }

    // MacNotch-style modules
    @Published var tabOrder: [String] = [] { didSet { save(tabOrder, "tabOrder") } }
    @Published var hideFromCapture: Bool = false { didSet { save(hideFromCapture, "hideFromCapture") } }
    @Published var dashboardProfilesData: Data = Data() { didSet { save(dashboardProfilesData, "dashboardProfiles") } }
    @Published var dashboardAutoSwitch: Bool = true { didSet { save(dashboardAutoSwitch, "dashboardAutoSwitch") } }
    @Published var dashboardProfile: String = "Work" { didSet { save(dashboardProfile, "dashboardProfile") } }
    @Published var workStartHour: Int = 9 { didSet { save(workStartHour, "workStartHour") } }
    @Published var workEndHour: Int = 18 { didSet { save(workEndHour, "workEndHour") } }
    @Published var screenTimeEnabled: Bool = true { didSet { save(screenTimeEnabled, "screenTimeEnabled") } }
    @Published var translateTarget: String = Locale.current.language.languageCode?.identifier == "en" ? "es" : "en" { didSet { save(translateTarget, "translateTarget") } }
    @Published var aiCodingEnabled: Bool = true { didSet { save(aiCodingEnabled, "aiCodingEnabled") } }
    @Published var aiCodingAlerts: Bool = true { didSet { save(aiCodingAlerts, "aiCodingAlerts") } }
    /// Claude Code's questions can be answered in the notch.
    @Published var agentAnswers: Bool = false { didSet { save(agentAnswers, "agentAnswers") } }
    /// Minutes a day for each app (by bundle identifier).
    @Published var appLimits: [String: Int] = [:] { didSet { save(appLimits, "appLimits") } }
    /// ⌃⌥ with the arrow keys moves the window you're working in.
    @Published var windowKeys: Bool = true { didSet { save(windowKeys, "windowKeys") } }
    /// ⌃⌥K opens a line to type on.
    /// The black swells where the pointer is while it's behind the camera.
    @Published var pointerSwell: Bool = true { didSet { save(pointerSwell, "pointerSwell") } }
    @Published var searchKey: SearchKey = .controlOptionK { didSet { save(searchKey.rawValue, "searchKey") } }
    /// Search looks for files, too (by asking Spotlight).
    @Published var searchFiles: Bool = true { didSet { save(searchFiles, "searchFiles") } }
    @Published var searchApps: Bool = true { didSet { save(searchApps, "searchApps") } }
    @Published var codeHostingEnabled: Bool = false { didSet { save(codeHostingEnabled, "codeHostingEnabled") } }
    @Published var dropActions: [String] = ["shelf", "airdrop", "zip", "jpeg"] { didSet { save(dropActions, "dropActions") } }
    /// The ring of formats while files are dragged to the notch.
    @Published var dropRing: Bool = true { didSet { save(dropRing, "dropRing") } }
    /// Your own first rings, by kind of file. A kind that isn't in here has the usual one.
    @Published var ringTint: RingTint = .kind { didSet { save(ringTint.rawValue, "ringTint") } }
    @Published var bigRing: Bool = false { didSet { save(bigRing, "bigRing") } }
    @Published var ringLayout: [String: [String]] = [:] { didSet { save(ringLayout, "ringLayout") } }
    @Published var convertQuality: Double = 0.9 { didSet { save(convertQuality, "convertQuality") } }
    /// 0: pictures keep their size.
    @Published var convertLongSide: Int = 0 { didSet { save(convertLongSide, "convertLongSide") } }
    @Published var convertToShelf: Bool = false { didSet { save(convertToShelf, "convertToShelf") } }
    @Published var watermark: String = "CONFIDENTIAL" { didSet { save(watermark, "watermark") } }
    @Published var moveFolder: String = "" { didSet { save(moveFolder, "moveFolder") } }
    @Published var snapEnabled: Bool = false { didSet { save(snapEnabled, "snapEnabled") } }
    @Published var eventCountdown: Bool = true { didSet { save(eventCountdown, "eventCountdown") } }
    /// Your favourite apps, by where they are. Until you choose some it's these four in the Dashboard, and your Dock everywhere else.
    @Published var pinnedApps: [String] = usualApps { didSet { save(pinnedApps, "pinnedApps") } }
    static let usualApps = ["/Applications/Safari.app", "/System/Applications/Mail.app", "/System/Applications/Messages.app", "/System/Applications/Notes.app"]
    var ownApps: [String] { pinnedApps == Self.usualApps ? [] : pinnedApps }

    // Visualizer, activity priority, system notifications
    @Published var visualizerReactive: Bool = true { didSet { save(visualizerReactive, "visualizerReactive") } }
    @Published var activityPriority: [String] = [] { didSet { save(activityPriority, "activityPriority") } }
    @Published var systemNotifications: Bool = false { didSet { save(systemNotifications, "systemNotifications") } }
    @Published var notifyKinds: [String] = ["timers", "agent", "calendar", "reviews", "battery"] { didSet { save(notifyKinds, "notifyKinds") } }

    // Battery & performance
    @Published var visualizerAnimation: VisualizerAnimation = .always { didSet { save(visualizerAnimation.rawValue, "visualizerAnimation") } }
    @Published var lowPowerReduce: Bool = true { didSet { save(lowPowerReduce, "lowPowerReduce") } }
    @Published var statsInterval: Double = 2 { didSet { save(statsInterval, "statsInterval") } }

    // Mirror
    @Published var mirrorShape: MirrorShape = .rounded { didSet { save(mirrorShape.rawValue, "mirrorShape") } }
    @Published var mirrorSize: Double = 170 { didSet { save(mirrorSize, "mirrorSize") } }
    @Published var mirrorFilter: MirrorFilter = .none { didSet { save(mirrorFilter.rawValue, "mirrorFilter") } }
    @Published var mirrorZoom: Double = 1 { didSet { save(mirrorZoom, "mirrorZoom") } }
    @Published var mirrorRingLight: Bool = false { didSet { save(mirrorRingLight, "mirrorRingLight") } }
    @Published var mirrorRingIntensity: Double = 0.7 { didSet { save(mirrorRingIntensity, "mirrorRingIntensity") } }
    @Published var mirrorBorder: Bool = true { didSet { save(mirrorBorder, "mirrorBorder") } }
    @Published var mirrorExposure: Double = 0 { didSet { save(mirrorExposure, "mirrorExposure") } }
    @Published var mirrorGrid: Bool = false { didSet { save(mirrorGrid, "mirrorGrid") } }
    @Published var cameraDeviceID: String = "" { didSet { save(cameraDeviceID, "cameraDeviceID") } }
    @Published var cameraMode: CameraMode = .photo { didSet { save(cameraMode.rawValue, "cameraMode") } }
    @Published var cameraTimer: Int = 0 { didSet { save(cameraTimer, "cameraTimer") } }
    @Published var cameraFlash: Bool = true { didSet { save(cameraFlash, "cameraFlash") } }
    @Published var cameraSound: Bool = true { didSet { save(cameraSound, "cameraSound") } }
    @Published var photoFormat: PhotoFormat = .jpeg { didSet { save(photoFormat.rawValue, "photoFormat") } }
    @Published var photoCopyToClipboard: Bool = false { didSet { save(photoCopyToClipboard, "photoCopyToClipboard") } }
    @Published var recordAudio: Bool = true { didSet { save(recordAudio, "recordAudio") } }
    @Published var cameraQuality: CameraQuality = .hd720 { didSet { save(cameraQuality.rawValue, "cameraQuality") } }
    @Published var photoFolder: String = "" { didSet { save(photoFolder, "photoFolder") } }
    @Published var videoFolder: String = "" { didSet { save(videoFolder, "videoFolder") } }

    // Motion & layout
    @Published var tabTransition: TabTransition = .depth { didSet { save(tabTransition.rawValue, "tabTransition") } }
    @Published var ambientLight: Bool = true { didSet { save(ambientLight, "ambientLight") } }
    @Published var contentEntrance: ContentEntrance = .materialize { didSet { save(contentEntrance.rawValue, "contentEntrance") } }
    @Published var tabIndicator: TabIndicator = .glass { didSet { save(tabIndicator.rawValue, "tabIndicator") } }
    @Published var idleBreathing: Bool = false { didSet { save(idleBreathing, "idleBreathing") } }
    @Published var glowIntensity: Double = 1 { didSet { save(glowIntensity, "glowIntensity") } }
    @Published var contentHeight: Double = 140 { didSet { save(contentHeight, "contentHeight") } }

    // Teleprompter
    @Published var teleprompterScripts: [String] = [Preferences.sampleScript] { didSet { save(teleprompterScripts, "teleprompterScripts") } }
    @Published var teleprompterIndex: Int = 0 { didSet { save(teleprompterIndex, "teleprompterIndex") } }
    @Published var tpSpeed: Double = 40 { didSet { save(tpSpeed, "tpSpeed") } }
    @Published var tpFontSize: Double = 22 { didSet { save(tpFontSize, "tpFontSize") } }
    @Published var tpMirror: Bool = false { didSet { save(tpMirror, "tpMirror") } }
    @Published var tpCenter: Bool = false { didSet { save(tpCenter, "tpCenter") } }
    @Published var tpCountdown: Int = 3 { didSet { save(tpCountdown, "tpCountdown") } }
    @Published var tpLoop: Bool = false { didSet { save(tpLoop, "tpLoop") } }
    @Published var tpKeepOpen: Bool = true { didSet { save(tpKeepOpen, "tpKeepOpen") } }
    @Published var tpHeight: Double = 150 { didSet { save(tpHeight, "tpHeight") } }
    @Published var tpReadingLine: Bool = true { didSet { save(tpReadingLine, "tpReadingLine") } }

    // Lyrics
    /// Alerts drop down from the notch as a card instead of squeezing in beside it.
    @Published var alertCards: Bool = true { didSet { save(alertCards, "alertCards") } }
    /// The line being sung, under the closed notch.
    @Published var closedLyrics: Bool = false { didSet { save(closedLyrics, "closedLyrics") } }
    @Published var closedTitle: Bool = false { didSet { save(closedTitle, "closedTitle") } }
    @Published var showLyrics: Bool = true { didSet { save(showLyrics, "showLyrics") } }
    @Published var lyricsStyle: LyricsStyle = .threeLines { didSet { save(lyricsStyle.rawValue, "lyricsStyle") } }
    @Published var lyricsGlow: Bool = true { didSet { save(lyricsGlow, "lyricsGlow") } }

    // Gestures
    @Published var swipeTabs: Bool = true { didSet { save(swipeTabs, "swipeTabs") } }
    @Published var swipeReversed: Bool = false { didSet { save(swipeReversed, "swipeReversed") } }
    @Published var swipeSensitivity: Double = 1 { didSet { save(swipeSensitivity, "swipeSensitivity") } }
    @Published var wrapTabs: Bool = false { didSet { save(wrapTabs, "wrapTabs") } }
    @Published var scrollToOpen: Bool = true { didSet { save(scrollToOpen, "scrollToOpen") } }
    @Published var swipeTrack: Bool = true { didSet { save(swipeTrack, "swipeTrack") } }
    @Published var hoverControls: Bool = true { didSet { save(hoverControls, "hoverControls") } }
    @Published var tabHaptics: Bool = true { didSet { save(tabHaptics, "tabHaptics") } }
    @Published var swipeStyle: SwipeStyle = .continuous { didSet { save(swipeStyle.rawValue, "swipeStyle") } }
    @Published var swipeMomentum: Bool = true { didSet { save(swipeMomentum, "swipeMomentum") } }
    @Published var rememberTab: Bool = true { didSet { save(rememberTab, "rememberTab") } }

    // MARK: Derived

    var timerPresets: [Int] { [timerPreset1, timerPreset2, timerPreset3] }

    /// Where photos and videos are saved (default: Pictures/NotchIsland and Movies/NotchIsland).
    var photoFolderURL: URL {
        if !photoFolder.isEmpty { return URL(fileURLWithPath: photoFolder, isDirectory: true) }
        let base = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Pictures")
        return base.appendingPathComponent("NotchIsland", isDirectory: true)
    }

    var videoFolderURL: URL {
        if !videoFolder.isEmpty { return URL(fileURLWithPath: videoFolder, isDirectory: true) }
        let base = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies")
        return base.appendingPathComponent("NotchIsland", isDirectory: true)
    }

    // Menu bar features, as they apply (all off when the master switch is off).
    var effectiveOpenFromNotchOnly: Bool { menuBarFriendly && openFromNotchOnly }
    var effectiveYieldToMenuBar: Bool { menuBarFriendly && yieldToMenuBar }
    var effectivePassThroughKey: PassThroughKey { menuBarFriendly ? passThroughKey : .none }

    static let sampleScript = """
    Welcome to the NotchIsland teleprompter.

    Your script scrolls right under the camera, so you can read it while looking almost straight into the lens.

    Press play to start. Swipe up or down with two fingers to move through the text, and use the tortoise and the hare to change the speed.

    Click the pencil to write your own script, or to paste one.
    """
    /// What it said before the buttons changed.
    private static let oldSample = sampleScript
        .replacingOccurrences(of: "the tortoise and the hare", with: "the plus and minus buttons")
        .replacingOccurrences(of: "Click the pencil to write your own script, or to paste one.", with: "Paste your own script with the Paste button, or write and manage scripts in Settings → Teleprompter.")

    var currentScriptIndex: Int { min(max(teleprompterIndex, 0), max(teleprompterScripts.count - 1, 0)) }
    var currentScript: String { teleprompterScripts.isEmpty ? "" : teleprompterScripts[currentScriptIndex] }

    static func scriptTitle(_ script: String) -> String {
        let first = script.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        if first.isEmpty { return "Untitled script" }
        return first.count > 40 ? String(first.prefix(40)) + "…" : first
    }

    /// Every module in your chosen order (new modules go at the end).
    var orderedTabs: [IslandTab] {
        let ordered = tabOrder.compactMap(IslandTab.init(rawValue:))
        return ordered + IslandTab.standardOrder.filter { !ordered.contains($0) }
    }

    var enabledTabs: [IslandTab] {
        orderedTabs.filter { $0 == .home || enabledTabsRaw.contains($0.rawValue) }
    }

    func moveTabs(from source: IndexSet, to destination: Int) {
        var order = orderedTabs
        order.move(fromOffsets: source, toOffset: destination)
        tabOrder = order.map(\.rawValue)
    }

    func isEnabled(_ tab: IslandTab) -> Bool { tab == .home || enabledTabsRaw.contains(tab.rawValue) }

    func setEnabled(_ tab: IslandTab, _ on: Bool) {
        var set = enabledTabsRaw.filter { $0 != tab.rawValue }
        if on { set.append(tab.rawValue) }
        enabledTabsRaw = set
        if !on && defaultTab == tab { defaultTab = .home }
    }

    func binding(for tab: IslandTab) -> Binding<Bool> {
        Binding(get: { self.isEnabled(tab) }, set: { self.setEnabled(tab, $0) })
    }

    private init() {
        load()
    }

    // MARK: Backup

    /// Every setting as a file you can keep or take to another Mac. (Tokens live in the Keychain, not here, and
    /// neither do clipboard history, notes or shelf files.)
    func export() -> Data? {
        guard let id = Bundle.main.bundleIdentifier, var all = UserDefaults.standard.persistentDomain(forName: id) else { return nil }
        for key in all.keys where key.hasPrefix("NS") || key.hasPrefix("Apple") || Self.personalKeys.contains(key) { all[key] = nil }
        return try? PropertyListSerialization.data(fromPropertyList: all, format: .xml, options: 0)
    }

    /// Puts a backup's settings in place. False if the file isn't one.
    func restore(from data: Data) -> Bool {
        guard let all = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              all["knownTabs"] != nil || all["enabledTabs"] != nil || all["islandStyle"] != nil else { return false }
        for (key, value) in all where !Self.personalKeys.contains(key) { UserDefaults.standard.set(value, forKey: key) }
        load()
        return true
    }

    /// Personal data and bookkeeping that doesn't belong in a settings file.
    private static let personalKeys: Set<String> = ["shelfItems", "shelfPinned", "focusLog", "screenTimeLog", "lastTab", "whatsNewSeen", "hasLaunchedBefore",
                                                 "teleprompterScripts", "snippets", "recentColors", "morningShown", "lyricShifts", "permissionsBuild", "lastPlayer", "convertRecent", "toolbox"]

    /// Restores every setting to its default value.
    func reset() {
        if let id = Bundle.main.bundleIdentifier {
            let keep = UserDefaults.standard.object(forKey: "hasLaunchedBefore")
            UserDefaults.standard.removePersistentDomain(forName: id)
            if let keep { UserDefaults.standard.set(keep, forKey: "hasLaunchedBefore") }
        }
        load()
    }

    private func load() {
        isLoading = true
        defer { isLoading = false }
        let d = UserDefaults.standard
        func v<T>(_ key: String, _ fallback: T) -> T { d.object(forKey: key) as? T ?? fallback }
        func e<E: RawRepresentable>(_ key: String, _ fallback: E) -> E where E.RawValue == String {
            E(rawValue: d.string(forKey: key) ?? "") ?? fallback
        }

        openMode = e("openMode", OpenMode.hover)
        hoverDelay = v("hoverDelay", 0.12)
        closeDelay = v("closeDelay", 0.35)
        haptics = v("haptics", true)
        islandEnabled = v("islandEnabled", true)
        showMenuBarIcon = v("showMenuBarIcon", true)
        showInFullScreen = v("showInFullScreen", true)
        displayChoice = e("displayChoice", DisplayChoice.builtIn)
        menuBarFriendly = v("menuBarFriendly", true)
        activityBubble = v("activityBubble", true)
        noNotchPill = v("noNotchPill", false)
        floatingPill = v("floatingPill", true)
        mouseWheel = v("mouseWheel", true)
        mouseDrag = v("mouseDrag", true)
        mouseButtons = v("mouseButtons", true)
        hoverIntent = v("hoverIntent", true)
        openFromNotchOnly = v("openFromNotchOnly", true)
        yieldToMenuBar = v("yieldToMenuBar", true)
        passThroughKey = e("passThroughKey", PassThroughKey.command)

        assistantEnabled = v("assistantEnabled", true)
        holdToSpeak = v("holdToSpeak", true)
        accessoryAlerts = v("accessoryAlerts", true)
        networkAlerts = v("networkAlerts", true)
        driveAlerts = v("driveAlerts", true)
        installOffers = v("installOffers", true)
        desktopAlerts = v("desktopAlerts", true)
        rainAlerts = v("rainAlerts", true)
        morningBrief = v("morningBrief", true)
        focusShield = v("focusShield", false)
        focusBlocked = v("focusBlocked", [String]())
        animationSpeed = v("animationSpeed", 1.0)
        tpFollowVoice = v("tpFollowVoice", false)
        lyricsSweep = v("lyricsSweep", true)
        shelfRecents = v("shelfRecents", false)
        lockPlayerSize = e("lockPlayerSize", v("lockScreenLarge", true) ? LockPlayerSize.full : .compact)
        lockBackground = e("lockBackground", LockBackground.wallpaper)
        lockLyrics = v("lockLyrics", true)
        desktopBackground = v("desktopBackground", false)
        recordScene = e("recordScene", RecordScene.day)
        sceneFollows = v("sceneFollows", false)
        sceneWorn = v("sceneWorn", true)
        sceneCalm = v("sceneCalm", false)
        sceneClicks = v("sceneClicks", true)
        sceneCrackle = v("sceneCrackle", 0.0)
        sceneFraming = e("sceneFraming", SceneFraming.wide)
        sceneSeeThrough = v("sceneSeeThrough", false)
        sceneSize = v("sceneSize", 0.7)
        sceneTitle = v("sceneTitle", true)
        sceneLyrics = v("sceneLyrics", [String: String]())
        scenePhoto = v("scenePhoto", "")
        sceneHiddenDisplays = v("sceneHiddenDisplays", [String]())
        snow = v("snow", false)
        lockScreenEvent = v("lockScreenEvent", true)

        islandStyle = e("islandStyle", IslandStyle.clear)
        glassDim = v("glassDim", 0.32)
        // 7.13: the old "Liquid Glass" was meant to be see-through; move it to the clear glass (once).
        if !d.bool(forKey: "clearGlass713") {
            d.set(true, forKey: "clearGlass713")
            if islandStyle == .glass {
                islandStyle = .clear
                d.set(IslandStyle.clear.rawValue, forKey: "islandStyle")
            }
        }
        accentMode = e("accentMode", AccentMode.artwork)
        customAccentHex = v("customAccentHex", "#FF9F0A")
        expandedWidth = v("expandedWidth", 820.0)
        contentZoom = v("contentZoom", 1.0)
        ownSizes = v("ownSizes", false)
        moduleSizes = v("moduleSizes", [String: [Double]]())
        closedRoom = v("closedRoom", 0.0)
        pillWidth = v("pillWidth", 180.0)
        cornerRadius = v("cornerRadius", 32.0)
        showShadow = v("showShadow", true)
        roundedFont = v("roundedFont", false)
        visualizer = e("visualizer", VisualizerStyle.bars)
        compactArtwork = v("compactArtwork", true)

        animationStyle = e("animationStyle", AnimationStyle.dynamic)
        glowStyle = e("glowStyle", GlowStyle.off)
        hoverGrow = v("hoverGrow", true)
        alertBounce = v("alertBounce", true)
        artworkSpin = v("artworkSpin", false)

        enabledTabsRaw = v("enabledTabs", IslandTab.defaultOn.map(\.rawValue))
        // One-time migration: the Timer tab is new in 3.1, so switch it on for existing setups.
        if !d.bool(forKey: "migratedTimerTab") {
            if !enabledTabsRaw.contains(IslandTab.timer.rawValue) {
                enabledTabsRaw.insert(IslandTab.timer.rawValue, at: min(1, enabledTabsRaw.count))
                d.set(enabledTabsRaw, forKey: "enabledTabs")
            }
            d.set(true, forKey: "migratedTimerTab")
        }
        // Any tab added in an update is switched on once for existing setups.
        // (Setups from before this list existed knew every tab except World and Notes.)
        var known = Set(d.stringArray(forKey: "knownTabs") ?? [])
        if known.isEmpty && d.object(forKey: "enabledTabs") != nil {
            known = Set(IslandTab.allCases.map(\.rawValue)).subtracting([IslandTab.world.rawValue, IslandTab.notes.rawValue])
        }
        if !known.isEmpty {
            let fresh = IslandTab.defaultOn.map(\.rawValue).filter { !known.contains($0) && !enabledTabsRaw.contains($0) }
            if !fresh.isEmpty {
                enabledTabsRaw.append(contentsOf: fresh)
                d.set(enabledTabsRaw, forKey: "enabledTabs")
            }
        }
        d.set(IslandTab.allCases.map(\.rawValue), forKey: "knownTabs")
        // New in 11: a shorter row. Only for those who never chose theirs, and what they'd added themselves stays.
        if !d.bool(forKey: "tidyRow") {
            let now = Set(enabledTabsRaw.compactMap(IslandTab.init(rawValue:)))
            if now.isSuperset(of: IslandTab.oldDefault) {
                let added = IslandTab.allCases.filter { now.contains($0) && !IslandTab.oldDefault.contains($0) && !IslandTab.defaultOn.contains($0) }
                enabledTabsRaw = (IslandTab.defaultOn + added).map(\.rawValue)
                d.set(enabledTabsRaw, forKey: "enabledTabs")
            }
            d.set(true, forKey: "tidyRow")
        }
        // Before 11.1 the island was wider than its setting said, as wide as the row of icons needed. It stays as you know it.
        if !d.bool(forKey: "sizeIsTrue") {
            expandedWidth = min(max(expandedWidth, 314 + 52 * Double(enabledTabsRaw.count)), 1000)
            d.set(expandedWidth, forKey: "expandedWidth")
            d.set(true, forKey: "sizeIsTrue")
        }
        defaultTab = e("defaultTab", IslandTab.home)
        shelfOpenOnDrag = v("shelfOpenOnDrag", true)

        mediaActivity = v("mediaActivity", true)
        showPausedMedia = v("showPausedMedia", false)
        trackChangeAlert = v("trackChangeAlert", true)
        chargingAlert = v("chargingAlert", true)
        lowBatteryAlert = v("lowBatteryAlert", true)
        lowBatteryThreshold = v("lowBatteryThreshold", 20)
        chargeAlert = v("chargeAlert", 100)
        pauseOnUnplug = v("pauseOnUnplug", true)
        timerActivity = v("timerActivity", true)
        calendarAlerts = v("calendarAlerts", true)
        calendarAlertMinutes = v("calendarAlertMinutes", 5)
        shelfBadge = v("shelfBadge", true)

        hudVolume = v("hudVolume", true)
        hudCapsLock = v("hudCapsLock", true)
        hudBrightness = v("hudBrightness", true)
        hudDevices = v("hudDevices", true)
        replaceSystemHUD = v("replaceSystemHUD", false)
        systemMedia = v("systemMedia", true)
        lockScreenMedia = v("lockScreenMedia", true)
        basketEnabled = v("basketEnabled", true)
        lockScreenStatus = v("lockScreenStatus", true)
        unlockAnimation = v("unlockAnimation", true)
        basketSensitivity = v("basketSensitivity", 1)
        musicLoveButton = v("musicLoveButton", true)
        terminalFavorites = v("terminalFavorites", QuickTerminal.defaultFavorites)
        shelfWatchFolder = v("shelfWatchFolder", "")

        batteryInHeader = v("batteryInHeader", true)
        batteryPercent = v("batteryPercent", true)
        timerPreset1 = v("timerPreset1", 5)
        timerPreset2 = v("timerPreset2", 15)
        timerPreset3 = v("timerPreset3", 25)
        timerSound = v("timerSound", "Glass")
        pomodoroFocus = v("pomodoroFocus", 25)
        pomodoroShortBreak = v("pomodoroShortBreak", 5)
        pomodoroLongBreak = v("pomodoroLongBreak", 15)
        pomodoroRounds = v("pomodoroRounds", 4)
        showReminders = v("showReminders", true)

        preferredPlayer = e("preferredPlayer", PreferredPlayer.auto)
        showProgress = v("showProgress", true)
        artworkGlow = v("artworkGlow", true)

        clipboardLimit = v("clipboardLimit", 150)
        clipboardPersist = v("clipboardPersist", false)
        clipboardIgnoreConcealed = v("clipboardIgnoreConcealed", true)
        clipboardPasteDirectly = v("clipboardPasteDirectly", false)
        clipboardImages = v("clipboardImages", true)
        clipboardCleanLinks = v("clipboardCleanLinks", false)
        clipboardTags = v("clipboardTags", ["Work", "Personal", "Code"])
        incognito = v("incognito", false)
        parallax = v("parallax", true)
        shelfPinned = v("shelfPinned", [String]())
        hoverPeek = v("hoverPeek", true)
        autoHideApps = v("autoHideApps", [String]())
        holdToQuit = v("holdToQuit", false)
        quitHoldTime = v("quitHoldTime", 0.8)
        quitAtOnce = v("quitAtOnce", [String]())
        hideNotch = v("hideNotch", false)
        droppyHotKeys = v("droppyHotKeys", true)
        basketAutoCollapse = v("basketAutoCollapse", true)
        snippets = v("snippets", ["Thanks so much!", "Let me get back to you on this."])

        mirrorFlip = v("mirrorFlip", true)
        pinnedShortcuts = v("pinnedShortcuts", [String]())
        dictationAutoCopy = v("dictationAutoCopy", true)
        dictationOnDevice = v("dictationOnDevice", true)

        visualizerAnimation = e("visualizerAnimation", VisualizerAnimation.always)
        lowPowerReduce = v("lowPowerReduce", true)
        statsInterval = v("statsInterval", 2.0)

        visualizerReactive = v("visualizerReactive", true)
        activityPriority = v("activityPriority", [String]())
        systemNotifications = v("systemNotifications", false)
        notifyKinds = v("notifyKinds", ["timers", "agent", "calendar", "reviews", "battery"])
        tabOrder = v("tabOrder", [String]())
        hideFromCapture = v("hideFromCapture", false)
        dashboardProfilesData = v("dashboardProfiles", Data())
        dashboardAutoSwitch = v("dashboardAutoSwitch", true)
        dashboardProfile = v("dashboardProfile", "Work")
        workStartHour = v("workStartHour", 9)
        workEndHour = v("workEndHour", 18)
        screenTimeEnabled = v("screenTimeEnabled", true)
        translateTarget = v("translateTarget", Locale.current.language.languageCode?.identifier == "en" ? "es" : "en")
        aiCodingEnabled = v("aiCodingEnabled", true)
        aiCodingAlerts = v("aiCodingAlerts", true)
        agentAnswers = v("agentAnswers", false)
        appLimits = v("appLimits", [String: Int]())
        windowKeys = v("windowKeys", true)
        pointerSwell = v("pointerSwell", true)
        // (Until 12.0 it was only on or off.)
        searchKey = e("searchKey", v("typeKey", true) ? SearchKey.controlOptionK : .none)
        searchFiles = v("searchFiles", true)
        searchApps = v("searchApps", true)
        codeHostingEnabled = v("codeHostingEnabled", false)
        dropActions = v("dropActions", ["shelf", "airdrop", "zip", "jpeg"])
        dropRing = v("dropRing", true)
        ringLayout = v("ringLayout", [String: [String]]())
        ringTint = e("ringTint", .kind)
        bigRing = v("bigRing", false)
        convertQuality = v("convertQuality", 0.9)
        convertLongSide = v("convertLongSide", 0)
        convertToShelf = v("convertToShelf", false)
        watermark = v("watermark", "CONFIDENTIAL")
        moveFolder = v("moveFolder", "")
        snapEnabled = v("snapEnabled", false)
        eventCountdown = v("eventCountdown", true)
        pinnedApps = v("pinnedApps", Self.usualApps)

        weatherEnabled = v("weatherEnabled", false)
        weatherUseLocation = v("weatherUseLocation", true)
        weatherCity = v("weatherCity", "")
        weatherUnit = e("weatherUnit", TemperatureUnit.localeDefault)
        weatherInNotch = v("weatherInNotch", true)
        weatherInHeader = v("weatherInHeader", true)
        worldClocks = v("worldClocks", ["America/New_York", "Europe/London", "Asia/Tokyo"])

        sportsEnabled = v("sportsEnabled", false)
        sportsLeague = e("sportsLeague", SportsLeague.epl)
        sportsTeam = v("sportsTeam", "")
        sportsInNotch = v("sportsInNotch", true)
        flightNumber = v("flightNumber", "")

        hotKey = e("hotKey", HotKeyChoice.controlOptionSpace)
        tabHotKeys = v("tabHotKeys", true)
        muteHotKey = v("muteHotKey", true)

        notificationMirror = v("notificationMirror", false)
        focusAlerts = v("focusAlerts", true)
        focusOnShortcut = v("focusOnShortcut", "")
        focusOffShortcut = v("focusOffShortcut", "")
        browserMedia = v("browserMedia", true)
        micIndicator = v("micIndicator", true)
        airpodsBattery = v("airpodsBattery", true)
        downloadActivity = v("downloadActivity", true)
        downloadsToShelf = v("downloadsToShelf", false)
        screenRecordClicks = v("screenRecordClicks", true)
        screenRecordAudio = v("screenRecordAudio", false)
        shotFormat = v("shotFormat", "png")
        shotDelay = v("shotDelay", 0)
        shotDestination = v("shotDestination", "file")
        shotCursor = v("shotCursor", false)
        shotSound = v("shotSound", true)
        shotShadow = v("shotShadow", true)
        captureToShelf = v("captureToShelf", false)
        captureOpenAfter = v("captureOpenAfter", false)
        recSource = v("recSource", "display")
        recSystemAudio = v("recSystemAudio", true)
        recCursor = v("recCursor", true)
        recFPS = v("recFPS", 60)
        recHEVC = v("recHEVC", true)
        recCountdown = v("recCountdown", true)
        recExcludeIsland = v("recExcludeIsland", true)
        captureHotKeys = v("captureHotKeys", true)
        recentColors = v("recentColors", [String]())

        hoverStretch = v("hoverStretch", true)
        alertWobble = v("alertWobble", false)
        autoCheckUpdates = v("autoCheckUpdates", true)
        mirrorShape = e("mirrorShape", MirrorShape.rounded)
        mirrorSize = v("mirrorSize", 170.0)
        mirrorFilter = e("mirrorFilter", MirrorFilter.none)
        mirrorZoom = v("mirrorZoom", 1.0)
        mirrorRingLight = v("mirrorRingLight", false)
        mirrorRingIntensity = v("mirrorRingIntensity", 0.7)
        mirrorBorder = v("mirrorBorder", true)
        mirrorExposure = v("mirrorExposure", 0.0)
        mirrorGrid = v("mirrorGrid", false)
        cameraDeviceID = v("cameraDeviceID", "")
        cameraMode = e("cameraMode", CameraMode.photo)
        cameraTimer = v("cameraTimer", 0)
        cameraFlash = v("cameraFlash", true)
        cameraSound = v("cameraSound", true)
        photoFormat = e("photoFormat", PhotoFormat.jpeg)
        photoCopyToClipboard = v("photoCopyToClipboard", false)
        recordAudio = v("recordAudio", true)
        cameraQuality = e("cameraQuality", CameraQuality.hd720)
        photoFolder = v("photoFolder", "")
        videoFolder = v("videoFolder", "")

        tabTransition = e("tabTransition", TabTransition.depth)
        contentEntrance = e("contentEntrance", ContentEntrance.materialize)
        ambientLight = v("ambientLight", true)
        // 7.3: move anyone still on the old default motion to the new, smoother one (once).
        if !d.bool(forKey: "motionUpgrade73") {
            d.set(true, forKey: "motionUpgrade73")
            if animationStyle == .bouncy { animationStyle = .dynamic }
            if tabTransition == .slide { tabTransition = .depth }
            if contentEntrance == .rise { contentEntrance = .materialize }
        }
        tabIndicator = e("tabIndicator", TabIndicator.glass)
        idleBreathing = v("idleBreathing", false)
        glowIntensity = v("glowIntensity", 1.0)
        contentHeight = v("contentHeight", 140.0)

        teleprompterScripts = v("teleprompterScripts", [Preferences.sampleScript]).map { $0 == Preferences.oldSample ? Preferences.sampleScript : $0 }
        if teleprompterScripts.isEmpty { teleprompterScripts = [""] }
        teleprompterIndex = v("teleprompterIndex", 0)
        tpSpeed = v("tpSpeed", 40.0)
        tpFontSize = v("tpFontSize", 22.0)
        tpMirror = v("tpMirror", false)
        tpCenter = v("tpCenter", false)
        tpCountdown = v("tpCountdown", 3)
        tpLoop = v("tpLoop", false)
        tpKeepOpen = v("tpKeepOpen", true)
        tpHeight = v("tpHeight", 150.0)
        tpReadingLine = v("tpReadingLine", true)

        alertCards = v("alertCards", true)
        closedLyrics = v("closedLyrics", false)
        closedTitle = v("closedTitle", false)
        showLyrics = v("showLyrics", true)
        lyricsStyle = e("lyricsStyle", LyricsStyle.threeLines)
        lyricsGlow = v("lyricsGlow", true)

        swipeTabs = v("swipeTabs", true)
        swipeReversed = v("swipeReversed", false)
        swipeSensitivity = v("swipeSensitivity", 1.0)
        wrapTabs = v("wrapTabs", false)
        scrollToOpen = v("scrollToOpen", true)
        swipeTrack = v("swipeTrack", true)
        hoverControls = v("hoverControls", true)
        tabHaptics = v("tabHaptics", true)
        swipeStyle = e("swipeStyle", SwipeStyle.continuous)
        swipeMomentum = v("swipeMomentum", true)
        rememberTab = v("rememberTab", true)
    }
}
