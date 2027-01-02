import SwiftUI

/// The Timer tab: a countdown/Focus timer and a stopwatch, switched with the buttons on the left.
struct TimerTabView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var stopwatch: Stopwatch

    init(model: IslandModel) {
        self.model = model
        stopwatch = model.stopwatch
    }

    private func show(_ mode: TimerMode) {
        if model.timerMode != mode { withAnimation(islandSpring) { model.timerMode = mode } }
    }

    /// It goes on while you're looking at something else.
    private func dot(_ mode: TimerMode) -> Color? {
        switch mode {
        case .timer: return model.timer.isRunning ? .orange : nil
        case .stopwatch: return stopwatch.isRunning ? .orange : nil
        case .sounds: return model.sounds.isOn ? .teal : nil
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            SideMenu(entries: TimerMode.allCases.map { .init(item: $0, name: $0.title, symbol: $0.symbol, dot: dot($0)) }, selection: $model.timerMode)

            ZStack {
                switch model.timerMode {
                case .timer:
                    CountdownView(stats: model.focusStats, timer: model.timer, prefs: model.prefs)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                case .stopwatch:
                    StopwatchView(stopwatch: stopwatch)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                case .sounds:
                    SoundsView(sounds: model.sounds)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        // What's running is what you came for, wherever it was started.
        .onAppear {
            let running = TimerMode.allCases.filter { dot($0) != nil }
            if let first = running.first, !running.contains(model.timerMode) { model.timerMode = first }
        }
        // (By voice, from Search or from a shortcut, while you're looking at another part of this page.)
        .onChange(of: model.timer.isRunning) { _, runs in if runs { show(.timer) } }
        .onChange(of: stopwatch.isRunning) { _, runs in if runs { show(.stopwatch) } }
    }
}

/// A ring with the time, the buttons beside it and a card with what goes with it. The timer and the stopwatch have them in the same
/// places, and so has a timer that runs: starting it changes what's on the buttons, not the page.
private struct DialPage<Dial: View, Keys: View, Card: View>: View {
    @ViewBuilder let dial: Dial
    @ViewBuilder let keys: Keys
    @ViewBuilder let card: Card

    var body: some View {
        DialLayout {
            dial
            VStack(spacing: 8) { keys }
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .islandCard()
                .staggerIn(0)
            card
                .padding(9)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .islandCard()
                .staggerIn(1)
        }
        .padding(.leading, 8)
    }
}

/// The ring grows with the island; the two cards share what's left.
private struct DialLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 560, height: 138))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard subviews.count == 3 else { return }
        let side = max(min(bounds.height - 14, max(124, bounds.width * 0.25), 180), 40)
        let card = max((bounds.width - side - 18 - 12) / 2, 0)
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: side, height: side))
        for n in 0...1 {
            subviews[n + 1].place(at: CGPoint(x: bounds.minX + side + 18 + CGFloat(n) * (card + 12), y: bounds.minY), proposal: ProposedViewSize(width: card, height: bounds.height))
        }
    }
}

/// What's on one of the small buttons: a number or a sign, and a word under it.
private struct KeyFace: View {
    var number = ""
    var symbol = ""
    let word: String

    var body: some View {
        VStack(spacing: 1) {
            Group {
                if symbol.isEmpty {
                    Text(number).font(.system(size: 17, weight: .semibold)).contentTransition(.numericText())
                } else {
                    Image(systemName: symbol).font(.system(size: 13, weight: .bold)).contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(height: 20)
            Text(word).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).fixedSize()
        }
    }
}

/// Quick countdowns and Focus (Pomodoro) sessions.
struct CountdownView: View {
    @ObservedObject var stats: FocusStats
    @ObservedObject var timer: QuickTimer
    @ObservedObject var prefs: Preferences
    /// Minutes set on the dial.
    @AppStorage("timerDialMinutes") private var picked = 10

    private var tint: Color { timer.kind.isBreak ? .green : .orange }

