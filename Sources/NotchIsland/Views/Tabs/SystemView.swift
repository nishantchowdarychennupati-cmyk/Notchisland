import SwiftUI

/// Volume and brightness sliders, output device, and live system stats.
struct SystemView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var audio: SystemAudio
    @ObservedObject var brightness: BrightnessController
    @ObservedObject var stats: SystemStats
    @ObservedObject var battery: BatteryMonitor

    private enum Page: String, CaseIterable {
        case gauges, apps, mixer

        var symbol: String {
            switch self {
            case .gauges: return "gauge.with.dots.needle.33percent"
            case .apps: return "list.number"
            case .mixer: return "slider.vertical.3"
            }
        }

        var help: String {
            switch self {
            case .gauges: return "Gauges"
            case .apps: return "The apps using the most CPU, GPU and memory"
            case .mixer: return "A volume for each app"
            }
        }
    }

    @AppStorage("systemPage") private var page = Page.gauges

    init(model: IslandModel) {
        self.model = model
        audio = model.audio
        brightness = model.brightness
        stats = model.stats
        battery = model.battery
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                IslandSlider(
                    value: audio.isMuted ? 0 : Double(audio.volume),
                    symbol: CompactView.volumeSymbol(audio.volume, muted: audio.isMuted),
                    color: .white
                ) { audio.setVolume(Float($0)) }
                .wheelTarget(.volume) { steps in audio.setVolume(audio.volume + Float(steps) / 32) }
                if brightness.isAvailable {
                    IslandSlider(value: Double(brightness.brightness),
                                 symbol: brightness.brightness < 0.5 ? "sun.min.fill" : "sun.max.fill",
                                 color: .yellow) { brightness.set(Float($0)) }
                        .wheelTarget(.brightness) { steps in brightness.set(min(max(brightness.brightness + Float(steps) / 32, 0), 1)) }
                }
                HStack(spacing: 6) {
                    Image(systemName: audio.outputSymbol).font(.system(size: 11))
                    Text(audio.outputName)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button { audio.toggleMute() } label: {
                        Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.fill")
                    }
                    .buttonStyle(IconButtonStyle(size: 20))
                }
                .foregroundStyle(.white.opacity(0.7))
            }
            .padding(10)
            .frame(width: 200)
            .frame(maxHeight: .infinity)
            .islandCard()
            .staggerIn(0)

            HStack(spacing: 6) {
                ZStack {
                    switch page {
                    case .gauges: overview.transition(.blurReplace)
                    case .apps: topApps.transition(.blurReplace)
                    case .mixer: MixerPage(mixer: model.mixer).transition(.blurReplace)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                VStack(spacing: 6) {
                    ForEach(Page.allCases, id: \.self) { item in
                        Button { withAnimation(islandSpring) { page = item } } label: {
                            Image(systemName: item.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(page == item ? 1 : 0.5))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(.white.opacity(page == item ? 0.18 : 0)))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .hint(item.help)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .islandCard()
            .staggerIn(1)
        }
        .onAppear {
            stats.processesVisible = page == .apps
            battery.readHealth()
        }
        .onDisappear { stats.processesVisible = false }
        .onChange(of: page) { _, page in stats.processesVisible = page == .apps }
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
                if let health = battery.health {
                    row("heart.fill", "\(health)% health", health >= 80 ? .pink : .orange)
                        .help(battery.cycles.map { "The battery has been through \($0) charge cycles" } ?? "How much of its original charge the battery still holds")
                }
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
                    Image(nsImage: icon).resizable()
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle("App Volume", symbol: "slider.vertical.3", color: .cyan)
            if !mixer.isAvailable {
                hint("This needs macOS 14.2 or later.")
            } else if let problem = mixer.problem {
                hint(problem)
                Button("Open Settings") { Permission.screenRecording.openSettings() }.buttonStyle(PillButtonStyle())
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
            Text(app.name).font(.system(size: 12, weight: .medium)).lineLimit(1).frame(width: 84, alignment: .leading)
            IslandSlider(value: level, symbol: CompactView.volumeSymbol(Float(level), muted: false), onChange: set)
                .wheelTarget(.app(app.id)) { steps in set(min(max(level + steps / 32, 0), 1)) }
            Text("\(Int((level * 100).rounded()))%")
                .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.7))
                .frame(width: 36, alignment: .trailing)
        }
        .opacity(app.isPlaying ? 1 : 0.6)
    }
}
