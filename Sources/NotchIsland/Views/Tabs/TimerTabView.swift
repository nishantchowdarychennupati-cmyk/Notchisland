import SwiftUI

/// The Timer tab: a countdown/Focus timer and a stopwatch, switched with the buttons on the left.
struct TimerTabView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var stopwatch: Stopwatch

    init(model: IslandModel) {
        self.model = model
        stopwatch = model.stopwatch
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 6) {
                ForEach(TimerMode.allCases) { mode in
                    Button { withAnimation(islandSpring) { model.timerMode = mode } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mode.symbol)
                            Text(mode.title).lineLimit(1).fixedSize()
                            Spacer(minLength: 0)
                            if mode == .stopwatch && stopwatch.isRunning && model.timerMode != .stopwatch {
                                Circle().fill(Color.orange).frame(width: 5, height: 5)
                            }
                            if mode == .timer && model.timer.isRunning && model.timerMode != .timer {
                                Circle().fill(Color.orange).frame(width: 5, height: 5)
                            }
                            if mode == .sounds && model.sounds.playing != nil && model.timerMode != .sounds {
                                Circle().fill(Color.teal).frame(width: 5, height: 5)
                            }
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.white.opacity(model.timerMode == mode ? 0.15 : 0)))
                        .foregroundStyle(model.timerMode == mode ? Color.white : Color.white.opacity(0.55))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 112)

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
        HStack(spacing: 18) {
            ZStack {
                if timer.isRunning {
                    RingGauge(value: timer.fractionRemaining, color: tint, lineWidth: 8)
                        .transition(.opacity)
                } else {
                    TimerDial(minutes: $picked, tint: tint)
                        .transition(.opacity)
                }
                VStack(spacing: 1) {
                    Text(timer.isRunning ? timer.formatted : "\(picked):00")
                        .font(.system(size: 26, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.isRunning ? tint : Color.white)
                        .contentTransition(.numericText(countsDown: true))
                    Text(statusText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .allowsHitTesting(false)
            }
            .frame(width: 124, height: 124)
            .wheelTarget(.dial, outset: 6) { steps in
                if timer.isRunning { timer.add(minutes: steps) } else { picked = min(max(picked + Int(steps), 1), 60) }
            }

            if timer.isRunning {
                runningControls
            } else {
                startOptions
            }
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(islandSpring, value: timer.isRunning)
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

    // MARK: Idle

    private var startOptions: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Timer", symbol: "timer", color: .orange)
                Button { timer.start(minutes: Double(picked)) } label: {
                    Label("Start \(picked) min", systemImage: "play.fill")
                        .contentTransition(.numericText())
                }
                .buttonStyle(PillButtonStyle(tint: .orange, prominent: true))
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ForEach(Array(prefs.timerPresets.enumerated()), id: \.offset) { _, minutes in
                        Button("\(minutes)m") { timer.start(minutes: Double(minutes)) }
                    }
                }
                .buttonStyle(PillButtonStyle(tint: .orange))
                .lineLimit(1)
                .fixedSize()
                .help("Change these in Settings → Timer & Calendar")
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Focus Session", symbol: "brain.head.profile", color: .orange)
                Text("\(prefs.pomodoroFocus) min focus · \(prefs.pomodoroShortBreak) min break · \(prefs.pomodoroRounds) rounds")
                    .font(.system(size: 11))
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(.white.opacity(0.6))
                HStack(spacing: 8) {
                    Label("Today \(stats.todayMinutes) min", systemImage: "checkmark.seal.fill")
                    if stats.streak > 0 {
                        Label("\(stats.streak)-day streak", systemImage: "flame.fill").foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .help("This week: \(stats.weekMinutes) min")
                Button {
                    timer.startPomodoro(.init(
                        focus: Double(prefs.pomodoroFocus), shortBreak: Double(prefs.pomodoroShortBreak),
                        longBreak: Double(prefs.pomodoroLongBreak), rounds: prefs.pomodoroRounds
                    ))
                } label: {
                    Label("Start Focus", systemImage: "play.fill")
                }
                .buttonStyle(PillButtonStyle(tint: .orange, prominent: true))
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
    }

    // MARK: Running

    private var runningControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(timer.kind.isPomodoro ? (timer.kind.isBreak ? "Take a breather" : "Stay focused") : (timer.name.isEmpty ? "Timer running" : timer.name))
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                if let end = timer.endDate, !timer.isPaused {
                    Text("until \(end.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55)).monospacedDigit()
                }
            }
            if timer.kind.isPomodoro {
                HStack(spacing: 6) {
                    ForEach(1...max(timer.roundsTotal, 1), id: \.self) { round in
                        Capsule()
                            .fill(round <= currentRound ? tint : Color.white.opacity(0.15))
                            .frame(width: 22, height: 5)
                    }
                }
            }
            HStack(spacing: 8) {
                Button { timer.isPaused ? timer.resume() : timer.pause() } label: {
                    Label(timer.isPaused ? "Resume" : "Pause", systemImage: timer.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(PillButtonStyle(tint: tint, prominent: true))
                if timer.kind.isPomodoro {
                    Button { timer.skipPhase() } label: { Label("Skip", systemImage: "forward.end.fill") }
                } else {
                    Button { timer.add(minutes: 1) } label: { Label("+1 min", systemImage: "plus") }
                    Button { timer.add(minutes: 5) } label: { Label("+5 min", systemImage: "plus") }
                }
                Button { timer.cancel() } label: { Label("Stop", systemImage: "xmark") }
                Menu {
                    ForEach(Array(Set([1, 3, 5, 10, 15, 30, 60] + prefs.timerPresets)).sorted(), id: \.self) { minutes in
                        Button("\(minutes) min") { withAnimation(islandSpring) { _ = timer.start(minutes: Double(minutes)) } }
                    }
                } label: {
                    Image(systemName: "plus.circle").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .hint("Start another timer beside this one")
            }
            .buttonStyle(PillButtonStyle())
            if !timer.others.isEmpty { otherTimers }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The timers beside this one. Click one to bring it to the front.
    private var otherTimers: some View {
        HStack(spacing: 6) {
            ForEach(timer.others.prefix(3)) { side in
                HStack(spacing: 5) {
                    TimelineView(.periodic(from: side.endDate.addingTimeInterval(-side.total - 60), by: 1)) { context in
                        Text((side.name.isEmpty ? "" : side.name + "  ") + QuickTimer.words(side.remaining(at: context.date))).monospacedDigit().lineLimit(1)
                    }
                    Button { withAnimation(islandSpring) { timer.cancelOther(side.id) } } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                        .buttonStyle(PressableStyle())
                        .hint("Stop this timer")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(.orange.opacity(0.16)))
                .contentShape(Capsule())
                .onTapGesture { withAnimation(islandSpring) { timer.bringForward(side.id) } }
                .help(timer.kind.isPomodoro ? "Runs beside your focus session" : "Bring to the front")
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            if timer.others.count > 3 { Text("+\(timer.others.count - 3)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6)) }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var currentRound: Int {
        switch timer.kind {
        case .focus(let round), .shortBreak(let round): return round
        case .longBreak: return timer.roundsTotal
        case .simple: return 0
        }
    }
}

/// Calm sound to work or fall asleep to, made on the spot.
struct SoundsView: View {
    @ObservedObject var sounds: FocusSounds

    var body: some View {
        HStack(spacing: 10) {
            ForEach(FocusSounds.Sound.allCases) { sound in
                let on = sounds.playing == sound
                Button { sounds.toggle(sound) } label: {
                    VStack(spacing: 10) {
                        Image(systemName: sound.symbol)
                            .font(.system(size: 26, weight: .medium))
                            .symbolEffect(.variableColor.iterative, isActive: on)
                            .foregroundStyle(on ? Color.white : Color.white.opacity(0.75))
                            .frame(height: 32)
                        Text(sound.title).font(.system(size: 12, weight: .semibold))
                        Text(on ? "Playing" : "Play").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [.teal.opacity(0.75), .blue.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .opacity(on ? 1 : 0)
                    }
                    .islandCard()
                    .contentShape(Rectangle())
                }
                .buttonStyle(TileStyle())
                .animation(.easeOut(duration: 0.3), value: on)
                .help(on ? "Stop" : "Play \(sound.title.lowercased())")
            }
        }
    }
}

/// Stopwatch with laps. Hundredths are drawn only while this view is on screen.
struct StopwatchView: View {
    @ObservedObject var stopwatch: Stopwatch

    private struct Lap: Identifiable {
        let number: Int
        let index: Int
        var id: Int { number }
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                // As often as the screen itself, so the hundredths run instead of jumping.
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !stopwatch.isRunning)) { context in
                    Text(formatStopwatch(stopwatch.elapsed(at: context.date), hundredths: true))
                        .font(.system(size: 34, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(stopwatch.isRunning ? Color.orange : Color.white)
                }
                HStack(spacing: 8) {
                    Button { stopwatch.toggle() } label: {
                        Label(stopwatch.isRunning ? "Pause" : (stopwatch.hasTime ? "Resume" : "Start"),
                              systemImage: stopwatch.isRunning ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(PillButtonStyle(tint: .orange, prominent: true))
                    if stopwatch.isRunning {
                        Button { withAnimation(islandSpring) { stopwatch.lap() } } label: {
                            Label("Lap", systemImage: "flag.fill")
                        }
                        .buttonStyle(PillButtonStyle())
                    } else if stopwatch.hasTime {
                        Button { withAnimation(islandSpring) { stopwatch.reset() } } label: {
                            Label("Reset", systemImage: "arrow.counterclockwise")
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Label("Laps", systemImage: "flag.checkered")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                if stopwatch.laps.isEmpty {
                    Text("Press Lap while it runs.")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.45))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            // By number, so that a new one slides in at the top and the others keep their place.
                            ForEach((0..<stopwatch.laps.count).map { Lap(number: stopwatch.laps.count - $0, index: $0) }) { lap in
                                let number = lap.number, index = lap.index, total = stopwatch.laps[index]
                                let previous = index + 1 < stopwatch.laps.count ? stopwatch.laps[index + 1] : 0
                                HStack {
                                    Text("Lap \(number)").foregroundStyle(.white.opacity(0.6))
                                    Spacer()
                                    Text(formatStopwatch(total - previous, hundredths: true))
                                    Text(formatStopwatch(total, hundredths: false))
                                        .foregroundStyle(.white.opacity(0.4))
                                        .frame(width: 40, alignment: .trailing)
                                }
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(width: 210)
            .frame(maxHeight: .infinity)
            .islandCard()
        }
    }
}

/// An egg-timer dial: drag around it to set up to an hour. Each minute clicks under your finger.
struct TimerDial: View {
    @Binding var minutes: Int
    let tint: Color
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let line: CGFloat = 8
            let radius = size / 2 - line / 2
            let turn = Double(minutes) / 60
            ZStack {
                Circle().inset(by: line / 2).stroke(.white.opacity(0.12), lineWidth: line)
                DialTicks().stroke(.white.opacity(0.35), lineWidth: 1).padding(line + 4)
                Circle().inset(by: line / 2)
                    .trim(from: 0, to: turn)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .fill(.white)
                    .frame(width: dragging ? 19 : 15, height: dragging ? 19 : 15)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(x: CGFloat(sin(turn * 2 * Double.pi)) * radius, y: -CGFloat(cos(turn * 2 * Double.pi)) * radius)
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
                    .onEnded { _ in dragging = false }
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: minutes)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: dragging)
        }
        .accessibilityElement()
        .accessibilityLabel("Timer length")
        .accessibilityValue("\(minutes) minutes")
        .accessibilityAdjustableAction { direction in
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
