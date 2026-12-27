import AppKit

/// System-wide Now Playing (Safari, Chrome, Podcasts, TV, VLC, IINA…) read through Apple's MediaRemote.
///
/// Since macOS 15.4 only Apple-entitled processes may read MediaRemote, but `/usr/bin/perl` is one of them.
/// The bundled helper (ungive/mediaremote-adapter, BSD-3-Clause) is a tiny framework that perl loads, and it
/// streams JSON lines to us. One long-lived process, which only prints when something changes, so it costs
/// next to nothing while idle.
final class SystemNowPlaying {
    struct Info {
        var bundleID: String
        var appName: String
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var duration: Double
        var position: Double
        var artwork: Data?
        var shuffle: Bool
        var repeatMode: NowPlaying.RepeatMode
        /// The commands the player takes, by number.
        var abilities: Set<Int>?
    }

    /// Called on the main queue with the latest state (nil when nothing is playing).
    var onUpdate: ((Info?) -> Void)?
    private(set) var isAvailable = false

    private var process: Process?
    /// The last thing heard, to hand over again.
    private var latest: Info?
    func refresh() { onUpdate?(latest) }
    private var buffer = Data()
    private var restarts = 0
    private var wanted = false
    private let queue = DispatchQueue(label: "notchisland.mediaremote", qos: .utility)

    private static var frameworkPath: String? {
        let path = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/MediaRemoteAdapter.framework").path
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    private static var scriptPath: String? {
        Bundle.main.path(forResource: "mediaremote-adapter", ofType: "pl")
    }

    static var isBundled: Bool { frameworkPath != nil && scriptPath != nil }

    func start() {
        wanted = true
        guard process == nil, let framework = Self.frameworkPath, let script = Self.scriptPath else { return }
        // Half a line from the last one would spoil the first of this one.
        queue.async { [weak self] in self?.buffer.removeAll() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script, framework, "stream", "--no-diff", "--micros", "--debounce=120"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { handle.readabilityHandler = nil; return }
            self?.queue.async { self?.consume(chunk) }
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.async {
                // (One that was stopped on purpose may end after its successor has begun.)
                guard let self, self.process === proc else { return }
                self.process = nil
                self.isAvailable = false
                // Exit code 1 right away means MediaRemote refused us; don't loop.
                guard self.wanted, self.restarts < 5 else { return }
                self.restarts += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(self.restarts) * 2) { self.start() }
            }
        }
        do {
            try p.run()
            process = p
            isAvailable = true
        } catch {
            isAvailable = false
        }
    }

    func stop() {
        let wasRunning = process != nil || wanted
        wanted = false
        guard wasRunning else { return }
        process?.terminate()
        process = nil
        isAvailable = false
        onUpdate?(nil)
    }

    // MARK: - Parsing

    private func consume(_ chunk: Data) {
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard !line.isEmpty else { continue }
            parse(Data(line))
        }
        // Guard against a runaway line (should never happen).
        if buffer.count > 20_000_000 { buffer.removeAll() }
    }

    private func parse(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              (object["type"] as? String) == "data"
        else { return }
        let payload = object["payload"] as? [String: Any] ?? [:]
        let info = Self.info(from: payload)
        DispatchQueue.main.async { [weak self] in
            self?.restarts = 0
            self?.latest = info
            self?.onUpdate?(info)
        }
    }

    private static func info(from p: [String: Any]) -> Info? {
        func string(_ key: String) -> String { (p[key] as? String) ?? "" }
        func number(_ key: String) -> Double { (p[key] as? NSNumber)?.doubleValue ?? 0 }
        let title = string("title")
        guard !title.isEmpty else { return nil }

        let parent = string("parentApplicationBundleIdentifier")
        let bundleID = parent.isEmpty ? string("bundleIdentifier") : parent
        let playing = (p["playing"] as? Bool) ?? ((p["playbackRate"] as? NSNumber)?.doubleValue ?? 0 > 0)

        // Elapsed time is a sample taken at `timestamp`; bring it up to now while playing.
        var position = number("elapsedTimeMicros") / 1_000_000
        let stamp = number("timestampEpochMicros") / 1_000_000
        if playing, stamp > 0 {
            position += max(0, Date().timeIntervalSince1970 - stamp)
        }
        let duration = number("durationMicros") / 1_000_000
        if duration > 0 { position = min(position, duration) }

        let artwork = (p["artworkData"] as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }

        // MediaRemote: shuffle 1 = off, 2/3 = albums/tracks. Repeat 1 = off, 2 = one, 3 = all.
        let shuffle = ((p["shuffleMode"] as? NSNumber)?.intValue ?? 1) > 1
        let repeatMode: NowPlaying.RepeatMode
        switch (p["repeatMode"] as? NSNumber)?.intValue ?? 1 {
        case 2: repeatMode = .one
        case 3: repeatMode = .all
        default: repeatMode = .off
        }

        return Info(
            bundleID: bundleID, appName: appName(for: bundleID), title: title,
            artist: string("artist"), album: string("album"), isPlaying: playing,
            duration: duration, position: position, artwork: artwork,
            shuffle: shuffle, repeatMode: repeatMode,
            abilities: (p["supportedCommands"] as? [[String: Any]]).map { Set($0.filter { ($0["enabled"] as? Bool) ?? true }.compactMap { ($0["id"] as? NSNumber)?.intValue }) }
        )
    }

    private static var nameCache: [String: String] = [:]

    static func appName(for bundleID: String) -> String {
        if let cached = nameCache[bundleID] { return cached }
        var name = bundleID.components(separatedBy: ".").last?.capitalized ?? "Media"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        nameCache[bundleID] = name
        return name
    }

    // MARK: - Commands

    enum Command: Int {
        case play = 0, pause = 1, toggle = 2, next = 4, previous = 5, seek = 24, shuffle = 26, like = 0x6A
    }

    /// Tells the app that is playing now. The helper checks first whether it takes this command; `force` doesn't ask.
    func send(_ command: Command, force: Bool = false, then done: ((Bool) -> Void)? = nil) {
        run(["send", String(command.rawValue)] + (force ? ["--force"] : []), then: done)
    }

    func send(_ command: Command, elseForced: Bool) {
        send(command) { [weak self] worked in if !worked && elseForced { self?.send(command, force: true) } }
    }

    func seek(to seconds: Double) { run(["seek", String(Int64(max(0, seconds) * 1_000_000))]) }

    func setShuffle(_ on: Bool) { run(["shuffle", on ? "3" : "1"]) }

    func setRepeat(_ mode: NowPlaying.RepeatMode) {
        run(["repeat", mode == .off ? "1" : mode == .one ? "2" : "3"])
    }

    /// Commands go one after another on a queue of their own: a big cover being read must not hold up a press.
    private let commands = DispatchQueue(label: "notchisland.mediaremote.send", qos: .userInitiated)

    private func run(_ args: [String], then done: ((Bool) -> Void)? = nil) {
        guard let framework = Self.frameworkPath, let script = Self.scriptPath else { done?(false); return }
        commands.async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            p.arguments = [script, framework] + args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { done?(false); return }
            // (It waits up to two seconds for a player that doesn't answer.)
            let late = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: late)
            p.waitUntilExit()
            late.cancel()
            done?(p.terminationStatus == 0)
        }
    }
}