    var body: some View {
        DialPage {
            TimerDial(minutes: $picked, tint: tint, left: timer.isRunning ? timer.fractionRemaining : nil,
                      time: timer.isRunning ? timer.formatted : "\(picked):00", status: statusText)
                .wheelTarget(.dial, outset: 6) { steps in
                    if timer.isRunning { timer.add(minutes: steps) } else { picked = min(max(picked + Int(steps), 1), 60) }
                }
        } keys: {
            mainKey
            HStack(spacing: 8) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                    Button(action: key.run) { KeyFace(number: key.number, symbol: key.symbol, word: key.word) }
                        .accessibilityLabel(key.name)
                }
            }
            .buttonStyle(WideButtonStyle(prominent: false))
            .frame(maxHeight: 76)
            .help(timer.isRunning ? "" : "Change these in Settings → Time & Weather")
        } card: {
            ZStack(alignment: .topLeading) {
                if timer.kind.isPomodoro {
                    focusRuns.transition(.opacity)
                } else if timer.isRunning {
                    timerRuns.transition(.opacity)
                } else {
                    focusOffer.transition(.opacity)
                }
            }
        }
        .animation(islandSpring, value: timer.isRunning)
        .animation(islandSpring, value: timer.isPaused)
        .animation(islandSpring, value: timer.kind)
        .animation(islandSpring, value: timer.others.map(\.id))
    }

    private var statusText: String {
        if !timer.isRunning { return "Turn to set" }
        if timer.isPaused { return "Paused" }
        switch timer.kind {
        case .simple: return "Timer"
        case .focus(let round): return "Focus \(round) of \(timer.roundsTotal)"
        case .shortBreak: return "Break"
        case .longBreak: return "Long break"
        }
    }

    // MARK: Buttons

    /// Starts it, then pauses it.
    private var mainKey: some View {
        Button {
            if !timer.isRunning { timer.start(minutes: Double(picked)) } else if timer.isPaused { timer.resume() } else { timer.pause() }
        } label: {
            HStack {
                Label(timer.isRunning ? (timer.isPaused ? "Resume" : "Pause") : "Start", systemImage: timer.isRunning && !timer.isPaused ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                if !timer.isRunning {
                    Spacer(minLength: 4)
                    Text("\(picked) min").contentTransition(.numericText())
                }
            }
        }
        .buttonStyle(WideButtonStyle(tint: tint))
        .frame(maxHeight: 50)
    }

    private struct Key { var number = "", symbol = "", word: String, name: String, run: () -> Void }

    /// Three lengths to start with, or three things to do with the one that runs.
    private var keys: [Key] {
        guard timer.isRunning else {
            return prefs.timerPresets.map { minutes in Key(number: "\(minutes)", word: "min", name: "Start \(minutes) minutes") { timer.start(minutes: Double(minutes)) } }
        }
        return [Key(number: "+1", word: "min", name: "Add 1 minute") { timer.add(minutes: 1) },
                Key(number: "+5", word: "min", name: "Add 5 minutes") { timer.add(minutes: 5) },
                Key(symbol: "xmark", word: "Stop", name: "Stop") { timer.cancel() }]
    }

    // MARK: The card beside them

    private func line(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.white.opacity(0.6))
    }

    private var streak: some View {
        Label("\(stats.streak) days", systemImage: "flame.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange).help("Days in a row")
    }

    /// Nothing runs: a focus session to start.
    private var focusOffer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                CardTitle("Focus Session", symbol: "brain.head.profile", color: .orange)
                Spacer(minLength: 0)
                if stats.streak > 1 { streak }
            }
            line("\(prefs.pomodoroRounds) × \(prefs.pomodoroFocus) min, \(prefs.pomodoroShortBreak) min breaks")
            line(stats.todayMinutes == 0 ? "None yet today" : "\(stats.todayMinutes) min today, \(stats.weekMinutes) this week")
            Spacer(minLength: 2)
            Button {
                timer.startPomodoro(.init(
                    focus: Double(prefs.pomodoroFocus), shortBreak: Double(prefs.pomodoroShortBreak),
                    longBreak: Double(prefs.pomodoroLongBreak), rounds: prefs.pomodoroRounds
                ))
            } label: {
                Label("Start Focus", systemImage: "play.fill")
            }
            .buttonStyle(WideButtonStyle(prominent: false))
            .frame(height: 38)
        }
    }

    /// A focus session runs: how far it is, what comes next, and the other timers.
    private var focusRuns: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                CardTitle("Focus Session", symbol: "brain.head.profile", color: tint)
                Spacer(minLength: 0)
                if stats.streak > 1 { streak }
                another { Image(systemName: "plus") }.buttonStyle(IconButtonStyle(size: 20)).hint("Start a timer beside it")
            }
            HStack(spacing: 5) {
                ForEach(1...max(timer.roundsTotal, 1), id: \.self) { round in
                    GeometryReader { geo in
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(tint).frame(width: geo.size.width * done(round))
                    }
                    .clipShape(Capsule())
                }
            }
            .frame(height: 5)
            .padding(.vertical, 2)
            line(comesNext)
            if timer.others.isEmpty {
                line(stats.todayMinutes == 0 ? "Your first today" : "\(stats.todayMinutes) min today, \(stats.weekMinutes) this week")
                Spacer(minLength: 2)
            } else {
                otherTimers
            }
            Button { timer.skipPhase() } label: { Label(timer.kind.isBreak ? "Skip to Focus" : "Skip to Break", systemImage: "forward.end.fill") }
                .buttonStyle(WideButtonStyle(prominent: false))
                .frame(height: 38)
        }
    }

    /// A plain timer runs: what it's for, when it rings, and the others.
    private var timerRuns: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                CardTitle(timer.name.isEmpty ? "Timer" : timer.name, symbol: "bell.fill", color: .orange)
                Spacer(minLength: 0)
                if !timer.others.isEmpty { another { Image(systemName: "plus") }.buttonStyle(IconButtonStyle(size: 20)).hint("Start another beside it") }
            }
            line(timer.endDate.map { "Rings at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Waits until you resume it")
            if timer.others.isEmpty {
                Spacer(minLength: 2)
                another { Label("Another Timer", systemImage: "plus") }
                    .buttonStyle(WideButtonStyle(prominent: false))
                    .frame(height: 38)
                    .help("Runs beside this one")
            } else {
                otherTimers
            }
        }
    }

    /// The lengths for one more timer.
    private func another<Face: View>(@ViewBuilder _ face: @escaping () -> Face) -> some View {
        MenuButton {
            Set([1, 3, 5, 10, 15, 30, 60] + prefs.timerPresets).sorted().map { minutes in
                .item("\(minutes) min") { withAnimation(islandSpring) { _ = timer.start(minutes: Double(minutes)) } }
            }
        } label: { face() }
    }

    private var otherTimers: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 1) {
                ForEach(timer.others) { side in
                    OtherTimer(side: side, canComeForward: !timer.kind.isPomodoro) {
                        withAnimation(islandSpring) { timer.bringForward(side.id) }
                    } stop: {
                        withAnimation(islandSpring) { timer.cancelOther(side.id) }
                    }
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: .infinity)
    }

    /// How much of a round is behind you. The one you're in fills as you go.
    private func done(_ round: Int) -> Double {
        switch timer.kind {
        case .focus(let now): return round < now ? 1 : round == now ? 1 - timer.fractionRemaining : 0
        case .shortBreak(let now): return round <= now ? 1 : 0
        case .longBreak: return 1
        case .simple: return 0
        }
    }

    private var comesNext: String {
        let next = timer.nextPhase
        let what: String
        if case .focus(let round) = next { what = "Next: round \(round)" } else { what = "Next: \(Int(timer.minutes(of: next))) min break" }
        return what + (timer.endDate.map { " at \($0.formatted(date: .omitted, time: .shortened))" } ?? "")
    }
}

