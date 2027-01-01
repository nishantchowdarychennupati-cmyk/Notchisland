import AppKit
import SwiftUI

/// Dashboard: four widget slots from the active profile (Work, Personal, Night… switching by time if you like).
struct DashboardView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        TimelineView(.everyMinute) { context in
            let profile = prefs.activeDashboardProfile(at: context.date)
            HStack(spacing: 10) {
                ForEach(Array(profile.slots.prefix(4).enumerated()), id: \.offset) { index, widget in
                    DashboardWidgetView(model: model, prefs: prefs, widget: widget, now: context.date)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(12)
                        .islandCard()
                        .staggerIn(index)
                }
            }
            // Profiles moved here from a header row, which leaves the widgets the full height.
            .contextMenu {
                ForEach(prefs.dashboardProfiles) { item in
                    Button {
                        prefs.dashboardProfile = item.name
                        prefs.dashboardAutoSwitch = false
                    } label: {
                        if item.name == profile.name { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                    }
                }
                Divider()
                Toggle("Switch by Time of Day", isOn: $prefs.dashboardAutoSwitch)
            }
        }
    }
}

struct DashboardWidgetView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let widget: DashboardWidget
    let now: Date

    private var tint: Color {
        switch widget {
        case .nextEvent: return .red
        case .todos, .quickTimer, .focus: return .orange
        case .weather, .cpu, .network, .worldClock, .clock: return .cyan
        case .dayProgress: return .mint
        case .battery, .memory: return .green
        case .storage, .screenTime: return .purple
        case .media: return .pink
        case .apps, .empty: return .white
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            CardTitle(widget.title, symbol: widget.symbol, color: tint)
            // (What matters stands at the bottom, so it's in one line across the cards, as in Apple's widgets.)
            Spacer(minLength: 0)
            content
        }
    }

    private func big(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 28, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(.numericText())
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(2)
    }

    @ViewBuilder private var content: some View {
        switch widget {
        case .clock:
            big(now.formatted(date: .omitted, time: .shortened))
            small(now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
        case .weather:
            if let current = model.weather.current {
                HStack(spacing: 8) {
                    Image(systemName: WeatherService.symbol(code: current.code, isDay: current.isDay))
                        .symbolRenderingMode(.multicolor).font(.system(size: 24))
                    big(model.weather.formatted(current.temperature))
                }
                small(WeatherService.describe(code: current.code))
            } else {
                small(prefs.weatherEnabled ? "Loading…" : "Turn on weather in Settings")
            }
        case .nextEvent:
            if let event = model.calendar.upcoming.first {
                HStack(spacing: 9) {
                    Capsule().fill(Color(nsColor: event.color)).frame(width: 4)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        small(EventRow.timeText(for: event, now: now))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    big(now.formatted(.dateTime.day()))
                    Text(now, format: .dateTime.weekday(.wide)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.red)
                }
                if model.calendar.hasAccess {
                    small("Nothing coming up")
                } else {
                    Button("Allow…") { PermissionCenter.shared.ask(.calendars) }.buttonStyle(PillButtonStyle()).help("Your next event, right here")
                }
            }
        case .todos:
            let open = model.notes.openTodos
            if open.isEmpty {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 26, weight: .medium)).foregroundStyle(.orange)
                small("All done")
            } else {
                ForEach(open.prefix(3)) { item in
                    Button { withAnimation(islandSpring) { model.notes.toggle(item) } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "circle").font(.system(size: 13)).foregroundStyle(.orange)
                            Text(item.text).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if open.count > 3 { small("+\(open.count - 3) more") }
            }
        case .dayProgress:
            DayProgressBars(now: now, prefs: prefs)
        case .focus:
            HStack(spacing: 10) {
                ZStack {
                    RingGauge(value: Double(model.focusStats.todayMinutes) / Double(max(prefs.pomodoroFocus * prefs.pomodoroRounds, 1)), color: .orange, lineWidth: 6)
                    Image(systemName: "brain.head.profile").font(.system(size: 17, weight: .medium)).foregroundStyle(.orange)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 0) {
                    big("\(model.focusStats.todayMinutes)")
                    small("min today")
                }
            }
            if model.focusStats.streak > 0 { small("\(model.focusStats.streak)-day streak") }
        case .battery:
            HStack(spacing: 10) {
                ZStack {
                    RingGauge(value: Double(model.battery.level) / 100, color: model.battery.level <= 20 ? .red : .green, lineWidth: 6)
                    Image(systemName: model.battery.isCharging ? "bolt.fill" : "laptopcomputer").font(.system(size: 15, weight: .semibold))
                }
                .frame(width: 52, height: 52)
                big("\(model.battery.level)%")
            }
            small(model.battery.isCharging ? "Charging" : (model.battery.minutesRemaining.map { formatDuration(Double($0 * 60)) + " left" } ?? "On battery"))
        case .cpu:
            LiveStats(stats: model.stats) { stats in
                big("\(Int(stats.cpu * 100))%")
                Sparkline(values: stats.cpuHistory, color: .cyan).frame(height: 34)
            }
        case .memory:
            LiveStats(stats: model.stats) { stats in
                big("\(Int(stats.memoryFraction * 100))%")
                LevelBar(value: stats.memoryFraction, color: .green)
                small("\(formatBytes(stats.memoryUsed)) in use")
            }
        case .network:
            LiveStats(stats: model.stats) { stats in
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down").font(.system(size: 12, weight: .bold)).foregroundStyle(.cyan)
                    Text(formatBytes(stats.downBytesPerSec, perSecond: true)).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                }
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).foregroundStyle(.orange)
                    Text(formatBytes(stats.upBytesPerSec, perSecond: true)).font(.system(size: 14, weight: .medium, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
        case .storage:
            StorageWidget()
        case .screenTime:
            big(formatDuration(model.screenTime.todayTotal))
            if let top = model.screenTime.today().first { small("Mostly \(top.name)") }
        case .apps:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
                ForEach(prefs.pinnedApps.prefix(4), id: \.self) { path in
                    Button { Front.open(URL(fileURLWithPath: path)) } label: {
                        AppIcon(path: path).frame(width: 40, height: 40)
                    }
                    .buttonStyle(PressableStyle())
                    .help(((path as NSString).lastPathComponent as NSString).deletingPathExtension)
                }
            }
        case .media:
            if let track = model.media.current {
                HStack(spacing: 8) {
                    ArtworkView(image: model.media.thumbnail, cornerRadius: 8, accent: model.accent).frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        small(track.artist).lineLimit(1)
                    }
                }
                HStack(spacing: 18) {
                    Button(action: model.media.previousTrack) { Image(systemName: model.media.skipSymbol(false)) }.hint(playerHint(model.media.skipSymbol(false)))
                    Button(action: model.media.playPause) {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 20, weight: .semibold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .hint(track.isPlaying ? "Pause" : "Play")
                    Button(action: model.media.nextTrack) { Image(systemName: model.media.skipSymbol(true)) }.hint(playerHint(model.media.skipSymbol(true)))
                }
                .buttonStyle(PressableStyle())
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            } else {
                small("Nothing playing")
            }
        case .quickTimer:
            if model.timer.isRunning {
                big(model.timer.formatted).foregroundStyle(.orange)
                Button("Stop") { model.timer.cancel() }.buttonStyle(PillButtonStyle(tint: .orange))
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(prefs.timerPresets, id: \.self) { minutes in
                        Button("\(minutes) min") { model.timer.start(minutes: Double(minutes)) }
                    }
                }
                .buttonStyle(PillButtonStyle(tint: .orange))
            }
        case .worldClock:
            ForEach(prefs.worldClocks.prefix(3), id: \.self) { id in
                if let zone = TimeZone(identifier: id) {
                    HStack {
                        Text(ClockRow.city(zone)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    }
                }
            }
        case .empty:
            EmptyView()
        }
    }
}

