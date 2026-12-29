import AppKit
import AVFoundation
import Combine

/// Looks after the record on the desktop: the room for the hour and the weather, a double-click on the turntable, and
/// the crackle of a needle in the groove.
final class SceneKeeper {
    private let model: IslandModel, prefs: Preferences
    private var cancellables = Set<AnyCancellable>()
    private var clock: Timer?, clicks: Any?
    private let crackle = Crackle()

    init(model: IslandModel) {
        self.model = model
        prefs = model.prefs
        prefs.$sceneFollows.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in self?.follow(on) }.store(in: &cancellables)
        model.weather.$current.map { $0?.code }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.look() }.store(in: &cancellables)
        Publishers.CombineLatest4(prefs.$desktopBackground, prefs.$lockBackground, prefs.$sceneClicks, prefs.$sceneCrackle).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &cancellables)
        model.media.$current.map { $0?.isPlaying ?? false }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.settle() }.store(in: &cancellables)
    }

    // MARK: The room for the moment

    private func follow(_ on: Bool) {
        clock?.invalidate(); clock = nil
        guard on else { return }
        look()
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in self?.look() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        clock = t
    }

    private func look() {
        guard prefs.sceneFollows else { return }
        let place = model.weather.coordinate, now = Date()
        let sun = place.flatMap { SkyMath.sun(on: now, latitude: $0.latitude, longitude: $0.longitude) }
        let hour = Calendar.current.component(.hour, from: now)
        let isDay = sun.map { now > $0.rise && now < $0.set.addingTimeInterval(-1800) } ?? (hour >= 7 && hour < 18)
        let code = model.weather.current?.code ?? 0, rains = prefs.weatherEnabled && ((51...67).contains(code) || (80...82).contains(code) || code >= 95)
        let scene: RecordScene = rains ? .rain : (isDay ? .day : .night)
        if prefs.recordScene != scene { prefs.recordScene = scene }
    }

    private func settle() {
        let isUp = prefs.desktopBackground && prefs.lockBackground == .vinyl
        if (isUp && prefs.sceneClicks) != (clicks != nil) {
            if let clicks { NSEvent.removeMonitor(clicks); self.clicks = nil } else {
                clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in if event.clickCount == 2 { self?.clicked(NSEvent.mouseLocation) } }
            }
        }
        crackle.set(isUp && model.media.isPlaying ? prefs.sceneCrackle : 0)
    }

    // MARK: Double-clicks on the desktop

    /// The turntable plays and pauses, the sleeve brings up the player, and the pile goes back a song.
    private func clicked(_ at: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(at) }), !prefs.sceneHiddenDisplays.contains(screen.localizedName), model.media.current != nil, Self.isDesktop(at) else { return }
        let clear = prefs.sceneSeeThrough, file = clear ? "cut" : prefs.recordScene.file, plan = RoomPlan.of(file)
        let r = RecordRoom.place(screen.frame.size, zoom: clear ? 1.5 * prefs.sceneSize : prefs.sceneFraming.zoom, fits: clear, scene: file)
        let p = CGPoint(x: (at.x - screen.frame.minX - r.minX) / r.width, y: (screen.frame.maxY - at.y - r.minY) / r.height)
        if Self.contains(plan.turntable, p) { model.media.playPause() } else if Self.contains(plan.sleeve, p) {
            guard let id = model.media.current?.appID, let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first else { return }
            Front.bring(app)
        } else if let top = plan.stack.last, Self.contains(top, p) { model.media.previousTrack() }
    }

    /// Whether a point is inside four corners.
    static func contains(_ quad: [CGPoint], _ p: CGPoint) -> Bool {
        var side: CGFloat = 0
        for i in 0..<quad.count {
            let a = quad[i], b = quad[(i + 1) % quad.count], cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
            if cross != 0 { if side != 0 && (cross > 0) != (side > 0) { return false }; side = cross }
        }
        return true
    }

    /// Nothing but the desktop under the pointer: no window, no Dock, no icon in the way.
    private static func isDesktop(_ at: NSPoint) -> Bool {
        let y = (NSScreen.screens.first?.frame.maxY ?? 0) - at.y, mine = ProcessInfo.processInfo.processIdentifier
        for info in (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? [] {
            guard (info[kCGWindowOwnerPID as String] as? Int32) != mine, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.05, (info[kCGWindowLayer as String] as? Int ?? 0) >= 0, (info[kCGWindowLayer as String] as? Int ?? 0) < 25,
                  let b = (info[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { continue }
            // (The Dock's window covers the whole screen; only its strip counts.)
            if (info[kCGWindowOwnerName as String] as? String) == "Dock" && b.height > 400 { continue }
            if b.contains(CGPoint(x: at.x, y: y)) { return false }
        }
        return true
    }
}

/// Dust and wear, made on the spot: small clicks now and then over a very quiet rumble.
private final class Crackle {
    private var engine: AVAudioEngine?, fade: Timer?, moved: NSObjectProtocol?, level = 0.0

    func set(_ level: Double) {
        self.level = level
        if level > 0.01, engine == nil { start() }
        guard let engine else { return }
        let mixer = engine.mainMixerNode, from = mixer.outputVolume, to = Float(level) * 0.5
        guard abs(from - to) > 0.001 || to == 0 else { return }
        fade?.invalidate()
        var step = 0
        let t = Timer(timeInterval: 0.04, repeats: true) { [weak self] timer in
            step += 1
            mixer.outputVolume = from + (to - from) * Float(step) / 20
            guard step >= 20 else { return }
            timer.invalidate()
            // Stopped altogether, so that the sound system can sleep.
            if to == 0 { self?.engine?.stop(); self?.engine = nil }
        }
        RunLoop.main.add(t, forMode: .common)
        fade = t
    }

    private func start() {
        let engine = AVAudioEngine(), rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2), let groove = Self.groove(format) else { return }
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        guard (try? engine.start()) != nil else { return }
        player.scheduleBuffer(groove, at: nil, options: .loops)
        player.play()
        self.engine = engine
        // Another output: macOS stops the engine, and without this the record would turn in silence.
        if let moved { NotificationCenter.default.removeObserver(moved) }
        moved = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self, weak engine] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let self, let engine, self.engine === engine, !engine.isRunning else { return }
                self.fade?.invalidate()
                self.engine = nil
                self.set(self.level)
            }
        }
    }

    /// Eighteen seconds that join up: ten turns of a record.
    private static func groove(_ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate, count = Int(rate * 18)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        var random = SeededRandom(seed: 4242)
        for c in 0..<2 {
            var low = 0.0, lower = 0.0
            for i in 0..<count {
                let white = random.next(in: -1...1)
                low += (white - low) * 0.012; lower += (low - lower) * 0.02
                channels[c][i] = Float(lower * 0.9 + white * 0.0035)
            }
        }
        func click(_ at: Int, _ size: Double, _ ring: Double) {
            let pan = random.next(in: 0.3...0.7), long = Int(rate * random.next(in: 0.0008...0.004))
            for i in 0..<long * 4 { let e = exp(-Double(i) / Double(long)), v = Float(size * e * sin(Double(i) * ring)), here = (at + i) % count; channels[0][here] += v * Float(1 - pan); channels[1][here] += v * Float(pan) }
        }
        for _ in 0..<170 { click(Int(random.next(in: 0...1) * Double(count - 1)), pow(random.next(in: 0...1), 3) * 0.5 + 0.03, random.next(in: 0.25...0.9)) }
        // One scratch that comes round with every turn.
        for turn in 0..<10 { click(Int(Double(turn) * rate * 1.8 + rate * 0.6), 0.22, 0.5) }
        return buffer
    }
}
