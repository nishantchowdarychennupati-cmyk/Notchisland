import SwiftUI

/// How busy the Mac is, what keeps it busy, and how loud each app may be.
struct SystemView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var audio: SystemAudio
    @ObservedObject var stats: SystemStats
    @ObservedObject var battery: BatteryMonitor

    private enum Page: String, CaseIterable {
        case gauges, battery, apps, mixer, equaliser

        var symbol: String {
            switch self {
            case .gauges: return "gauge.with.dots.needle.33percent"
            case .battery: return "battery.75percent"
            case .apps: return "list.number"
            case .mixer: return "speaker.wave.2.fill"
            case .equaliser: return "slider.vertical.3"
            }
        }

        var name: String {
            switch self {
            case .gauges: return "Gauges"
            case .battery: return "Battery"
            case .apps: return "Busy Apps"
            case .mixer: return "App Volume"
            case .equaliser: return "Equaliser"
            }
        }
    }

    @AppStorage("systemPage") private var page = Page.gauges

    init(model: IslandModel) {
        self.model = model
        audio = model.audio
        stats = model.stats
        battery = model.battery
    }

    var body: some View {
        HStack(spacing: 12) {
            SideMenu(entries: Page.allCases.filter { $0 != .battery || battery.hasBattery }.map { .init(item: $0, name: $0.name, symbol: $0.symbol) }, selection: $page)
                .staggerIn(0)
            ZStack {
                switch page {
                case .battery where battery.hasBattery: BatteryPage(battery: battery).transition(.blurReplace)
                case .gauges, .battery: overview.transition(.blurReplace)
                case .apps: topApps.transition(.blurReplace)
                case .mixer: MixerPage(mixer: model.mixer, audio: audio).transition(.blurReplace)
                case .equaliser: EqualiserPage(accent: model.accent).transition(.blurReplace)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
        .onAppear {
            stats.processesVisible = page == .apps
            battery.isWatched = page == .battery
        }
        .onDisappear {
            stats.processesVisible = false
            battery.isWatched = false
        }
        .onChange(of: page) { _, page in
            stats.processesVisible = page == .apps
            battery.isWatched = page == .battery
        }
    }

    // MARK: Gauges

    private var overview: some View {
        HStack(spacing: 6) {
            StatTile(title: "CPU", value: stats.cpu, color: .cyan) { TemperatureLabel(celsius: stats.cpuTemperature) }
            StatTile(title: "GPU", value: stats.gpu ?? 0, color: .purple, unavailable: stats.gpu == nil) {
                TemperatureLabel(celsius: stats.gpuTemperature)
            }
            StatTile(title: "Memory", value: stats.memoryFraction, color: .green) {
                Text(formatBytes(stats.memoryUsed))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            if stats.diskTotal > 0 {
                StatTile(title: "Disk", value: 1 - stats.diskFree / stats.diskTotal, color: .orange) {
                    Text("\(formatBytes(stats.diskFree)) free")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Sparkline(values: stats.cpuHistory, color: .cyan)
                    .frame(height: 24)
                    .help("Processor use over the last minute or so")
                Button { model.assistant.perform(.speedTest) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        row("arrow.down", formatBytes(stats.downBytesPerSec, perSecond: true), .cyan)
                        row("arrow.up", formatBytes(stats.upBytesPerSec, perSecond: true), .orange)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .help("What’s coming in and going out. Click to test how fast your connection is")
                if battery.hasBattery { row(battery.isCharging ? "bolt.fill" : "battery.75", batteryText, .green) }
                if stats.thermal != .nominal { row("thermometer.medium", thermalText, .orange) }
            }
            .frame(width: 118, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
    }

    private func row(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(color).frame(width: 14)
            Text(text).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.85)).lineLimit(1)
        }
    }

    // MARK: Top apps

    private var topApps: some View {
        HStack(alignment: .top, spacing: 10) {
            TopList(title: "CPU", color: .cyan, items: stats.topCPU) { "\(Int((max($0, 0) * 100).rounded()))%" }
            TopList(title: "GPU", color: .purple, items: stats.topGPU,
                    emptyText: "Idle") { "\(Int((max($0, 0) * 100).rounded()))%" }
            TopList(title: "Memory", color: .green, items: stats.topMemory) { formatBytes($0) }
        }
    }

    private var batteryText: String {
        if let minutes = battery.minutesRemaining {
            let time = "\(minutes / 60)h \(minutes % 60)m"
            return battery.isCharging ? "Full in \(time)" : "\(time) left"
        }
        if let watts = battery.adapterWatts { return "\(battery.level)% · \(watts) W" }
        return "\(battery.level)%"
    }

    private var thermalText: String {
        switch stats.thermal {
        case .fair: return "Warm"
        case .serious: return "Hot"
        case .critical: return "Very hot"
        default: return "Normal"
        }
    }
}

struct StatTile<Extra: View>: View {
    let title: String
    let value: Double
    let color: Color
    var unavailable = false
    @ViewBuilder let extra: () -> Extra

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                RingGauge(value: unavailable ? 0 : value, color: color, lineWidth: 6)
                Text(unavailable ? "–" : "\(Int((value * 100).rounded()))%")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.3), value: value)
            }
            .frame(width: 66, height: 66)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                // Always takes a line, so the rings stay level even when one of them has nothing to add.
                ZStack {
                    Color.clear.frame(width: 1, height: 14)
                    extra()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Temperature in °C, coloured from cool to hot.
struct TemperatureLabel: View {
    let celsius: Double?

    var body: some View {
        if let celsius {
            HStack(spacing: 2) {
                Image(systemName: "thermometer.medium")
                Text("\(Int(celsius.rounded()))°C")
            }
            .font(.system(size: 9, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(color(for: celsius))
        }
    }

    private func color(for c: Double) -> Color {
        if c < 55 { return .green }
        if c < 75 { return .yellow }
        if c < 90 { return .orange }
        return .red
    }
}

/// "Top 3" list with app icons.
struct TopList: View {
    let title: String
    let color: Color
    let items: [ProcessUsage]
    var emptyText = "Measuring…"
    let format: (Double) -> String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            if items.isEmpty {
                Text(emptyText)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.5))
            }
            ForEach(items) { item in TopRow(item: item, color: color, text: format(item.value)) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: items)
    }
}

/// One busy app. Point at it for a button that quits it (the app can still ask you to save).
private struct TopRow: View {
    let item: ProcessUsage
    let color: Color
    let text: String
    @State private var hovering = false

    /// Only ordinary apps can be quit from here, never parts of macOS.
    private var app: NSRunningApplication? {
        guard let app = NSRunningApplication(processIdentifier: item.id), app.activationPolicy == .regular,
              app.bundleIdentifier != "com.apple.finder" else { return nil }
        return app
    }

    var body: some View {
        HStack(spacing: 6) {
            Group {
                if let icon = item.icon {
                    Image(nsImage: icon).resizable().interpolation(.high)
                } else {
                    Image(systemName: "gearshape.fill").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
            }
            .frame(width: 18, height: 18)
            Text(item.name).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 2)
            if hovering, let app {
                Button { app.terminate() } label: { Image(systemName: "xmark") }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .hint("Quit \(item.name)")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                Text(text).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(color)
            }
        }
        .frame(height: 24)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// A volume slider for each app that's playing sound.
private struct MixerPage: View {
    @ObservedObject var mixer: AppMixer
    @ObservedObject var audio: SystemAudio

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // All of it together, and where it comes out.
            HStack(spacing: 8) {
                Image(systemName: audio.outputSymbol).font(.system(size: 13, weight: .semibold)).frame(width: 22)
                Text(audio.outputName).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85).frame(width: 152, alignment: .leading)
                IslandSlider(value: audio.isMuted ? 0 : Double(audio.volume), symbol: CompactView.volumeSymbol(audio.volume, muted: audio.isMuted)) { audio.setVolume(Float($0)) }
                    .wheelTarget(.volume) { steps in audio.setVolume(audio.volume + Float(steps) / 32) }
                Text("\(Int(((audio.isMuted ? 0 : audio.volume) * 100).rounded()))%").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7)).frame(width: 36, alignment: .trailing)
            }
            if !mixer.isAvailable {
                hint("This needs macOS 14.2 or later.")
            } else if let problem = mixer.problem {
                hint(problem)
                Button("Allow…") { PermissionCenter.shared.ask(.systemAudio) }.buttonStyle(PillButtonStyle(tint: .white, prominent: true))
            } else if mixer.apps.isEmpty {
                hint("Apps appear here while they play sound. Turn one down without touching the others.")
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(mixer.apps) { app in
                            MixerRow(app: app, level: Double(mixer.level(of: app))) { mixer.set(Float($0), for: app) }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .movesAlong(with: mixer.apps.map(\.id))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { mixer.refresh() }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).fixedSize(horizontal: false, vertical: true)
    }
}

private struct MixerRow: View {
    let app: AppMixer.App
    let level: Double
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            AppIcon(bundleID: app.id).frame(width: 22, height: 22)
            Text(app.name).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85).frame(width: 152, alignment: .leading)
            IslandSlider(value: level, symbol: CompactView.volumeSymbol(Float(level), muted: false), onChange: set)
                .wheelTarget(.app(app.id)) { steps in set(min(max(level + steps / 32, 0), 1)) }
            Text("\(Int((level * 100).rounded()))%")
                .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                .frame(width: 36, alignment: .trailing)
        }
        .opacity(app.isPlaying ? 1 : 0.6)
    }
}

