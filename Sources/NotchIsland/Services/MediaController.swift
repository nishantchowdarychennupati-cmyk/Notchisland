import AppKit

struct NowPlaying: Equatable {
    enum Source: String, CaseIterable {
        case spotify, music, browser

        var appName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            case .browser: return "Browser"
            }
        }

        var bundleID: String? {
            switch self {
            case .spotify: return "com.spotify.client"
            case .music: return "com.apple.Music"
            case .browser: return nil
            }
        }

        /// Apps queried with AppleScript (the browser reports through the extension instead).
        static let appleScriptSources: [Source] = [.spotify, .music]

        func isRunning() -> Bool {
            guard let bundleID else { return false }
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
    /// For browser playback: the site, e.g. "YouTube".
    var site = ""

    var sourceLabel: String { source == .browser ? (site.isEmpty ? "Browser" : site) : source.appName }
    var supportsModes: Bool { source != .browser }

    enum RepeatMode: String {
        case off, all, one

        var symbol: String { self == .one ? "repeat.1" : "repeat" }
    }
}

/// Now-playing info for Apple Music and Spotify.
///
/// Battery: both apps broadcast distributed notifications on every change, so we only run a single
/// AppleScript query when something actually changes. Nothing is polled.
final class MediaController: ObservableObject {
    @Published private(set) var current: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accentColor: NSColor?
    private(set) var sampledAt = Date()

    /// Called when a new track starts (title, artist).
    var onTrackChange: ((String, String) -> Void)?

    var isPlaying: Bool { current?.isPlaying ?? false }

    private let prefs: Preferences
    private let queue = DispatchQueue(label: "notchisland.media", qos: .utility)
    private var states: [NowPlaying.Source: NowPlaying] = [:]
    private var artworkKey = ""
    private var lastTrackKey = ""
    private var holdUntil = Date.distantPast
    private var resyncTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Set by the model so browser commands reach the extension.
    weak var browser: BrowserBridge?

