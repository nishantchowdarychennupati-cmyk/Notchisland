import AppKit
import AVFoundation
import Vision

/// Eye and stretch breaks that know when not to interrupt.
final class BreakKeeper: ObservableObject {
    enum Kind { case eyes, stretch }
    enum Phase: Equatable {
        case none
        /// Ten seconds' notice.
        case soon(Kind, Date)
        case on(Kind, until: Date, length: Double)
    }

    struct Day: Codable, Equatable {
        var seconds = 0.0
        var taken = 0
        var due = 0
        var longest = 0.0
        /// Out of a hundred: short sessions and breaks you didn't skip.
        var balance: Int {
            guard seconds > 600 else { return 100 }
            let rested = due == 0 ? 1 : Double(min(taken, due)) / Double(due)
            let session = min(max((longest - 1500) / 6000, 0), 1)
            return Int((100 - 45 * (1 - rested) - 35 * session - 20 * min(max((seconds - 6 * 3600) / (5 * 3600), 0), 1)).rounded())
        }
    }

    @Published private(set) var phase = Phase.none
    @Published private(set) var days: [String: Day]
    /// When the next eye break is due, if you keep working.
    @Published private(set) var next: Date?
    @Published private(set) var isWaiting = false
    @Published private(set) var extended = false

    private let store = DeskStore.shared
    private let mic: MicMonitor
    private var timer: Timer?
    private var sinceEyes = 0.0, sinceStretch = 0.0, session = 0.0
    /// Seconds not written down yet.
    private var unwritten = 0.0, unsaved = 0.0
    private var lastTick = Date()
    private var heldAt = Date.distantPast
    private var isTrial = false
    /// The desk display counts as time away.
    var isAway = false
    /// Tests of the look don't count.
    var isPreview: Bool { isTrial }

    init(mic: MicMonitor) {
        self.mic = mic
        days = (UserDefaults.standard.data(forKey: "breakDays")).flatMap { try? JSONDecoder().decode([String: Day].self, from: $0) } ?? [:]
    }

    private static let names: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func day(_ back: Int = 0) -> Day { days[Self.names.string(from: Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date())] ?? Day() }

    /// Days in a row with a balance worth keeping.
    var streak: Int {
        var count = 0
        for back in 0..<400 {
            let d = day(back)
            if back == 0 && d.seconds < 1800 { continue }
            guard d.seconds >= 1800, d.balance >= 60 else { break }
            count += 1
        }
        return count
    }