/// The battery as macOS keeps to itself: how the day went, how it's ageing, and what flows in or out.
private struct BatteryPage: View {
    @ObservedObject var battery: BatteryMonitor

    private var color: Color { battery.isCharging ? .green : battery.level <= 10 ? .red : battery.level <= 20 ? .orange : .green }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(battery.level)").font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text("%").font(.system(size: 18, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.6))
                    if battery.isCharging { Image(systemName: "bolt.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.green) }
                }
                .frame(height: 42)
                LevelBar(value: Double(battery.level) / 100, color: color).frame(width: 116)
                Text(remaining).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.65)).lineLimit(1).fixedSize()
            }
            .frame(width: 124, alignment: .leading)
            Chart(history: battery.history, now: battery.level).frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 9) {
                if let health = battery.health { fact("heart.fill", health >= 80 ? .pink : .orange, "\(health)% health", "How much of its original charge it still holds") }
                if let cycles = battery.cycles { fact("arrow.triangle.2.circlepath", .cyan, "\(cycles) cycles", "How often it's been charged from empty to full, in all. Apple's are made for 1,000") }
                if let heat = battery.celsius { fact("thermometer.medium", heat >= 38 ? .orange : .mint, Measurement(value: heat, unit: UnitTemperature.celsius).formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0)))), "Its temperature") }
                if let watts = battery.watts, abs(watts) >= 0.1 {
                    fact(watts > 0 ? "bolt.fill" : "bolt.slash.fill", watts > 0 ? .green : .yellow, "\(abs(watts).formatted(.number.precision(.fractionLength(1)))) W \(watts > 0 ? "in" : "out")",
                         watts > 0 ? battery.adapterWatts.map { "What charges it now. The adapter can give \($0) W" } ?? "What charges it now" : "What the Mac is using now")
                }
            }
            .frame(width: 112, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var remaining: String {
        if let minutes = battery.minutesRemaining { return "\(QuickTime.describe(Double(minutes) * 60)) \(battery.isCharging ? "until full" : "left")" }
        return battery.isPluggedIn ? (battery.level >= 100 ? "Full" : "Plugged in") : "On battery"
    }

    private func fact(_ symbol: String, _ color: Color, _ text: String, _ help: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color).frame(width: 15)
            Text(text).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().lineLimit(1).contentTransition(.numericText())
        }
        .help(help)
    }

    /// The last 24 hours. Green ground: it was plugged in.
    private struct Chart: View {
        let history: [BatteryMonitor.Reading]
        let now: Int

        var body: some View {
            let end = Date(), start = end.addingTimeInterval(-24 * 3600)
            let readings = history.filter { $0.at > start }
            Canvas { context, size in
                let ground = size.height - 15
                func x(_ date: Date) -> CGFloat { size.width * CGFloat(date.timeIntervalSince(start) / (24 * 3600)) }
                func y(_ level: Int) -> CGFloat { ground * (1 - CGFloat(level) / 100) }
                for level in [0, 50, 100] {
                    var line = Path(); line.move(to: CGPoint(x: 0, y: y(level))); line.addLine(to: CGPoint(x: size.width, y: y(level)))
                    context.stroke(line, with: .color(.white.opacity(level == 0 ? 0.22 : 0.09)), lineWidth: 0.75)
                }
                // Every six hours, at the full hour.
                let calendar = Calendar.current
                var tick = calendar.nextDate(after: start, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) ?? start
                while tick < end {
                    if calendar.component(.hour, from: tick) % 6 == 0, x(tick) > 14, x(tick) < size.width - 14 {
                        context.draw(Text(tick, format: .dateTime.hour()).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.45)), at: CGPoint(x: x(tick), y: size.height - 5))
                    }
                    tick.addTimeInterval(3600)
                }
                guard let first = readings.first else { return }
                for (i, reading) in readings.enumerated() where reading.isCharging {
                    let until = i + 1 < readings.count ? readings[i + 1].at : end
                    context.fill(Path(CGRect(x: x(reading.at), y: 0, width: max(x(until) - x(reading.at), 1), height: ground)), with: .color(.green.opacity(0.13)))
                }
                var line = Path()
                line.move(to: CGPoint(x: x(first.at), y: y(first.level)))
                for reading in readings.dropFirst() { line.addLine(to: CGPoint(x: x(reading.at), y: y(reading.level))) }
                line.addLine(to: CGPoint(x: size.width, y: y(now)))
                var area = line
                area.addLine(to: CGPoint(x: size.width, y: ground)); area.addLine(to: CGPoint(x: x(first.at), y: ground)); area.closeSubpath()
                context.fill(area, with: .linearGradient(Gradient(colors: [.green.opacity(0.42), .green.opacity(0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: ground)))
                context.stroke(line, with: .color(.green), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: size.width - 6, y: y(now) - 3, width: 6, height: 6)), with: .color(.white))
            }
            .overlay { if readings.count < 3 { Text("Fills up over the day").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.45)) } }
            .accessibilityLabel("How full the battery was over the last day")
        }
    }
}