    init(prefs: Preferences) {
        self.prefs = prefs

        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] _ in
            self?.refresh(.spotify)
        })
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] _ in
            self?.refresh(.music)
        })

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            for source in NowPlaying.Source.appleScriptSources where source.bundleID == app?.bundleIdentifier {
                self.states[source] = nil
            }
            self.publish()
        })

        refreshAll()
    }

    /// Called by the island so positions stay accurate only while someone is looking.
    func setVisible(_ visible: Bool) {
        resyncTimer?.invalidate()
        resyncTimer = nil
        guard visible else { return }
        refreshAll()
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            self.refreshAll()
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        resyncTimer = t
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

    private func refresh(_ source: NowPlaying.Source) {
        guard source.isRunning() else {
            if states[source] != nil { states[source] = nil; publish() }
            return
        }
        queue.async { [weak self] in
            guard let self else { return }
            let value = self.queryAppleScript(source)
            DispatchQueue.main.async {
                self.states[source] = value
                self.publish()
            }
        }
    }

    private func queryAppleScript(_ source: NowPlaying.Source) -> NowPlaying? {
        let artExpr = source == .spotify ? "(artwork url of current track)" : "\"\""
        let durExpr = source == .spotify ? "((duration of current track) / 1000)" : "(duration of current track)"
        // Shuffle/repeat live under different names in each app; wrapped in `try` so older versions still work.
        let modeExpr = source == .spotify
            ? "set sh to shuffling as string\n        set rp to repeating as string"
            : "set sh to shuffle enabled as string\n        set rp to song repeat as string"
        let script = """
        tell application "\(source.appName)"
            if player state is stopped then return "stopped"
            set t to name of current track
            set a to artist of current track
            set al to album of current track
            set d to \(durExpr) as string
            set p to player position as string
            set sh to "false"
            set rp to "off"
            try
                \(modeExpr)
            end try
            return (player state as string) & "||" & t & "||" & a & "||" & \(artExpr) & "||" & d & "||" & p & "||" & al & "||" & sh & "||" & rp
        end tell
        """
        var error: NSDictionary?
        guard let output = NSAppleScript(source: script)?.executeAndReturnError(&error).stringValue,
              output != "stopped"
        else { return nil }

        let parts = output.components(separatedBy: "||")
        guard parts.count >= 7 else { return nil }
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
        return NowPlaying(
            source: source, title: parts[1], artist: parts[2], album: parts[6],
            isPlaying: parts[0] == "playing", duration: number(parts[4]), position: number(parts[5]),
            artworkURL: parts[3], shuffle: shuffle, repeatMode: repeatMode
        )
    }

    // MARK: - Publishing

    private func publish() {
        if Date() < holdUntil { return }
        let candidates = states.values.filter { track in
            switch prefs.preferredPlayer {
            case .auto: return true
            case .music: return track.source == .music
            case .spotify: return track.source == .spotify
            }
        }
        let order: [NowPlaying.Source] = [.music, .spotify, .browser]
        let pick = candidates.first(where: \.isPlaying)
            ?? candidates.sorted { (order.firstIndex(of: $0.source) ?? 0) < (order.firstIndex(of: $1.source) ?? 0) }.first

        sampledAt = Date()
        if current != pick { current = pick }

        guard let pick else {
            artworkKey = ""
            if artwork != nil { artwork = nil }
            if accentColor != nil { accentColor = nil }
            return
        }
        let key = "\(pick.source.rawValue)|\(pick.title)|\(pick.artist)|\(pick.album)"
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

    private func loadArtwork(for track: NowPlaying, key: String) {
        let deliver: (NSImage?) -> Void = { [weak self] image in
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                self.artwork = image
                self.accentColor = image?.vibrantAverageColor()
            }
        }
        switch track.source {
        case .spotify, .browser:
            guard let url = URL(string: track.artworkURL), !track.artworkURL.isEmpty else { return deliver(nil) }
            URLSession.shared.dataTask(with: url) { data, _, _ in
                deliver(data.flatMap(NSImage.init(data:)))
            }.resume()
        case .music:
            queue.async {
                var error: NSDictionary?
                let script = NSAppleScript(source: "tell application \"Music\" to get raw data of artwork 1 of current track")
                let data = script?.executeAndReturnError(&error).data
                deliver(data.flatMap(NSImage.init(data:)))
            }
        }
    }

    // MARK: - Controls

    func playPause() {
        if var track = current {
            track.position = position(at: Date())
            track.isPlaying.toggle()
            sampledAt = Date()
            current = track
            states[track.source] = track
        }
        send("playpause")
    }

    func nextTrack() { send("next track") }
    func previousTrack() { send("previous track") }

    func toggleShuffle() {
        guard var track = current, track.supportsModes else { return }
        track.shuffle.toggle()
        current = track
        states[track.source] = track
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
        default: track.repeatMode = .off
        }
        current = track
        states[track.source] = track
        if track.source == .spotify {
            send("set repeating to \(track.repeatMode == .off ? "false" : "true")")
        } else {
            send("set song repeat to \(track.repeatMode.rawValue)")
        }
    }

    func seek(to seconds: Double) {
        if var track = current {
            track.position = seconds
            sampledAt = Date()
            current = track
            states[track.source] = track
        }
        send("set player position to \(Int(seconds))")
    }

    func launch(_ source: NowPlaying.Source) {
        guard let id = source.bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    func isInstalled(_ source: NowPlaying.Source) -> Bool {
        guard let id = source.bundleID else { return false }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil
    }

    // MARK: - Browser (via the NotchIsland extension)

    /// Called by the browser bridge whenever a tab reports what it's playing.
    func updateBrowser(_ state: BrowserBridge.State?) {
        if let state {
            states[.browser] = NowPlaying(
                source: .browser, title: state.title, artist: state.artist, album: "",
                isPlaying: state.isPlaying, duration: state.duration, position: state.position,
                artworkURL: state.artwork, site: state.site
            )
        } else {
            states[.browser] = nil
        }
        publish()
    }

    private func send(_ command: String) {
        guard let source = current?.source else { return }
        holdUntil = Date().addingTimeInterval(0.6)
        if source == .browser {
            if command == "playpause" { browser?.send("playpause") }
            else if command == "next track" { browser?.send("next") }
            else if command == "previous track" { browser?.send("previous") }
            else if command.hasPrefix("set player position to "),
                    let seconds = Double(command.replacingOccurrences(of: "set player position to ", with: "")) {
                browser?.send("seek", value: seconds)
            }
            return
        }
        queue.async { [weak self] in
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"\(source.appName)\" to \(command)")?.executeAndReturnError(&error)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { self?.refresh(source) }
        }
    }
}
