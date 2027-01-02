import AppKit
import ImageIO

struct NowPlaying: Equatable {
    enum Source: String, CaseIterable {
        case spotify, music, browser
        /// Any other app, read system-wide through MediaRemote (Safari, Chrome, Podcasts, TV, VLC…).
        case system

        var appName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            case .browser: return "Browser"
            case .system: return "Media"
            }
        }

        var bundleID: String? {
            switch self {
            case .spotify: return "com.spotify.client"
            case .music: return "com.apple.Music"
            case .browser, .system: return nil
            }
        }

        /// Apps queried with AppleScript (the browser reports through the extension instead).
        static let appleScriptSources: [Source] = [.spotify, .music]

        /// (One that has only been started so that macOS can ask about it doesn't count. It's about to quit again.)
        func isRunning() -> Bool {
            guard let bundleID, bundleID != Front.guest else { return false }
            return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        }
    }

    var source: Source
    var title: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var duration: Double
    var position: Double
    var artworkURL: String
    var shuffle = false
    var repeatMode: RepeatMode = .off
    /// Apple Music: the track is favourited (loved).
    var loved = false
    /// For browser playback: the site, e.g. "YouTube". For system playback: the app's name.
    var site = ""
    /// For system playback: the app that is playing.
    var appBundleID = ""
    /// Still open, but macOS has moved on to another player and no longer says how this one is doing.
    var isAside = false

    var sourceLabel: String {
        switch source {
        case .browser: return site.isEmpty ? "Browser" : site
        case .system: return site.isEmpty ? "Media" : site
        default: return source.appName
        }
    }
    /// The app to bring forward when the source badge is clicked.
    var appID: String? { source.bundleID ?? (appBundleID.isEmpty ? nil : appBundleID) }
    /// What the player says it can do (nil when it doesn't say).
    var abilities: Set<Int>?
    private func can(_ command: SystemNowPlaying.Command) -> Bool { abilities.map { $0.isEmpty || $0.contains(command.rawValue) } ?? true }
    /// Too long for a song: a film, an episode or a talk.
    var isFilm: Bool { duration >= 1500 && (source == .system || source == .browser) }
    /// The line under the title. A film says when it will be over.
    func byline(at position: Double) -> String {
        guard isFilm else { return artist }
        let end = "Ends at " + Date().addingTimeInterval(max(duration - position, 0)).formatted(date: .omitted, time: .shortened)
        return artist.isEmpty ? end : "\(artist) · \(end)"
    }
    /// Shuffle and repeat are buttons on a web page (see `PageModes`).
    var pageModes = false
    var supportsModes: Bool { pageModes || source == .music || source == .spotify || (source == .system && abilities.map { $0.contains(SystemNowPlaying.Command.shuffle.rawValue) } ?? false) }
    /// A film or a single video has no next one: its buttons jump ten seconds instead. (A single song in Music doesn't have one
    /// either, but it's still a song.)
    var jumps: Bool { source == .system && !can(.next) && duration > 0 && can(.seek) && !Source.appleScriptSources.contains { $0.bundleID == appBundleID } }

    enum RepeatMode: String {
        case off, all, one

        var symbol: String { self == .one ? "repeat.1" : "repeat" }
    }
}

/// Now-playing info for Apple Music and Spotify (AppleScript), the browser extension, and every other
/// app through MediaRemote (see `SystemNowPlaying`).
///
/// Battery: both apps broadcast distributed notifications on every change, so we only run a single
/// AppleScript query when something actually changes. Nothing is polled.
final class MediaController: ObservableObject {
    @Published private(set) var current: NowPlaying?
    @Published private(set) var artwork: NSImage?
    /// The same cover at the size the island draws it. The full one is nine hundred pixels wide, and handing that to
    /// the screen for a small tile made every change to the player stutter.
    @Published private(set) var thumbnail: NSImage?
    /// Every player with something on, when there's more than one to choose from.
    @Published private(set) var players: [NowPlaying] = []
    /// Another player that goes on beside the one on show: the film while a song plays.
    var other: NowPlaying? { players.first { $0.source != current?.source && ($0.isPlaying || $0.isAside) } }
    /// The player you chose yourself, and when.
    private var picked: (source: NowPlaying.Source, at: Date)?
    private var asideSince: Date?
    private var parked: NowPlaying?
    /// Covers of the songs before this one, newest first.
    @Published private(set) var recentCovers: [NSImage] = []
    private var coverTrack = ""
    private var coverShown: NSImage?
    /// Remembers a cover once its song has been left.
    private func remember(_ image: NSImage?, for track: String) {
        if track != coverTrack, let coverShown, coverShown !== image { recentCovers = Array(([coverShown] + recentCovers.filter { $0 !== coverShown }).prefix(5)) }
        coverTrack = track
        if let image { coverShown = image }
    }
    @Published private(set) var accentColor: NSColor?
    private(set) var sampledAt = Date()
    /// 1 after skipping forward, -1 after going back, so the new song can slide in from the right side.
    private(set) var skipDirection: CGFloat = 1

    /// Called when a new track starts (title, artist).
    var onTrackChange: ((String, String) -> Void)?

    var isPlaying: Bool { current?.isPlaying ?? false }

    /// Why the last press did nothing, until something works.
    enum Trouble: Equatable {
        /// macOS doesn't let NotchIsland control this app.
        case refused(NowPlaying.Source)
        case silent(String, bundleID: String?)
    }
    @Published private(set) var trouble: Trouble?
    /// Called when a press on play or pause had no effect, whatever was tried.
    var onTrouble: ((Trouble) -> Void)?
    /// What each player last said itself, untouched by what a press has already put on screen.
    private var reported: [NowPlaying.Source: Bool] = [:]
    /// When each player was last playing, so a pause doesn't hand the island to another app.
    private var lastPlayed: [NowPlaying.Source: Date] = [:]
    private var attempt = 0
    /// Web players say they're paused for some seconds while the next song loads, then start by themselves.
    private var loadingUntil = Date.distantPast
    /// What was asked for during that time. It holds once the song is there.
    private var wish: (on: Bool, until: Date)?