    func setRunning(_ on: Bool) {
        guard on != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard on else { next = nil; if !isTrial { phase = .none }; return }
        lastTick = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func change(_ edit: (inout Day) -> Void) {
        let key = Self.names.string(from: Date())
        var d = days[key] ?? Day()
        edit(&d)
        days[key] = d
        if days.count > 120 { for old in days.keys.sorted().dropLast(120) { days[old] = nil } }
    }

    private func save() { if let data = try? JSONEncoder().encode(days) { UserDefaults.standard.set(data, forKey: "breakDays") } }

    private func tick() {
        let now = Date(), step = min(now.timeIntervalSince(lastTick), 5), s = store.s
        lastTick = now
        if case .soon(let kind, let start) = phase {
            if now >= start { shouldWait ? postpone(1, free: true) : begin(kind) }
            return
        }
        if case .on(let kind, let until, _) = phase {
            if now >= until { finish(kind, taken: true) }
            return
        }
        guard s.breaks || s.posture else { return }
        let idle = IdleMonitor.secondsIdle
        guard isOfficeTime, !isAway else {
            (sinceEyes, sinceStretch, session) = (0, 0, 0)
            if next != nil { next = nil }
            return
        }
        // Counted from typing and pointing. Being away for a while is a break too.
        if idle > 45 {
            if idle > Double(max(s.eyeSeconds, 60)) { sinceEyes = 0 }
            if idle > Double(s.stretchLength * 60) { sinceStretch = 0; session = 0 }
            return
        }
        sinceEyes += step
        sinceStretch += step
        session += step
        // (Written down now and then; the counters themselves cost nothing. Added up rather than "every twentieth
        // second": the clock doesn't tick in whole ones, so some were counted twice and others not at all.)
        unwritten += step
        if unwritten >= 20 {
            let more = unwritten
            unwritten = 0
            unsaved += more
            change { $0.seconds += more; $0.longest = max($0.longest, session) }
            if unsaved >= 120 { unsaved = 0; save() }
        }
        guard s.breaks else { return }
        let due = now.addingTimeInterval(Double(s.eyeMinutes * 60) - sinceEyes)
        if next.map({ abs($0.timeIntervalSince(due)) > 2 }) ?? true { next = due }
        let kind: Kind? = s.stretch && sinceStretch >= Double(s.stretchMinutes * 60) ? .stretch : (sinceEyes >= Double(s.eyeMinutes * 60) ? .eyes : nil)
        guard let kind else { return }
        let wait = shouldWait
        if isWaiting != wait { isWaiting = wait }
        guard !wait else { return }
        extended = false
        phase = .soon(kind, now.addingTimeInterval(10))
    }

    // MARK: When not to

    private var isOfficeTime: Bool {
        let s = store.s
        guard s.officeHours else { return true }
        let c = Calendar.current, now = Date(), minute = c.component(.hour, from: now) * 60 + c.component(.minute, from: now), day = c.component(.weekday, from: now)
        if s.officeFrom <= s.officeUntil { return s.officeDays.contains(day) && minute >= s.officeFrom && minute < s.officeUntil }
        // Past midnight: the early hours belong to the day before.
        return (minute >= s.officeFrom && s.officeDays.contains(day)) || (minute < s.officeUntil && s.officeDays.contains(day == 1 ? 7 : day - 1))
    }

    /// A call, a shared screen, a film, a game, or being in the middle of typing or dragging.
    private var shouldWait: Bool {
        guard store.s.smartPause, !isTrial else { return false }
        if mic.isInUse || Self.isScreenWatched || IdleMonitor.somethingKeepsDisplayAwake || Self.isFullScreen {
            heldAt = Date()
            return true
        }
        if Date().timeIntervalSince(heldAt) < 60 { return true }
        return NSEvent.pressedMouseButtons != 0 || CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1.5
    }

    static var isInCall: ((MicMonitor) -> Bool) = { $0.isInUse || isScreenWatched }

    private static let watcher: (@convention(c) () -> Bool)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let symbol = dlsym(library, "SLSIsScreenWatcherPresent") ?? dlsym(library, "CGSIsScreenWatcherPresent") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
    }()
    static var isScreenWatched: Bool { watcher?() ?? false }

    /// In a full-screen space there's no menu bar on screen.
    static var isFullScreen: Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return !list.contains { ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)) }
    }

    // MARK: The break

    func start(_ kind: Kind = .eyes, trial: Bool = false) {
        isTrial = trial
        begin(kind)
        // A trial has to end by itself when breaks are off.
        if timer == nil, case .on(_, let until, _) = phase {
            DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSinceNow) { [weak self] in
                if case .on(let kind, let now, _)? = self?.phase, now == until { self?.finish(kind, taken: true) }
            }
        }
    }

    private func begin(_ kind: Kind) {
        let length = kind == .eyes ? Double(store.s.eyeSeconds) : Double(store.s.stretchLength * 60)
        phase = .on(kind, until: Date().addingTimeInterval(length), length: length)
    }

    private func finish(_ kind: Kind, taken: Bool) {
        phase = .none
        if taken && store.s.bowl { Chime.play(.bowl, volume: store.s.chimeVolume * 0.8) }
        if !isTrial {
            change { $0.due += 1; if taken { $0.taken += 1 } }
            save()
            sinceEyes = 0
            if kind == .stretch { sinceStretch = 0; session = 0 }
        }
        isTrial = false
    }

    func skip() {
        switch phase {
        case .soon(let kind, _), .on(let kind, _, _): finish(kind, taken: false)
        case .none: break
        }
    }

    /// Later: by one or five minutes. Strict breaks allow it once.
    func postpone(_ minutes: Double, free: Bool = false) {
        guard case .soon(let kind, _) = phase else { return }
        phase = .none
        if !free { extended = true }
        let s = store.s
        if kind == .stretch { sinceStretch = Double(s.stretchMinutes * 60) - minutes * 60 }
        sinceEyes = Double(s.eyeMinutes * 60) - minutes * 60
    }
    var canPostpone: Bool { !store.s.strict || !extended }
}