/// Day, work-day, week, month and year as progress bars (MacNotch-style Day Progress).
struct DayProgressBars: View {
    let now: Date
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("Work", workFraction)
            row("Day", fraction(.day))
            row("Week", fraction(.weekOfYear))
            row("Year", fraction(.year))
        }
    }

    private func row(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 5) {
            Text(label).font(.system(size: 11, weight: .semibold)).frame(width: 32, alignment: .leading)
            LevelBar(value: value, color: .mint)
            Text("\(Int(value * 100))%").font(.system(size: 11)).monospacedDigit().lineLimit(1).fixedSize().frame(width: 32, alignment: .trailing)
        }
        .foregroundStyle(.white.opacity(0.75))
    }

    private func fraction(_ component: Calendar.Component) -> Double {
        guard let interval = Calendar.current.dateInterval(of: component, for: now) else { return 0 }
        return now.timeIntervalSince(interval.start) / interval.duration
    }

    private var workFraction: Double {
        let calendar = Calendar.current
        guard let start = calendar.date(bySettingHour: prefs.workStartHour, minute: 0, second: 0, of: now),
              let end = calendar.date(bySettingHour: prefs.workEndHour, minute: 0, second: 0, of: now),
              end > start else { return 0 }
        return min(max(now.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
    }
}

/// Re-draws just its content whenever the system stats update (they aren't part of the island model).
struct LiveStats<Content: View>: View {
    @ObservedObject var stats: SystemStats
    @ViewBuilder let content: (SystemStats) -> Content

    var body: some View {
        content(stats)
    }
}

/// Free space on the startup disk. Working out how much can be freed takes macOS a moment, so it's read in
/// the background and remembered for a minute.
private struct StorageWidget: View {
    @State private var disk = DiskSpace.last

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let disk, disk.total > 0 {
                Text(formatBytes(disk.free)).font(.system(size: 22, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                LevelBar(value: (disk.total - disk.free) / disk.total, color: disk.free / disk.total < 0.1 ? .red : .purple)
                Text("free of \(formatBytes(disk.total))").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            } else {
                Text("Measuring…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .task {
            if let known = DiskSpace.last, Date().timeIntervalSince(known.at) < 60 { return }
            let fresh = await Task.detached(priority: .utility) { DiskSpace.read() }.value
            DiskSpace.last = fresh
            withAnimation(.easeOut(duration: 0.3)) { disk = fresh }
        }
    }
}

struct DiskSpace {
    let free: Double
    let total: Double
    let at: Date
    static var last: DiskSpace?

    static func read() -> DiskSpace {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey])
        // (What macOS could clear away counts as free, too. Where it doesn't know how much that is, it says there's nothing at all.)
        return DiskSpace(free: Double(max(values?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values?.volumeAvailableCapacity ?? 0))),
                         total: Double(values?.volumeTotalCapacity ?? 0), at: Date())
    }
}
