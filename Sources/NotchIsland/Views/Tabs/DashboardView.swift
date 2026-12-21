import AppKit
import SwiftUI

/// Dashboard: four widget slots from the active profile (Work, Personal, Night… switching by time if you like).
struct DashboardView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    var body: some View {
        TimelineView(.everyMinute) { context in
            let profile = prefs.activeDashboardProfile(at: context.date)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Menu {
                        ForEach(prefs.dashboardProfiles) { item in
                            Button(item.name) {
                                prefs.dashboardProfile = item.name
                                prefs.dashboardAutoSwitch = false
                            }
                        }
                        Divider()
                        Toggle("Switch by Time of Day", isOn: $prefs.dashboardAutoSwitch)
                    } label: {
                        HStack(spacing: 3) {
                            Text(profile.name).font(.system(size: 10, weight: .bold))
                            Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold))
                        }
                        .foregroundStyle(.white.opacity(0.7))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    if prefs.dashboardAutoSwitch && profile.isScheduled {
                        Image(systemName: "clock.arrow.2.circlepath")
                            .font(.system(size: 8))
                            .foregroundStyle(.white.opacity(0.4))
                            .help("Switched automatically by time of day")
                    }
                    Spacer()
                }
                .frame(height: 14)
                HStack(spacing: 8) {
                    ForEach(Array(profile.slots.prefix(4).enumerated()), id: \.offset) { index, widget in
                        DashboardWidgetView(model: model, prefs: prefs, widget: widget, now: context.date)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(9)
                            .islandCard(cornerRadius: 14)
                            .staggerIn(index)
                    }
                }
            }
        }
    }
}

struct DashboardWidgetView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let widget: DashboardWidget
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(widget.title, systemImage: widget.symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
            content
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var content: some View {
        switch widget {
        case .clock:
            Text(now, format: .dateTime.hour().minute())
                .font(.system(size: 26, weight: .semibold)).monospacedDigit()
            Text(now, format: .dateTime.weekday(.wide).day().month())
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
        case .weather:
            if let current = model.weather.current {
                HStack(spacing: 6) {
                    Image(systemName: WeatherService.symbol(code: current.code, isDay: current.isDay))
                        .symbolRenderingMode(.multicolor).font(.system(size: 20))
                    Text(model.weather.formatted(current.temperature)).font(.system(size: 22, weight: .semibold))
                }
                Text(WeatherService.describe(code: current.code)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
            } else {
                Text(prefs.weatherEnabled ? "Loading…" : "Turn on weather in Settings").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
            }
        case .nextEvent:
            if let event = model.calendar.upcoming.first {
                EventRow(event: event)
            } else {
                Text(model.calendar.hasAccess ? "Nothing coming up" : "Allow Calendar access").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
        case .todos:
            let open = model.notes.openTodos
            Text("\(open.count) to do").font(.system(size: 18, weight: .semibold))
            ForEach(open.prefix(2)) { item in
                Button { withAnimation { model.notes.toggle(item) } } label: {
                    Label(item.text, systemImage: "circle").font(.system(size: 10)).lineLimit(1)
                }
                .buttonStyle(.plain)
            }
        case .dayProgress:
            DayProgressBars(now: now, prefs: prefs)
        case .focus:
            Text("\(model.focusStats.todayMinutes) min").font(.system(size: 20, weight: .semibold))
            Text(model.focusStats.streak > 0 ? "🔥 \(model.focusStats.streak)-day streak" : "No streak yet")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
        case .battery:
            HStack(spacing: 6) {
                Image(systemName: model.battery.symbolName).font(.system(size: 18))
                Text("\(model.battery.level)%").font(.system(size: 20, weight: .semibold)).monospacedDigit()
            }
            Text(model.battery.isCharging ? "Charging" : (model.battery.minutesRemaining.map { formatDuration(Double($0 * 60)) + " left" } ?? "On battery"))
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.6))
        case .cpu:
            Text("\(Int(model.stats.cpu * 100))%").font(.system(size: 20, weight: .semibold)).monospacedDigit()
            Sparkline(values: model.stats.cpuHistory, color: .cyan).frame(height: 18)
        case .memory:
            Text(formatBytes(model.stats.memoryUsed)).font(.system(size: 18, weight: .semibold))
            LevelBar(value: model.stats.memoryFraction, color: .green)
        case .screenTime:
            Text(formatDuration(model.screenTime.todayTotal)).font(.system(size: 20, weight: .semibold))
            if let top = model.screenTime.today().first {
                Text("Most: \(top.name)").font(.system(size: 10)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        case .apps:
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 2), spacing: 4) {
                ForEach(prefs.pinnedApps.prefix(4), id: \.self) { path in
                    Button { NSWorkspace.shared.open(URL(fileURLWithPath: path)) } label: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 28, height: 28)
                    }
                    .buttonStyle(PressableStyle())
                    .help(FileManager.default.displayName(atPath: path))
                }
            }
        case .media:
            if let track = model.media.current {
                Text(track.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Text(track.artist).font(.system(size: 10)).foregroundStyle(model.accent).lineLimit(1)
                HStack(spacing: 14) {
                    Button(action: model.media.previousTrack) { Image(systemName: "backward.fill") }
                    Button(action: model.media.playPause) { Image(systemName: track.isPlaying ? "pause.fill" : "play.fill") }
                    Button(action: model.media.nextTrack) { Image(systemName: "forward.fill") }
                }
                .buttonStyle(PressableStyle())
                .font(.system(size: 12))
            } else {
                Text("Nothing playing").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
        case .quickTimer:
            if model.timer.isRunning {
                Text(model.timer.formatted).font(.system(size: 22, weight: .semibold)).monospacedDigit().foregroundStyle(.orange)
            } else {
                HStack(spacing: 3) {
                    ForEach(prefs.timerPresets, id: \.self) { minutes in
                        Button("\(minutes)m") { model.timer.start(minutes: Double(minutes)) }
                    }
                }
                .buttonStyle(PillButtonStyle(tint: .orange))
            }
        case .worldClock:
            ForEach(prefs.worldClocks.prefix(3), id: \.self) { id in
                if let zone = TimeZone(identifier: id) {
                    HStack {
                        Text(ClockRow.city(zone)).font(.system(size: 10)).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(now.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone)))
                            .font(.system(size: 10, weight: .semibold)).monospacedDigit()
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
        VStack(alignment: .leading, spacing: 3) {
            row("Work", workFraction)
            row("Day", fraction(.day))
            row("Week", fraction(.weekOfYear))
            row("Year", fraction(.year))
        }
    }

    private func row(_ label: String, _ value: Double) -> some View {
        HStack(spacing: 5) {
            Text(label).font(.system(size: 9, weight: .semibold)).frame(width: 28, alignment: .leading)
            LevelBar(value: value, color: .mint)
            Text("\(Int(value * 100))%").font(.system(size: 9)).monospacedDigit().frame(width: 26, alignment: .trailing)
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