/// Notices slouching and forgetting to blink. Pictures are looked at on this Mac twice a second and dropped at once.
final class PostureWatch: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Trouble { case slouch, blink }
    @Published private(set) var trouble: Trouble?
    @Published private(set) var isLearning = false
    @Published private(set) var isOn = false

    private let store = DeskStore.shared
    private let queue = DispatchQueue(label: "notchisland.posture", qos: .utility)
    private var session: AVCaptureSession?
    private var lastLook = Date.distantPast
    private var samples: [(y: Double, size: Double)] = []
    private var badSince: Date?
    private var blinkedAt = Date()
    private var openness: [Double] = []

    func setOn(_ on: Bool) {
        guard on != isOn else { return }
        isOn = on
        guard on else {
            let old = session
            session = nil
            queue.async { old?.stopRunning() }
            return trouble = nil
        }
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self, granted else { return DispatchQueue.main.async { self?.isOn = false } }
            self.queue.async {
                guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera) else { return }
                let session = AVCaptureSession(), output = AVCaptureVideoDataOutput()
                session.sessionPreset = .vga640x480
                guard session.canAddInput(input), session.canAddOutput(output) else { return }
                session.addInput(input)
                output.alwaysDiscardsLateVideoFrames = true
                output.setSampleBufferDelegate(self, queue: self.queue)
                session.addOutput(output)
                session.startRunning()
                DispatchQueue.main.async { if self.isOn { self.session = session } else { self.queue.async { session.stopRunning() } } }
            }
        }
    }

    /// The way you sit in the next few seconds is "upright".
    func learn() {
        isLearning = true
        queue.async { self.samples = [] }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.queue.async {
                let list = self.samples
                DispatchQueue.main.async {
                    self.isLearning = false
                    guard list.count > 2 else { return }
                    self.store.s.uprightY = list.map(\.y).reduce(0, +) / Double(list.count)
                    self.store.s.uprightSize = list.map(\.size).reduce(0, +) / Double(list.count)
                }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(lastLook) >= 0.5, let picture = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastLook = Date()
        let request = VNDetectFaceLandmarksRequest()
        try? VNImageRequestHandler(cvPixelBuffer: picture, orientation: .up).perform([request])
        guard let face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }) else {
            (badSince, blinkedAt) = (nil, Date())
            return settle(nil)
        }
        let y = Double(face.boundingBox.midY), size = Double(face.boundingBox.height)
        samples.append((y, size))
        if samples.count > 20 { samples.removeFirst() }
        func opening(_ eye: VNFaceLandmarkRegion2D?) -> Double? {
            guard let points = eye?.normalizedPoints, points.count > 3 else { return nil }
            let xs = points.map(\.x), ys = points.map(\.y)
            return Double((ys.max()! - ys.min()!) / max(xs.max()! - xs.min()!, 0.001))
        }
        if let left = opening(face.landmarks?.leftEye), let right = opening(face.landmarks?.rightEye) {
            let now = (left + right) / 2
            openness.append(now)
            if openness.count > 120 { openness.removeFirst() }
            if now < openness.sorted()[openness.count / 2] * 0.72 { blinkedAt = Date() }
        }
        let s = store.s
        var slouching = false
        if s.uprightSize > 0 { slouching = s.uprightY - y > 0.11 || size > s.uprightSize * 1.28 }
        if !slouching { badSince = nil } else if badSince == nil { badSince = Date() }
        if let badSince, Date().timeIntervalSince(badSince) > 8 { settle(.slouch) } else if Date().timeIntervalSince(blinkedAt) > 45 { settle(.blink) } else { settle(nil) }
    }

    private func settle(_ now: Trouble?) {
        DispatchQueue.main.async {
            guard self.trouble != now, self.isOn || now == nil else { return }
            if now == nil, self.trouble != nil { Chime.play(.clear, volume: self.store.s.chimeVolume * 0.7) }
            self.trouble = now
        }
    }
}
