import Foundation

/// Countdown timer with pause support and a Pomodoro (focus / break cycle) mode.
final class QuickTimer: ObservableObject {
    enum Kind: Equatable {
        case simple
        case focus(round: Int)
        case shortBreak(round: Int)
        case longBreak

        var label: String {
            switch self {
            case .simple: return "Timer"
            case .focus: return "Focus"
            case .shortBreak: return "Break"
            case .longBreak: return "Long Break"
            }
        }

        var isPomodoro: Bool { self != .simple }
        var isBreak: Bool {
            switch self {
            case .shortBreak, .longBreak: return true
            default: return false
            }
        }
    }

    struct PomodoroConfig {
        var focus: Double, shortBreak: Double, longBreak: Double, rounds: Int
    }

    @Published private(set) var endDate: Date?
    @Published private(set) var pausedRemaining: TimeInterval?
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var total: TimeInterval = 0
    @Published private(set) var kind: Kind = .simple
    /// What it's for ("Pasta"), if you said.
    @Published var name = ""

    /// Called when a plain timer ends.
    var onFinish: ((String) -> Void)?
    /// Called when a Pomodoro phase changes (new phase).
    var onPhaseChange: ((Kind) -> Void)?
    /// Called with the minutes of each Focus phase that runs to completion (for statistics).
    var onFocusCompleted: ((Double) -> Void)?

    /// A timer that runs beside the one in front: the pasta while you're in a focus session.
    struct Side: Identifiable, Equatable {
        let id: UUID
        var name: String
        var total: TimeInterval
        var endDate: Date
        /// Set while it's paused.
        var paused: TimeInterval?

        func remaining(at date: Date) -> TimeInterval { paused ?? max(endDate.timeIntervalSince(date), 0) }
    }
    /// The other timers, the next to end first.
    @Published private(set) var others: [Side] = []

    private var ticker: Timer?
    private var config = PomodoroConfig(focus: 25, shortBreak: 5, longBreak: 15, rounds: 4)