    private let prefs: Preferences
    private let queue = DispatchQueue(label: "notchisland.media", qos: .utility)
    /// What may take its time: macOS's question about a player, and getting a cover ready. What you press must never wait for that.
    private let questions = DispatchQueue(label: "notchisland.media.questions", qos: .utility)
    private let pictures = DispatchQueue(label: "notchisland.media.covers", qos: .utility)
    private var states: [NowPlaying.Source: NowPlaying] = [:]
    /// When each player's position was read. Kept per player: with one shared time, a second player
    /// reporting in made the first one's progress jump backwards.
    private var sampleTimes: [NowPlaying.Source: Date] = [:]
    /// A player that has just stopped may be about to quit, so until then it's left alone.
    private var quietUntil: [NowPlaying.Source: Date] = [:]
    private var publishPending = false
    private var artworkKey = ""
    private var lastTrackKey = ""
    private var holdUntil = Date.distantPast
    private var resyncTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Set by the model so browser commands reach the extension.
    weak var browser: BrowserBridge?
    private let system = SystemNowPlaying()
    private let page = PageModes()
    private var systemArtwork: Data?
    /// The cover macOS knows, for when Music doesn't hand over its own.
    private var spareCover: (title: String, data: Data)?
    /// The app that macOS's own media commands go to at the moment.
    private var systemApp: String?
    private var systemPlays = false

