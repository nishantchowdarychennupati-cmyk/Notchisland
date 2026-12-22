import AppKit

/// Screen Time: how long you've used each app today and this week.
///
/// macOS doesn't let other apps read its Screen Time data, so NotchIsland keeps its own count on this
/// Mac only. It's event-driven: it notes when the front app changes, pauses while the screen sleeps or
/// locks, and doesn't count time when you've been away for more than 5 minutes.
final class ScreenTimeTracker: ObservableObject {
    struct Usage: Identifiable, Equatable {
        let bundleID: String
        let name: String
        let seconds: Double
        var id: String { bundleID }
    }

    @Published private(set) var revision = 0

    private var current: (bundleID: String, since: Date)?
    private var log: [String: [String: Double]]   // "yyyy-MM-dd" → bundleID → seconds
    private var observers: [NSObjectProtocol] = []
    private var flushTimer: Timer?
    private var names: [String: String] = [:]
    private var isRunning = false

    private static let key = "screenTimeLog"
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {
        log = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: [String: Double]] ?? [:]
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            self?.switchTo(app)
        })
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.pause() })
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.switchTo(NSWorkspace.shared.frontmostApplication)
            })
        }
        switchTo(NSWorkspace.shared.frontmostApplication)
        // Write the running total now and then (and trim long idle stretches).
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        flushTimer = t
    }

    func stop() {
        pause()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        flushTimer?.invalidate()
        flushTimer = nil
        isRunning = false
    }

    private func switchTo(_ app: NSRunningApplication?) {
        pause()
        guard let app, let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
        names[id] = app.localizedName ?? id
        current = (id, Date())
    }

    private func pause() {
        guard let current else { return }
        add(Date().timeIntervalSince(current.since), to: current.bundleID)
        self.current = nil
        persist()
    }

    private func tick() {
        guard let current else { return }
        let idle = IdleMonitor.secondsIdle
        if idle > 300 {
            // Away: count only up to when you left.
            let activeUntil = Date().addingTimeInterval(-idle)
            add(max(0, activeUntil.timeIntervalSince(current.since)), to: current.bundleID)
            self.current = (current.bundleID, Date())
        } else {
            add(Date().timeIntervalSince(current.since), to: current.bundleID)
            self.current = (current.bundleID, Date())
        }
        persist()
    }

    private func add(_ seconds: Double, to bundleID: String) {
        guard seconds > 0, seconds < 24 * 3600 else { return }
        let day = Self.formatter.string(from: Date())
        log[day, default: [:]][bundleID, default: 0] += seconds
        revision += 1
    }

    private func persist() {
        // Keep two weeks.
        if log.count > 14 {
            let keep = log.keys.sorted().suffix(14)
            log = log.filter { keep.contains($0.key) }
        }
        UserDefaults.standard.set(log, forKey: Self.key)
    }

    // MARK: Reading

    private func seconds(on date: Date) -> [String: Double] {
        var day = log[Self.formatter.string(from: date)] ?? [:]
        if Calendar.current.isDateInToday(date), let current {
            day[current.bundleID, default: 0] += Date().timeIntervalSince(current.since)
        }
        return day
    }

    func today() -> [Usage] {
        seconds(on: Date())
            .map { Usage(bundleID: $0.key, name: name(for: $0.key), seconds: $0.value) }
            .sorted { $0.seconds > $1.seconds }
    }

    var todayTotal: Double { seconds(on: Date()).values.reduce(0, +) }

    /// Totals for the last 7 days, oldest first.
    func week() -> [(day: Date, seconds: Double)] {
        (0..<7).reversed().map { back in
            let day = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            return (day, seconds(on: day).values.reduce(0, +))
        }
    }

    private var lookingUp: Set<String> = []

    /// The app's name. If it isn't known yet it's looked up in the background and the list updates.
    func name(for bundleID: String) -> String {
        if let known = names[bundleID] { return known }
        if lookingUp.insert(bundleID).inserted {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
                let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                DispatchQueue.main.async {
                    self?.names[bundleID] = name
                    self?.revision += 1
                }
            }
        }
        // Something readable meanwhile: "com.apple.Safari" → "Safari".
        return bundleID.components(separatedBy: ".").last ?? bundleID
    }
}

func formatDuration(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 60 { return "\(minutes)m" }
    return "\(minutes / 60)h \(minutes % 60)m"
}