/// Ten bands for everything the Mac plays, a louder "loudest", and both ears in one.
private struct EqualiserPage: View {
    let accent: Color
    @ObservedObject private var box = Toolbox.shared
    @ObservedObject private var keeper = EqualiserKeeper.shared

    var body: some View {
        let now = box.s.equaliser
        HStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Array(EqualiserSettings.bands.enumerated()), id: \.offset) { i, band in
                    VStack(spacing: 4) {
                        Band(value: now.gains[i] / EqualiserSettings.reach, color: now.isOn ? accent : .white.opacity(0.4)) { value in
                            box.s.equaliser.gains[i] = (value * EqualiserSettings.reach * 2).rounded() / 2
                            if !box.s.equaliser.isOn { box.s.equaliser.isOn = true }
                        }
                        Text(band < 1000 ? "\(Int(band))" : "\(Int(band / 1000))k").font(.system(size: 9.5, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Int(band)) hertz")
                    .accessibilityValue("\(now.gains[i].formatted()) decibels")
                    .accessibilityAdjustableAction { way in box.s.equaliser.gains[i] = min(max(now.gains[i] + (way == .increment ? 1 : -1), -EqualiserSettings.reach), EqualiserSettings.reach) }
                }
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Button(now.isOn ? "On" : "Off") { withAnimation(Motion.quick) { box.s.equaliser.isOn.toggle() } }.buttonStyle(PillButtonStyle(tint: now.isOn ? accent : .white, prominent: now.isOn))
                    MenuButton { EqualiserSettings.presets.map { preset in .item(preset.name, isOn: preset.gains == now.gains) { withAnimation(Motion.move) { box.s.equaliser.gains = preset.gains; box.s.equaliser.isOn = true } } } } label: {
                        HStack(spacing: 5) { Text(EqualiserSettings.presets.first { $0.gains == now.gains }?.name ?? "Mine").lineLimit(1); Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.55) }
                    }
                    .buttonStyle(PillButtonStyle())
                }
                if let problem = keeper.problem, now.isOn {
                    Text(problem).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    Button("Allow…") { PermissionCenter.shared.ask(.systemAudio) }.buttonStyle(PillButtonStyle())
                } else {
                    IslandSlider(value: (now.boost - 1) / 2, symbol: "speaker.plus.fill", height: 24) { value in
                        box.s.equaliser.boost = 1 + (value * 20).rounded() / 10
                        if value > 0, !box.s.equaliser.isOn { box.s.equaliser.isOn = true }
                    }
                    .help("Louder than the loudest: up to three times")
                    HStack {
                        Text("Volume ×\(now.boost.formatted(.number.precision(.fractionLength(1))))").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                        Spacer(minLength: 4)
                        Button("Mono") { box.s.equaliser.mono.toggle(); if box.s.equaliser.mono { box.s.equaliser.isOn = true } }.buttonStyle(PillButtonStyle(prominent: now.mono)).help("The same in both ears")
                    }
                }
            }
            .frame(width: 176)
        }
        .frame(maxHeight: .infinity)
    }

    /// From -1 to 1, with the middle where it changes nothing.
    private struct Band: View {
        let value: Double
        let color: Color
        let onChange: (Double) -> Void
        @State private var hovering = false

        var body: some View {
            GeometryReader { geo in
                let high = geo.size.height, middle = high / 2, reach = middle - 6, y = middle - reach * CGFloat(value)
                ZStack {
                    Capsule().fill(.white.opacity(0.13)).frame(width: 5)
                    Capsule().fill(color).frame(width: 5, height: max(abs(y - middle), 1)).position(x: geo.size.width / 2, y: (y + middle) / 2)
                    Capsule().fill(.white).frame(width: hovering ? 20 : 16, height: 8).position(x: geo.size.width / 2, y: y)
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let new = Double((middle - drag.location.y) / reach)
                    // (It holds on to the middle a little.)
                    onChange(abs(new) < 0.06 ? 0 : min(max(new, -1), 1))
                })
                .simultaneousGesture(TapGesture(count: 2).onEnded { onChange(0) })
            }
            .onHover { inside in withAnimation(.easeOut(duration: 0.12)) { hovering = inside } }
            .help("Double-click for the middle")
        }
    }
}