    var isRunning: Bool { endDate != nil || pausedRemaining != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var formatted: String { Self.words(remaining) }
    var fractionRemaining: Double { total > 0 ? min(1, remaining / total) : 0 }
    var roundsTotal: Int { config.rounds }

    /// Whole seconds, rounded up. (A hair of slack: the clock may tick a few thousandths early.)
    static func words(_ seconds: TimeInterval) -> String { formatTime(max(seconds - 0.05, 0).rounded(.up)) }

    /// Starts a timer. With one already running they run side by side: a plain one makes way in front for one that
    /// ends sooner, a focus session stays. Returns the new timer's id when it isn't the one in front.
    @discardableResult
    func start(minutes: Double, name: String = "") -> UUID? {
        let seconds = minutes * 60
        if isRunning {
            if kind.isPomodoro || isPaused || seconds >= remaining {
                let side = Side(id: UUID(), name: name, total: seconds, endDate: Date().addingTimeInterval(seconds))
                add(side)
                return side.id
            }
            setAside()
        }
        kind = .simple
        self.name = name
        begin(seconds: seconds)
        return nil
    }

    private func add(_ side: Side) {
        let now = Date()
        others = (others + [side]).sorted { $0.remaining(at: now) < $1.remaining(at: now) }
        if ticker == nil { startTicker() }
    }

    /// Moves the plain timer in front to the side.
    private func setAside() {
        guard isRunning, !kind.isPomodoro else { return }
        add(Side(id: UUID(), name: name, total: total, endDate: endDate ?? Date().addingTimeInterval(remaining), paused: pausedRemaining))
    }

    func cancelOther(_ id: UUID) { others.removeAll { $0.id == id } }

    /// Brings one of the others to the front. (A focus session keeps its place.)
    func bringForward(_ id: UUID) {
        guard !kind.isPomodoro, let side = others.first(where: { $0.id == id }) else { return }
        others.removeAll { $0.id == id }
        setAside()
        show(side)
    }

    private func show(_ side: Side) {
        kind = .simple
        name = side.name
        total = side.total
        remaining = side.remaining(at: Date())
        pausedRemaining = side.paused
        endDate = side.paused == nil ? side.endDate : nil
        startTicker()
    }

    func startPomodoro(_ config: PomodoroConfig) {
        setAside()
        self.config = config
        name = ""
        kind = .focus(round: 1)
        begin(seconds: config.focus * 60)
    }

    /// Skips to the next Pomodoro phase.
    func skipPhase() {
        guard kind.isPomodoro else { return cancel() }
        advancePomodoro()
    }

    func add(minutes: Double) {
        // Taking time away stops short of zero, so it can't end by accident.
        let extra = max(minutes * 60, min(5 - remaining, 0))
        if let paused = pausedRemaining {
            pausedRemaining = paused + extra
            remaining = paused + extra
        } else if let endDate {
            self.endDate = endDate.addingTimeInterval(extra)
            tick()
            // (A part of a minute moves the moment the seconds change.)
            if self.endDate != nil { startTicker() }
        } else {
            start(minutes: minutes)
            return
        }
        // (Ten minutes and five more are fifteen, also when some of the ten are over.)
        total = max(total + max(extra, 0), remaining)
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = max(0, endDate.timeIntervalSinceNow)
        remaining = pausedRemaining ?? 0
        self.endDate = nil
        startTicker()
    }

    func resume() {
        guard let paused = pausedRemaining else { return }
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(paused)
        startTicker()
    }

    /// Ends the timer in front. The next one takes its place.
    func cancel() {
        if let next = others.first {
            others.removeFirst()
            return show(next)
        }
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        pausedRemaining = nil
        remaining = 0
        kind = .simple
        name = ""
    }

    private func begin(seconds: Double) {
        total = seconds
        pausedRemaining = nil
        endDate = Date().addingTimeInterval(seconds)
        remaining = seconds
        startTicker()
    }

    private func startTicker() {
        ticker?.invalidate()
        ticker = nil
        guard endDate != nil || !others.isEmpty else { return }
        // One tick per second is all the display needs, right as the seconds change. Ticks at any other moment,
        // each a little late, now and then left out a second.
        let t = Timer(fire: Date().addingTimeInterval(Self.untilNextSecond(endDate?.timeIntervalSinceNow ?? 1)), interval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    /// How long until a countdown with this much left shows its next number.
    static func untilNextSecond(_ left: TimeInterval) -> TimeInterval {
        let part = max(left, 0).truncatingRemainder(dividingBy: 1)
        return part < 0.02 ? part + 1 : part
    }

    private func tick() {
        let now = Date()
        for side in others where side.paused == nil && side.endDate.timeIntervalSince(now) <= 0.05 {
            others.removeAll { $0.id == side.id }
            onFinish?(side.name)
        }
        guard let endDate else {
            if others.isEmpty { ticker?.invalidate(); ticker = nil }
            return
        }
        let left = max(0, endDate.timeIntervalSinceNow)
        remaining = left
        guard left <= 0.05 else { return }
        if kind.isPomodoro {
            if case .focus = kind { onFocusCompleted?(config.focus) }
            advancePomodoro()
        } else {
            let finished = name
            cancel()
            onFinish?(finished)
        }
    }

    /// What follows this part of a focus session.
    var nextPhase: Kind {
        switch kind {
        case .focus(let round): return round >= config.rounds ? .longBreak : .shortBreak(round: round)
        case .shortBreak(let round): return .focus(round: round + 1)
        case .longBreak, .simple: return .focus(round: 1)
        }
    }

    /// How long a part of a focus session takes.
    func minutes(of phase: Kind) -> Double {
        switch phase {
        case .focus: return config.focus
        case .shortBreak: return config.shortBreak
        case .longBreak: return config.longBreak
        case .simple: return 0
        }
    }

    private func advancePomodoro() {
        let next = nextPhase
        kind = next
        begin(seconds: minutes(of: next) * 60)
        onPhaseChange?(next)
    }
}