    init(prefs: Preferences) {
        self.prefs = prefs

        let dnc = DistributedNotificationCenter.default()
        for (name, source) in [("com.spotify.client.PlaybackStateChanged", NowPlaying.Source.spotify), ("com.apple.Music.playerInfo", .music)] {
            observers.append(dnc.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                self?.told(by: source, hasStopped: note.userInfo?["Player State"] as? String == "Stopped")
            })
        }

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if self.parked?.appBundleID == app?.bundleIdentifier { self.parked = nil }
            for source in NowPlaying.Source.appleScriptSources where source.bundleID == app?.bundleIdentifier {
                self.store(nil, for: source)
            }
            if let id = app?.bundleIdentifier, self.states[.system]?.isAside == true, self.states[.system]?.appBundleID == id { self.store(nil, for: .system) }
            self.publish()
        })

        system.onUpdate = { [weak self] info in self?.updateSystem(info) }
        page.onChange = { [weak self] _ in self?.addPageModes(); self?.publish() }
        setSystemWide(prefs.systemMedia)
        refreshAll()
    }

    /// Turns system-wide Now Playing on or off.
    func setSystemWide(_ on: Bool) {
        if on { system.start() } else { system.stop() }
    }

    private func updateSystem(_ told: SystemNowPlaying.Info?) {
        var info = told
        if let now = told, now.isPlaying, Date() < loadingUntil { loadingUntil = .distantPast }
        // Between two songs: it goes on, so the button doesn't flicker to play and back.
        if let now = told, !now.isPlaying, Date() < loadingUntil, wish == nil { info?.isPlaying = true; reloadLater() }
        if let asked = wish, let now = told {
            if Date() > asked.until { wish = nil } else if now.isPlaying != asked.on { wish = nil; system.send(asked.on ? .play : .pause) }
        }
        (systemApp, systemPlays) = (info?.bundleID, info?.isPlaying ?? false)
        guard let info else {
            store(nil, for: .system)
            systemArtwork = nil
            return publish()
        }
        if let art = info.artwork { spareCover = (info.title, art) }
        // Music and Spotify are read directly (richer data and controls), so skip them here.
        let direct = NowPlaying.Source.appleScriptSources.contains { $0.bundleID == info.bundleID && states[$0] != nil }
        if direct {
            // A song in Music over a film in the browser: macOS only tells about the song now, but the film is still
            // there to go back to.
            if let film = states[.system], film.appBundleID != info.bundleID { store(aside(film), for: .system) } else { store(parked, for: .system) }
            parked = nil
            return publish()
        }
        // Music or Spotify, but they haven't answered themselves yet: keep the film until they do.
        if NowPlaying.Source.appleScriptSources.contains(where: { $0.bundleID == info.bundleID }) {
            if let film = states[.system], film.appBundleID != info.bundleID { parked = aside(film) }
        } else {
            (parked, asideSince) = (nil, nil)
        }
        systemArtwork = info.artwork
        store(NowPlaying(
            source: .system, title: info.title, artist: info.artist, album: info.album,
            isPlaying: info.isPlaying, duration: info.duration, position: info.position,
            artworkURL: "", shuffle: info.shuffle, repeatMode: info.repeatMode,
            site: info.appName, appBundleID: info.bundleID, abilities: info.abilities
        ), for: .system)
        heard(.system)
        page.look(in: info.bundleID)
        addPageModes()
        publish()
    }

    /// How a player was when macOS turned to another one.
    private func aside(_ track: NowPlaying) -> NowPlaying {
        guard !track.isAside else { return track }
        var film = track
        if film.isPlaying, let read = sampleTimes[.system] { film.position += Date().timeIntervalSince(read) }
        if film.duration > 0 { film.position = min(film.position, film.duration) }
        (film.isAside, film.isPlaying) = (true, false)
        asideSince = Date()
        return film
    }

    /// If the next song never starts, the island must not say so for ever.
    private func reloadLater() {
        let end = loadingUntil
        DispatchQueue.main.asyncAfter(deadline: .now() + max(end.timeIntervalSinceNow, 0) + 0.1) { [weak self] in
            guard let self, self.loadingUntil == end else { return }
            self.loadingUntil = .distantPast
            self.system.refresh()
        }
    }

    /// Shuffle and repeat as the page shows them.
    private func addPageModes() {
        guard var track = states[.system], let modes = page.state, modes.app == track.appBundleID, modes.hasShuffle || modes.hasRepeat else {
            states[.system]?.pageModes = false
            return
        }
        track.pageModes = true
        if let on = modes.shuffle { track.shuffle = on }
        if let mode = modes.repeatMode { track.repeatMode = mode }
        states[.system] = track
    }

    /// Presses a page's own button and says so if the page has none any more.
    private func pressOnPage(_ button: PageModes.Button, _ track: NowPlaying) {
        if page.state?.needsPermission == true {
            // (What the press put on screen didn't happen.)
            holdUntil = .distantPast
            addPageModes()
            states[.system]?.shuffle = false
            states[.system]?.repeatMode = .off
            publish()
        }
        holdUntil = Date().addingTimeInterval(0.6)
        page.press(button, in: track.appBundleID) { [weak self] worked in
            guard let self, !worked else { return }
            let why: Trouble = .silent(track.site, bundleID: track.appID)
            self.trouble = why
            self.onTrouble?(why)
        }
    }

    /// The player itself has said how it's doing.
    private func heard(_ source: NowPlaying.Source) {
        reported[source] = states[source]?.isPlaying
        if states[source]?.isPlaying == true {
            lastPlayed[source] = Date()
            if trouble != nil { trouble = nil }
            if let id = states[source]?.appID, id != Self.lastPlayer { Self.lastPlayer = id }
        }
    }

    /// The app that played last, to start again from nothing.
    private static var lastPlayer = UserDefaults.standard.string(forKey: "lastPlayer") ?? "" {
        didSet { UserDefaults.standard.set(lastPlayer, forKey: "lastPlayer") }
    }

    private func store(_ track: NowPlaying?, for source: NowPlaying.Source, at time: Date = Date()) {
        states[source] = track
        if track == nil { reported[source] = nil }
        sampleTimes[source] = track == nil ? nil : time
    }

    /// Called by the island so positions stay accurate only while someone is looking.
    func setVisible(_ visible: Bool) {
        resyncTimer?.invalidate()
        resyncTimer = nil
        guard visible else { return }
        readPlaylists()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.refreshAll()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        resyncTimer = t
        // Once the player has slid into place: the answer redraws it, and in the middle of the movement that shows.
        // (Until then the position is worked out from the last one.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak t] in
            guard let self, let t, self.resyncTimer === t else { return }
            self.refreshAll()
            self.page.look(in: self.states[.system]?.appBundleID)
        }
    }

    /// Playback position extrapolated from the last sample.
    func position(at date: Date) -> Double {
        guard let current else { return 0 }
        let elapsed = current.isPlaying ? date.timeIntervalSince(sampledAt) : 0
        return min(current.position + elapsed, max(current.duration, 0))
    }

    // MARK: - Fetching

    func refreshAll() {
        for source in NowPlaying.Source.appleScriptSources { refresh(source) }
    }

    /// A player says that something has changed, so it's asked what's on. "Stopped" can also be its goodbye: then it isn't asked
    /// anything until it has had the time to quit.
    private func told(by source: NowPlaying.Source, hasStopped: Bool) {
        let until = hasStopped ? Date().addingTimeInterval(2.5) : nil
        quietUntil[source] = until
        guard let until else { return refresh(source) }
        // (It says so between two songs as well, and goes on at once.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.quietUntil[source] == until, self.states[source] != nil else { return }
            self.rewind(source)
            self.heard(source)
            self.publish()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
            guard let self, self.quietUntil[source] == until else { return }
            self.refresh(source)
        }
    }

    /// The song or list has come to its end. It stays, paused at the start, so play has something to play.
    private func rewind(_ source: NowPlaying.Source, at time: Date = Date()) {
        guard var last = states[source] else { return }
        (last.isPlaying, last.position) = (false, 0)
        store(last, for: source, at: time)
    }

    private func refresh(_ source: NowPlaying.Source) {
        guard source.isRunning() else {
            if states[source] != nil { store(nil, for: source); publish() }
            return
        }
        if let until = quietUntil[source], Date() < until { return }
        speak(to: source, asks: isGuiding ? .later : .once) { [weak self] in
            guard let self else { return }
            let (value, hasStopped) = self.queryAppleScript(source)
            let time = Date()
            DispatchQueue.main.async {
                if hasStopped, self.states[source] != nil { self.rewind(source, at: time) } else { self.store(value, for: source, at: time) }
                // macOS spoke of this player before it answered itself: that was the same one, not a second.
                if self.states[source] != nil, let twin = self.states[.system], twin.appBundleID == source.bundleID {
                    self.store(self.parked, for: .system)
                    self.parked = nil
                }
                self.heard(source)
                self.publish()
            }
        }
    }

    /// Not while the welcome guide or What's New is up: one thing at a time. (Until then macOS says what's on.)
    var isGuiding = WhatsNewView.isDue { didSet { if oldValue, !isGuiding { refreshAll() } } }

    /// Players macOS lets us speak to, and what's to be said once you've answered its question. (Both only in the players' queue.)
    private var open: Set<NowPlaying.Source> = [], waiting: [NowPlaying.Source: [() -> Void]] = [:]
    private enum Asks { case always, once, later }

    /// Does this in the players' queue. If macOS has yet to ask you about this one, that comes first, and outside the queue: a script
    /// would wait there for your answer, and with it everything that comes after it.
    private func speak(to source: NowPlaying.Source, asks: Asks = .always, _ words: @escaping () -> Void) {
        queue.async { [weak self] in
            guard let self, let id = source.bundleID, !self.open.contains(source) else { return words() }
            let others = self.waiting[source] ?? []
            // (Once it's asking, even looking would wait here for your answer.)
            if others.isEmpty {
                switch PermissionCenter.player(id, asking: false) {
                case .allowed: self.open.insert(source); return words()
                case .denied, .unknown: return words()
                case .notAsked: break
                }
            }
            // (Somebody who only wants to know what's on doesn't have to wait twice.)
            guard asks == .always || (asks == .once && others.isEmpty) else { return }
            self.waiting[source] = others + [words]
            guard others.isEmpty else { return }
            self.questions.async {
                _ = PermissionCenter.player(id, asking: true)
                self.queue.async { for words in self.waiting.removeValue(forKey: source) ?? [] { words() } }
                DispatchQueue.main.async { PermissionCenter.shared.refresh() }
            }
        }
    }

    /// A few words to Music or Spotify, which never start it. (A script by itself does: with the question of what's on arriving just
    /// after a player had quit, it came straight back.)
    private static func say(_ words: String, to source: NowPlaying.Source) -> (answer: NSAppleEventDescriptor?, error: NSDictionary?) {
        var error: NSDictionary?
        let answer = NSAppleScript(source: """
        if application "\(source.appName)" is running then
        with timeout of 4 seconds
        tell application "\(source.appName)"
        \(words)
        end tell
        end timeout
        end if
        """)?.executeAndReturnError(&error)
        return (answer, error)
    }

    /// What the player says, and whether it's there but has nothing on any more.
    private func queryAppleScript(_ source: NowPlaying.Source) -> (NowPlaying?, hasStopped: Bool) {
        let artExpr = source == .spotify ? "(artwork url of current track)" : "\"\""
        let durExpr = source == .spotify ? "((duration of current track) / 1000)" : "(duration of current track)"
        // Shuffle/repeat live under different names in each app; wrapped in `try` so older versions still work.
        let modeExpr = source == .spotify
            ? "set sh to shuffling as string\n        set rp to repeating as string"
            : "set sh to shuffle enabled as string\n        set rp to song repeat as string"
        // "favorited" since macOS 14, "loved" before.
        let loveExpr = source == .music
            ? "try\n        set lv to (favorited of current track) as string\n    on error\n        try\n            set lv to (loved of current track) as string\n        end try\n    end try"
            : ""
        let (answer, error) = Self.say("""
            if player state is stopped then return "stopped"
            set t to name of current track
            set a to artist of current track
            set al to album of current track
            set d to \(durExpr) as string
            set p to player position as string
            set sh to "false"
            set rp to "off"
            set lv to "false"
            try
                \(modeExpr)
            end try
            \(loveExpr)
            return (player state as string) & "||" & t & "||" & a & "||" & \(artExpr) & "||" & d & "||" & p & "||" & al & "||" & sh & "||" & rp & "||" & lv
            """, to: source)
        let output = answer?.stringValue
        note(error, from: source)
        guard let output, output != "stopped" else { return (nil, output != nil) }

        let parts = output.components(separatedBy: "||")
        guard parts.count >= 7 else { return (nil, false) }
        func number(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }

        let shuffle = parts.count > 7 && parts[7] == "true"
        var repeatMode = NowPlaying.RepeatMode.off
        if parts.count > 8 {
            switch parts[8] {
            case "all", "true": repeatMode = .all
            case "one": repeatMode = .one
            default: repeatMode = .off
            }
        }
        var track = NowPlaying(
            source: source, title: parts[1], artist: parts[2], album: parts[6],
            isPlaying: parts[0] == "playing", duration: number(parts[4]), position: number(parts[5]),
            artworkURL: parts[3], shuffle: shuffle, repeatMode: repeatMode
        )
        track.loved = parts.count > 9 && parts[9] == "true"
        return (track, false)
    }

    // MARK: - Publishing

    private func publish() {
        // An optimistic change is on screen (you just pressed pause): show the real state once it settles.
        if Date() < holdUntil {
            guard !publishPending else { return }
            publishPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + holdUntil.timeIntervalSinceNow + 0.05) { [weak self] in
                self?.publishPending = false
                self?.publish()
            }
            return
        }
        let candidates = states.values.filter { track in
            switch prefs.preferredPlayer {
            case .auto: return true
            case .music: return track.source == .music
            case .spotify: return track.source == .spotify
            case .system: return track.source == .system
            }
        }
        let order: [NowPlaying.Source] = [.music, .spotify, .browser, .system]
        let sorted = candidates.sorted { (order.firstIndex(of: $0.source) ?? 0) < (order.firstIndex(of: $1.source) ?? 0) }
        let choices = sorted.map { PlayerChoice.Player(id: $0.source.rawValue, isPlaying: $0.isPlaying, heard: lastPlayed[$0.source], isAside: $0.isAside) }
        if let mine = picked, !PlayerChoice.holds(mine.source.rawValue, since: mine.at, among: choices) { picked = nil }
        let chosen = PlayerChoice.pick(choices, showing: current?.source.rawValue, picked: picked?.source.rawValue)
        let pick = sorted.first { $0.source.rawValue == chosen }

        let sample = pick.flatMap { sampleTimes[$0.source] } ?? Date()
        if !isOnlyLater(pick, at: sample) {
            sampledAt = sample
            if current != pick { current = pick }
        }
        list(sorted, showing: pick)

        guard let pick else {
            artworkKey = ""
            wear(nil)
            return
        }
        let key = coverKey(pick)
        if key != artworkKey {
            artworkKey = key
            loadArtwork(for: pick, key: key)
        }
        let trackKey = "\(pick.title)|\(pick.artist)"
        if trackKey != lastTrackKey {
            let isFirst = lastTrackKey.isEmpty
            lastTrackKey = trackKey
            if !isFirst && pick.isPlaying { onTrackChange?(pick.title, pick.artist) }
        }
    }

    /// The player says what was known already: the same song, exactly as far along as it should be. Nothing has to be
    /// drawn again for that.
    private func isOnlyLater(_ new: NowPlaying?, at time: Date) -> Bool {
        guard let new, var same = current else { return false }
        let expected = same.position + (same.isPlaying ? time.timeIntervalSince(sampledAt) : 0)
        same.position = new.position
        return same == new && abs(expected - new.position) < 0.5
    }

    // MARK: More than one player

    private func list(_ sorted: [NowPlaying], showing pick: NowPlaying?) {
        if let since = asideSince, Date().timeIntervalSince(since) > 3 * 3600 { asideSince = nil; store(nil, for: .system) }
        var all = sorted.filter { track in
            // The extension and macOS can both tell about the same video.
            !(track.source == .system && track.source != pick?.source && sorted.contains { $0.source == .browser && $0.title == track.title })
        }
        if all.contains(where: { $0.source == .system && $0.title == pick?.title && pick?.source == .system }) {
            all.removeAll { $0.source == .browser && $0.title == pick?.title }
        }
        for track in all where track.source != pick?.source { warm(track) }
        // (Without the position, which changes all the time and isn't shown there.)
        for i in all.indices { all[i].position = 0 }
        if all.count < 2 { all = [] }
        if players != all { players = all }
    }

    /// Shows and controls this player instead, at once and whatever the others do.
    func show(_ source: NowPlaying.Source) {
        guard let track = states[source], current?.source != source else { return }
        picked = (source, Date())
        // A press that is still being checked belongs to the player you've just left.
        attempt += 1
        wish = nil
        holdUntil = .distantPast
        loadingUntil = .distantPast
        if trouble != nil { trouble = nil }
        let places = players.map(\.source)
        skipDirection = (places.firstIndex(of: source) ?? 0) >= (current.flatMap { places.firstIndex(of: $0.source) } ?? 0) ? 1 : -1
        // You know what you've picked: no "now playing" card for it.
        lastTrackKey = "\(track.title)|\(track.artist)"
        // Never the other one's cover, not even for a moment.
        if covers.object(forKey: coverKey(track) as NSString) == nil { wear(nil) }
        publish()
    }

    /// Pauses the others and plays this one.
    func playOnly(_ source: NowPlaying.Source) {
        let playing = (players.isEmpty ? Array(states.values) : players).filter { $0.source != source && $0.isPlaying }
        show(source)
        for track in playing {
            switch track.source {
            case .music, .spotify: tell(track.source, "pause") { [weak self] _ in DispatchQueue.main.async { self?.refresh(track.source) } }
            case .browser: if reported[.browser] == true { browser?.send("playpause") }
            case .system: if systemApp == track.appBundleID { system.send(.pause) }
            }
        }
        guard current?.isPlaying == false else { return }
        // Once the others are quiet macOS turns to this one again, which some players need before they listen.
        DispatchQueue.main.asyncAfter(deadline: .now() + (playing.isEmpty ? 0 : 0.7)) { [weak self] in
            guard let self, self.current?.source == source, self.current?.isPlaying == false else { return }
            self.setPlaying(true)
        }
    }

    /// Pauses everything that's playing.
    func pauseAll() {
        let others = players.filter { $0.source != current?.source && $0.isPlaying }
        for track in others {
            switch track.source {
            case .music, .spotify: tell(track.source, "pause") { [weak self] _ in DispatchQueue.main.async { self?.refresh(track.source) } }
            case .browser: if reported[.browser] == true { browser?.send("playpause") }
            case .system: if systemApp == track.appBundleID { system.send(.pause) }
            }
        }
        if isPlaying { setPlaying(false) }
    }

    // MARK: Covers

    private final class Cover {
        let image: NSImage
        let small: NSImage
        let color: NSColor?
        init(image: NSImage, small: NSImage, color: NSColor?) { self.image = image; self.small = small; self.color = color }
    }

    private func coverKey(_ track: NowPlaying) -> String {
        "\(track.source.rawValue)|\(track.title)|\(track.artist)|\(track.album)|\(track.source == .system ? systemArtwork?.count ?? 0 : 0)"
    }

    private func wear(_ cover: Cover?) {
        if artwork !== cover?.image { artwork = cover?.image }
        if thumbnail !== cover?.small { thumbnail = cover?.small }
        if accentColor != cover?.color { accentColor = cover?.color }
    }

    private var warming = Set<String>()

    /// Gets another player's cover ready, so that switching to it shows everything at once.
    private func warm(_ track: NowPlaying) {
        let key = coverKey(track)
        guard covers.object(forKey: key as NSString) == nil, !warming.contains(key), warming.count < 40 else { return }
        // (Remembered even if there is none: it's asked for once.)
        warming.insert(key)
        picture(of: track) { [weak self] data in
            let cover = data.flatMap(Self.prepare)
            DispatchQueue.main.async {
                guard let self, let cover, let now = self.states[track.source], now.title == track.title else { return }
                self.covers.setObject(cover, forKey: key as NSString)
            }
        }
    }

    /// Covers already prepared, so going back to a song shows its art at once.
    private let covers: NSCache<NSString, Cover> = {
        let cache = NSCache<NSString, Cover>()
        cache.countLimit = 16
        return cache
    }()

    /// Decodes and shrinks the art and picks its colour in the background. Players hand over covers up to
    /// 3000 pixels wide, and decoding one of those on the main thread made the island stutter as a song began.
    private func loadArtwork(for track: NowPlaying, key: String, tries: Int = 3) {
        if let known = covers.object(forKey: key as NSString) {
            remember(known.image, for: track.title + track.artist)
            wear(known)
            return
        }
        let deliver: (Data?) -> Void = { [weak self] data in
            let cover = data.flatMap(Self.prepare)
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                // A slow connection, or a player that hasn't fetched the cover itself yet: ask again in a moment.
                if cover == nil, tries > 1, track.source != .system, track.source == .music || !track.artworkURL.isEmpty {
                    DispatchQueue.main.asyncAfter(deadline: .now() + (tries == 3 ? 1.5 : 4)) { [weak self] in
                        guard let self, self.artworkKey == key else { return }
                        self.loadArtwork(for: track, key: key, tries: tries - 1)
                    }
                    if tries == 3 { self.wear(nil) }
                    return
                }
                if let cover { self.covers.setObject(cover, forKey: key as NSString) }
                self.remember(cover?.image, for: track.title + track.artist)
                self.wear(cover)
            }
        }
        picture(of: track, deliver)
    }

    /// The cover's data as the player hands it over. (Calls back on any queue.)
    private func picture(of track: NowPlaying, _ deliver: @escaping (Data?) -> Void) {
        switch track.source {
        case .system:
            let data = systemArtwork
            pictures.async { deliver(data) }
        case .spotify, .browser:
            guard let url = URL(string: track.artworkURL), !track.artworkURL.isEmpty else { return deliver(nil) }
            URLSession.shared.dataTask(with: url) { data, _, _ in deliver(data) }.resume()
        case .music:
            let spare = spareCover.flatMap { $0.title == track.title ? $0.data : nil }
            queue.async { [pictures] in
                let own = Self.say("return raw data of artwork 1 of current track", to: .music).answer?.data
                pictures.async { deliver(own.flatMap { $0.count > 100 ? $0 : nil } ?? spare) }
            }
        }
    }

    private static func prepare(_ data: Data) -> Cover? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 900
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        var little = options
        little[kCGImageSourceThumbnailMaxPixelSize] = 280
        let small = CGImageSourceCreateThumbnailAtIndex(source, 0, little as CFDictionary) ?? cg
        return Cover(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)),
                     small: NSImage(cgImage: small, size: NSSize(width: small.width, height: small.height)), color: cg.prominentColor())
    }

    // MARK: - Controls

    func playPause() {
        guard let track = current else { return startAgain() }
        setPlaying(!track.isPlaying)
    }

    @Published fileprivate(set) var playlists: [String] = []

    /// Plays or pauses, and makes sure that it happened. Players differ in what they listen to, so when one way
    /// has no effect the next is tried; only when none has does the island say so.
    func setPlaying(_ on: Bool) {
        guard var track = current else { if on { startAgain() }; return }
        track.position = position(at: Date())
        track.isPlaying = on
        sampledAt = Date()
        current = track
        store(track, for: track.source, at: sampledAt)
        attempt += 1
        if track.source == .system, Date() < loadingUntil {
            wish = (on, Date().addingTimeInterval(6))
            loadingUntil = .distantPast
        } else { wish = nil }
        press(on, track.source, track.appID, ways(on, track.source, track.appID), id: attempt)
    }

    /// Whether the app itself says that it's playing (or not), whichever way it's heard: just after the start, or while
    /// macOS asks for permission, Music and Spotify are heard through the system first and directly a moment later.
    private func has(_ on: Bool, _ source: NowPlaying.Source, _ app: String?) -> Bool {
        guard let app else { return reported[source] == on }
        if systemApp == app && systemPlays == on { return true }
        return NowPlaying.Source.appleScriptSources.contains { $0.bundleID == app && reported[$0] == on }
    }

    /// Ways to play or pause, the best first.
    private func ways(_ on: Bool, _ source: NowPlaying.Source, _ app: String?) -> [(@escaping (Bool) -> Void) -> Void] {
        let plain: SystemNowPlaying.Command = on ? .play : .pause
        var remote: [(@escaping (Bool) -> Void) -> Void] = [{ [system] done in system.send(plain, then: done) }]
        // Switching over can go the wrong way, so it's only for players that don't take play and pause themselves.
        let takes = states[.system]?.abilities ?? []
        if takes.isEmpty || takes.contains(SystemNowPlaying.Command.toggle.rawValue) {
            remote.append { [system] done in system.send(.toggle, then: done) }
        } else {
            remote.append { [system] done in system.send(plain, force: true, then: done) }
        }
        // The system's commands go to the app playing now: with any other one there, they would start that instead.
        let own = remote.map { way -> (@escaping (Bool) -> Void) -> Void in
            { [weak self] done in if self?.systemApp == app { way(done) } else { done(false) } }
        }
        switch source {
        case .music, .spotify:
            let script: (@escaping (Bool) -> Void) -> Void = { [weak self] done in self?.tell(source, on ? "play" : "pause", then: done) }
            // Without permission to control it directly, the system's own route still works.
            return [script] + own + [script]
        case .browser:
            // (The extension only knows how to switch over, so it's asked only when that is right.)
            let extensionWay: (@escaping (Bool) -> Void) -> Void = { [weak self] done in
                if let self, self.reported[.browser] != on { self.browser?.send("playpause") }
                done(true)
            }
            return [extensionWay] + remote
        case .system: return own
        }
    }

    private func press(_ on: Bool, _ source: NowPlaying.Source, _ app: String?, _ ways: [(@escaping (Bool) -> Void) -> Void], id: Int) {
        guard let way = ways.first else {
            // Nothing helped. Show how things really are, and say why.
            holdUntil = .distantPast
            if source == .system || source == .browser { states[source]?.isPlaying = reported[source] ?? !on } else { refresh(source) }
            publish()
            let name = source == .system ? current?.site ?? "" : source.appName
            let why: Trouble = refusals.contains(source) ? .refused(source) : .silent(name, bundleID: current?.appID)
            trouble = why
            onTrouble?(why)
            return
        }
        let patience = source == .browser ? 2.4 : (source == .system ? 1.5 : 0.85)
        holdUntil = Date().addingTimeInterval(patience + 0.3)
        way { [weak self] sent in
            DispatchQueue.main.async {
                guard let self, self.attempt == id else { return }
                guard sent else { return self.press(on, source, app, Array(ways.dropFirst()), id: id) }
                self.watch(on, source, app, until: Date().addingTimeInterval(patience)) { worked in
                    guard self.attempt == id else { return }
                    if worked { self.holdUntil = .distantPast; self.publish() } else { self.press(on, source, app, Array(ways.dropFirst()), id: id) }
                }
            }
        }
    }

    /// Waits for the player to say that it's playing (or not).
    private func watch(_ on: Bool, _ source: NowPlaying.Source, _ app: String?, until end: Date, _ done: @escaping (Bool) -> Void) {
        if NowPlaying.Source.appleScriptSources.contains(source) { refresh(source) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
            guard let self else { return }
            if self.has(on, source, app) { return done(true) }
            guard Date() < end else { return done(false) }
            self.watch(on, source, app, until: end, done)
        }
    }

    func dismissTrouble() { trouble = nil }

    // MARK: Permission

    private var refusals: Set<NowPlaying.Source> = []

    /// Remembers when macOS won't let us talk to an app (called on the media queue).
    private func note(_ error: NSDictionary?, from source: NowPlaying.Source) {
        let refused = (error?[NSAppleScript.errorNumber] as? Int) == -1743
        DispatchQueue.main.async { [weak self] in
            guard let self, refused != self.refusals.contains(source) else { return }
            if refused { self.refusals.insert(source) } else if error == nil { self.refusals.remove(source) }
        }
    }

    /// Asks macOS to ask you again: an old answer, or one from before an update, is cleared first.
    func askForPermission() {
        trouble = nil
        isGuiding = false
        queue.async { [weak self] in
            self?.open = []
            PermissionRepair.clear(["AppleEvents"])
            DispatchQueue.main.async { self?.refusals = []; self?.refreshAll() }
        }
    }

    // MARK: From nothing

    /// Play with nothing on: whatever played last starts again, opening its app if it was closed.
    func startAgain() {
        let known = NowPlaying.Source.appleScriptSources.filter { isInstalled($0) }
        if let last = known.first(where: { $0.bundleID == Self.lastPlayer }) ?? known.first(where: { $0.isRunning() }) { return start(last) }
        if !Self.lastPlayer.isEmpty {
            // A browser or another app: the system still knows what it had on.
            return system.send(.play) { [weak self] sent in
                DispatchQueue.main.async { if !sent, let first = known.first { self?.start(first) } }
            }
        }
        if let first = known.first(where: { $0 == .music }) ?? known.first { start(first) }
    }

    /// Opens Music or Spotify if need be, and plays.
    func start(_ source: NowPlaying.Source) {
        // (Even one that's only there for macOS's question: it's yours now.)
        if Front.guest == source.bundleID { Front.guest = nil }
        guard !source.isRunning() else { return startWhenReady(source, tries: 3) }
        guard let id = source.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: quietly) { [weak self] _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self?.startWhenReady(source, tries: 9) }
        }
    }

    private func startWhenReady(_ source: NowPlaying.Source, tries: Int) {
        tell(source, "play") { [weak self] _ in
            DispatchQueue.main.async { self?.refresh(source) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                guard let self, self.reported[source] != true else { return }
                if tries > 1 && !self.refusals.contains(source) { return self.startWhenReady(source, tries: tries - 1) }
                let why: Trouble = self.refusals.contains(source) ? .refused(source) : .silent(source.appName, bundleID: source.bundleID)
                self.trouble = why
                self.onTrouble?(why)
            }
        }
    }

    /// One command for Music or Spotify. Never waits long: an app showing a question would hold up everything else.
    private func tell(_ source: NowPlaying.Source, _ command: String, then done: ((Bool) -> Void)? = nil) {
        speak(to: source) { [weak self] in
            let error = Self.say(command, to: source).error
            self?.note(error, from: source)
            done?(error == nil)
        }
    }

    /// Arrows for songs, ten seconds for films and videos.
    func skipSymbol(_ forward: Bool) -> String {
        current?.jumps == true ? (forward ? "goforward.10" : "gobackward.10") : (forward ? "forward.fill" : "backward.fill")
    }

    /// Ten seconds on or back, for films and videos.
    func jump(_ seconds: Double) {
        guard let track = current else { return }
        seek(to: min(max(position(at: Date()) + seconds, 0), max(track.duration - 1, 0)))
    }

    func nextTrack() {
        if current?.jumps == true { return jump(10) }
        skipDirection = 1
        send("next track")
    }

    func previousTrack() {
        if current?.jumps == true { return jump(-10) }
        skipDirection = -1
        send("previous track")
    }

    func toggleShuffle() {
        guard var track = current, track.supportsModes else { return }
        track.shuffle.toggle()
        current = track
        states[track.source] = track
        if track.pageModes { return pressOnPage(.shuffle, track) }
        if track.source == .system { holdUntil = Date().addingTimeInterval(0.6); return system.setShuffle(track.shuffle) }
        let value = track.shuffle ? "true" : "false"
        send(track.source == .spotify ? "set shuffling to \(value)" : "set shuffle enabled to \(value)")
    }

    /// Off → All → One → Off in Music; Spotify only supports off and all.
    func cycleRepeat() {
        guard var track = current, track.supportsModes else { return }
        switch (track.source, track.repeatMode) {
        case (.music, .off): track.repeatMode = .all
        case (.music, .all): track.repeatMode = .one
        case (.music, .one): track.repeatMode = .off
        case (.spotify, .off): track.repeatMode = .all
        case (.system, .off): track.repeatMode = .all
        case (.system, .all): track.repeatMode = .one
        default: track.repeatMode = .off
        }
        current = track
        states[track.source] = track
        if track.pageModes { return pressOnPage(.again, track) }
        if track.source == .system { holdUntil = Date().addingTimeInterval(0.6); return system.setRepeat(track.repeatMode) }
        if track.source == .spotify {
            send("set repeating to \(track.repeatMode == .off ? "false" : "true")")
        } else {
            send("set song repeat to \(track.repeatMode.rawValue)")
        }
    }

    /// Favourites (loves) the current Apple Music track, or removes it.
    func toggleLove() {
        guard var track = current, track.source == .music else { return }
        track.loved.toggle()
        current = track
        states[.music] = track
        let value = track.loved ? "true" : "false"
        holdUntil = Date().addingTimeInterval(0.8)
        queue.async { [weak self] in
            _ = Self.say("""
            try
                set favorited of current track to \(value)
            on error
                set loved of current track to \(value)
            end try
            """, to: .music)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { self?.refresh(.music) }
        }
    }

    func seek(to seconds: Double) {
        if var track = current {
            track.position = seconds
            sampledAt = Date()
            current = track
            store(track, for: track.source, at: sampledAt)
        }
        // (To the hundredth: a line of lyrics that starts at 12.8 isn't at 12.)
        send("set player position to \(String(format: "%.2f", max(seconds, 0)))")
    }

    func launch(_ source: NowPlaying.Source) {
        guard let id = source.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    private static var installed: [NowPlaying.Source: Bool] = [:]

    /// Looked up once: finding an app is too slow to repeat every time a view redraws.
    func isInstalled(_ source: NowPlaying.Source) -> Bool {
        if let known = Self.installed[source] { return known }
        guard let id = source.bundleID else { return false }
        let found = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
        Self.installed[source] = found
        return found
    }

    // MARK: - Browser (via the NotchIsland extension)

    /// Called by the browser bridge whenever a tab reports what it's playing.
    func updateBrowser(_ state: BrowserBridge.State?) {
        if let state {
            store(NowPlaying(
                source: .browser, title: state.title, artist: state.artist, album: "",
                isPlaying: state.isPlaying, duration: state.duration, position: state.position,
                artworkURL: state.artwork, site: state.site
            ), for: .browser, at: state.updated)
            heard(.browser)
        } else {
            store(nil, for: .browser)
        }
        publish()
    }

    private func send(_ command: String) {
        guard let source = current?.source else { return }
        // Pausing or seeking shows its result straight away, so ignore reports of the old state for a
        // moment. Skipping has nothing to show until the player answers: take that answer at once.
        let skipping = command == "next track" || command == "previous track"
        holdUntil = skipping ? .distantPast : Date().addingTimeInterval(0.6)
        if source == .system {
            if skipping, current?.isPlaying == true { loadingUntil = Date().addingTimeInterval(6); wish = nil }
            if command == "next track" { system.send(.next, elseForced: true) }
            else if command == "previous track" { system.send(.previous, elseForced: true) }
            else if command.hasPrefix("set player position to "),
                    let seconds = Double(command.replacingOccurrences(of: "set player position to ", with: "")) {
                system.seek(to: seconds)
            }
            return
        }
        if source == .browser {
            if command == "next track" { browser?.send("next") }
            else if command == "previous track" { browser?.send("previous") }
            else if command.hasPrefix("set player position to "),
                    let seconds = Double(command.replacingOccurrences(of: "set player position to ", with: "")) {
                browser?.send("seek", value: seconds)
            }
            return
        }
        tell(source, command) { [weak self] worked in
            // Not allowed to talk to it directly: the system's route may still get through.
            if !worked && skipping { self?.system.send(command == "next track" ? .next : .previous) }
            DispatchQueue.main.asyncAfter(deadline: .now() + (skipping ? 0.15 : 0.65)) { self?.refresh(source) }
        }
    }
}

// MARK: - Playlists

extension MediaController {
    /// Your playlists in Music, if it's running. (Spotify doesn't tell anyone.)
    func readPlaylists() {
        guard current?.source == .music else { return }
        queue.async { [weak self] in
            let (answer, _) = Self.say("get name of every user playlist whose special kind is none", to: .music)
            guard let answer, answer.numberOfItems > 0 else { return }
            let names = (1...answer.numberOfItems).compactMap { answer.atIndex($0)?.stringValue }
            DispatchQueue.main.async { if let self, self.playlists != names { self.playlists = names } }
        }
    }
    func play(playlist name: String) {
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        queue.async { _ = Self.say("play user playlist \"\(safe)\"", to: .music) }
    }
    /// The song that's on goes into one of them.
    func add(to playlist: String) {
        let safe = playlist.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        queue.async {
            let (_, error) = Self.say("duplicate current track to user playlist \"\(safe)\"", to: .music)
            Toolbox.shared.say(error == nil ? "text.badge.plus" : "exclamationmark.triangle.fill", error == nil ? "Added to \(playlist)" : "Music didn’t take it. Add the song to your library first", for: error == nil ? 2.4 : 4)
        }
    }
}