/// A timer beside the one in front. Click it to bring it there.
private struct OtherTimer: View {
    let side: QuickTimer.Side
    let canComeForward: Bool
    let show: () -> Void
    let stop: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(side.name.isEmpty ? QuickTime.describe(side.total) : side.name).lineLimit(1)
            Spacer(minLength: 4)
            TimelineView(.periodic(from: side.endDate.addingTimeInterval(-side.total - 60), by: 1)) { context in
                Text(QuickTimer.words(side.remaining(at: context.date))).monospacedDigit().foregroundStyle(.orange)
            }
            Button(action: stop) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                .buttonStyle(IconButtonStyle(size: 18))
                .hint("Stop this timer")
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.leading, 7).padding(.trailing, 3)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(hovering && canComeForward ? 0.09 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { if canComeForward { show() } }
        .onHover { inside in withAnimation(.easeOut(duration: 0.14)) { hovering = inside } }
        .help(canComeForward ? "Bring to the front" : "Runs beside your focus session")
    }
}

/// Calm sound to work or fall asleep to, made on the spot. Several together make a place: rain on a fireplace, waves at night.
struct SoundsView: View {
    @ObservedObject var sounds: FocusSounds

    var body: some View {
        HStack(spacing: 7) {
            ForEach(FocusSounds.Sound.allCases) { sound in
                let level = sounds.levels[sound], on = level != nil
                VStack(spacing: 6) {
                    Button { sounds.toggle(sound) } label: {
                        VStack(spacing: 7) {
                            Image(systemName: sound.symbol).font(.system(size: 22, weight: .medium)).symbolEffect(.variableColor.iterative, isActive: on).foregroundStyle(.white.opacity(on ? 1 : 0.75)).frame(height: 28)
                            Text(sound.title).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(TileStyle())
                    .help(on ? "Stop" : "Play \(sound.title.lowercased())")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    if let level { IslandSlider(value: level, symbol: "speaker.wave.1.fill", height: 18) { sounds.set(sound, max($0, 0.02)) }.padding(.horizontal, 7).padding(.bottom, 8).help("How loud").transition(.move(edge: .bottom).combined(with: .opacity)) }
                }
                .background {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LinearGradient(colors: [.teal.opacity(0.75), .blue.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)).opacity(on ? 1 : 0)
                }
                .islandCard()
                .animation(Motion.move, value: on)
            }
        }
    }
}

/// Stopwatch with laps. Hundredths are drawn only while this view is on screen.
struct StopwatchView: View {
    @ObservedObject var stopwatch: Stopwatch

    private struct Lap: Identifiable {
        let number: Int
        /// How long it took, and the time at its end.
        let took: TimeInterval, at: TimeInterval
        var id: Int { number }
    }

    /// The newest first.
    private var laps: [Lap] {
        let ends = stopwatch.laps
        return ends.indices.map { Lap(number: ends.count - $0, took: ends[$0] - ($0 + 1 < ends.count ? ends[$0 + 1] : 0), at: ends[$0]) }
    }

    var body: some View {
        DialPage {
            // As often as the screen itself, so the hundredths run instead of jumping.
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !stopwatch.isRunning)) { context in
                StopwatchDial(elapsed: stopwatch.elapsed(at: context.date), isRunning: stopwatch.isRunning, status: status)
            }
        } keys: {
            Button { withAnimation(islandSpring) { stopwatch.toggle() } } label: {
                Label(stopwatch.isRunning ? "Pause" : (stopwatch.hasTime ? "Resume" : "Start"), systemImage: stopwatch.isRunning ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(WideButtonStyle(tint: .orange))
            .frame(maxHeight: 50)
            // One place for both, as in the Clock app: laps while it runs, back to zero once it's stopped.
            Button { withAnimation(islandSpring) { stopwatch.isRunning ? stopwatch.lap() : stopwatch.reset() } } label: {
                KeyFace(symbol: resets ? "arrow.counterclockwise" : "flag.fill", word: resets ? "Reset" : "Lap")
            }
            .accessibilityLabel(resets ? "Reset" : "Lap")
            .buttonStyle(WideButtonStyle(prominent: false))
            .frame(maxHeight: 76)
            .disabled(!stopwatch.hasTime)
        } card: {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle("Laps", symbol: "flag.checkered", color: .orange)
                if stopwatch.laps.isEmpty {
                    EmptyHint(symbol: "flag.checkered", text: "Press Lap while it runs")
                } else {
                    list
                }
            }
        }
    }

    private var resets: Bool { stopwatch.hasTime && !stopwatch.isRunning }

    private var status: String {
        guard stopwatch.hasTime else { return "Ready" }
        guard stopwatch.isRunning else { return "Paused" }
        return stopwatch.laps.isEmpty ? "Running" : "Lap \(stopwatch.laps.count + 1)"
    }

    private var list: some View {
        let laps = laps, times = laps.map(\.took)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 5) {
                // The one you're in counts along.
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !stopwatch.isRunning)) { context in
                    let now = stopwatch.elapsed(at: context.date)
                    row(laps.count + 1, took: now - (laps.first?.at ?? 0), at: now, color: .white)
                }
                // By number, so that a new one slides in at the top and the others keep their place.
                ForEach(laps) { lap in
                    row(lap.number, took: lap.took, at: lap.at, color: color(lap.took, among: times))
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The fastest green and the slowest red, as in the Clock app.
    private func color(_ took: TimeInterval, among times: [TimeInterval]) -> Color {
        guard times.count > 1 else { return .white }
        return took == times.min() ? .green : took == times.max() ? Color(red: 1, green: 0.42, blue: 0.38) : .white
    }

    private func row(_ number: Int, took: TimeInterval, at total: TimeInterval, color: Color) -> some View {
        HStack(spacing: 6) {
            Text("Lap \(number)").foregroundStyle(.white.opacity(0.6))
            Spacer(minLength: 4)
            Text(formatStopwatch(took, hundredths: true)).foregroundStyle(color)
            Text(formatStopwatch(total, hundredths: false)).foregroundStyle(.white.opacity(0.45)).frame(width: 46, alignment: .trailing)
        }
        .font(.system(size: 11.5, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
    }
}

/// Once around in a minute. It fills in one and empties in the next, so the ring never jumps at the top.
private struct StopwatchDial: View {
    let elapsed: TimeInterval
    let isRunning: Bool
    let status: String

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height), k = size / 124
            let turn = (elapsed / 60).truncatingRemainder(dividingBy: 1), fills = Int(elapsed / 60) % 2 == 0
            ZStack {
                DialRing(from: fills ? 0 : turn, to: fills ? turn : 1, tint: .orange, line: 8 * k)
                DialTicks().stroke(.white.opacity(0.35), lineWidth: 1).padding(8 * k + 4)
                DialTime(time: formatStopwatch(elapsed, hundredths: true), status: status, tint: elapsed > 0 ? .orange : .white, scale: k)
                    .contentTransition(isRunning ? .identity : .numericText())
            }
            .frame(width: size, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel("Stopwatch")
        .accessibilityValue(formatStopwatch(elapsed, hundredths: false))
    }
}

private struct DialRing: View {
    var from = 0.0
    let to: Double
    let tint: Color
    let line: CGFloat

    var body: some View {
        ZStack {
            Circle().inset(by: line / 2).stroke(.white.opacity(0.12), lineWidth: line)
            Circle().inset(by: line / 2)
                .trim(from: min(max(from, 0), 1), to: min(max(to, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

private struct DialTime: View {
    let time: String
    let status: String
    let tint: Color
    let scale: CGFloat

    /// The more there is to show, the smaller, so it never comes near the ring.
    private var size: CGFloat {
        switch time.count {
        case ...5: return 26
        case 6: return 24
        case 7: return 22
        default: return 19
        }
    }

    var body: some View {
        VStack(spacing: 1) {
            Text(time)
                .font(.system(size: size * scale, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tint)
            Text(status)
                .font(.system(size: 10 * scale, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
        }
        .lineLimit(1)
        .fixedSize()
        .allowsHitTesting(false)
    }
}

/// An egg-timer dial: drag around it to set up to an hour. Each minute clicks under your finger.
/// Once a timer runs, its ring fills up and shows what's left.
struct TimerDial: View {
    @Binding var minutes: Int
    let tint: Color
    /// How much is left of the timer that runs (0…1).
    let left: Double?
    let time: String
    let status: String
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height), k = size / 124
            let line = 8 * k
            let radius = size / 2 - line / 2
            let turn = Double(minutes) / 60
            ZStack {
                DialRing(to: left ?? turn, tint: tint, line: line)
                    .animation(.spring(response: 0.5, dampingFraction: 0.85), value: left)
                ZStack {
                    DialTicks().stroke(.white.opacity(0.35), lineWidth: 1).padding(line + 4)
                    Circle()
                        .fill(.white)
                        .frame(width: (dragging ? 19 : 15) * k, height: (dragging ? 19 : 15) * k)
                        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                        .offset(x: CGFloat(sin(turn * 2 * Double.pi)) * radius, y: -CGFloat(cos(turn * 2 * Double.pi)) * radius)
                }
                .opacity(left == nil ? 1 : 0)
                DialTime(time: time, status: status, tint: left == nil ? .white : tint, scale: k)
                    .contentTransition(.numericText(countsDown: left != nil))
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        dragging = true
                        let x = Double(value.location.x - size / 2), y = Double(value.location.y - size / 2)
                        guard x * x + y * y > 100 else { return }
                        var angle = atan2(x, -y) / (2 * Double.pi)
                        if angle < 0 { angle += 1 }
                        var new = Int((angle * 60).rounded())
                        // Don't jump between an hour and a minute at the top of the dial.
                        if minutes > 45 && new < 15 { new = 60 } else if minutes < 15 && new > 45 { new = 1 }
                        new = min(max(new, 1), 60)
                        guard new != minutes else { return }
                        minutes = new
                        if Preferences.shared.haptics {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }
                    }
                    .onEnded { _ in dragging = false },
                including: left == nil ? .all : .subviews
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: minutes)
            .animation(Motion.quick, value: dragging)
        }
        .accessibilityElement()
        .accessibilityLabel(left == nil ? "Timer length" : "Time left")
        .accessibilityValue(left == nil ? "\(minutes) minutes" : time)
        .accessibilityAdjustableAction { direction in
            guard left == nil else { return }
            minutes = min(max(minutes + (direction == .increment ? 1 : -1), 1), 60)
        }
    }
}

private struct DialTicks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        for i in 0..<12 {
            let angle = Double(i) / 12 * 2 * Double.pi
            let dx = CGFloat(sin(angle)), dy = -CGFloat(cos(angle))
            path.move(to: CGPoint(x: rect.midX + dx * radius, y: rect.midY + dy * radius))
            path.addLine(to: CGPoint(x: rect.midX + dx * (radius - 4), y: rect.midY + dy * (radius - 4)))
        }
        return path
    }
}
