import SwiftUI

/// Volume and brightness sliders, output device, and live system stats.
struct SystemView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var audio: SystemAudio
    @ObservedObject var brightness: BrightnessController
    @ObservedObject var stats: SystemStats
    @ObservedObject var battery: BatteryMonitor

    @AppStorage("systemShowsTopApps") private var showTopApps = false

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
                if brightness.isAvailable {
                    IslandSlider(value: Double(brightness.brightness),
                                 symbol: brightness.brightness < 0.5 ? "sun.min.fill" : "sun.max.fill",
                                 color: .yellow) { brightness.set(Float($0)) }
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

            ZStack(alignment: .topTrailing) {
                Group {
                    if showTopApps {
                        topApps.transition(.opacity.combined(with: .move(edge: .trailing)))
                    } else {
                        overview.transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                Button {
                    withAnimation(islandSpring) { showTopApps.toggle() }
                } label: {
                    Image(systemName: showTopApps ? "gauge.with.dots.needle.33percent" : "list.number")
                }
                .buttonStyle(IconButtonStyle(size: 20))
                .help(showTopApps ? "Show gauges" : "Show the apps using the most CPU, GPU and memory")
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .islandCard()
        }
        .onAppear { stats.processesVisible = showTopApps }
        .onDisappear { stats.processesVisible = false }
        .onChange(of: showTopApps) { _, show in stats.processesVisible = show }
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
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
            VStack(alignment: .leading, spacing: 5) {
                Sparkline(values: stats.cpuHistory, color: .cyan)
                    .frame(height: 30)
                    .help("Processor use over the last minute or so")
                row("arrow.down", formatBytes(stats.downBytesPerSec, perSecond: true), .cyan)
                row("arrow.up", formatBytes(stats.upBytesPerSec, perSecond: true), .orange)
                if battery.hasBattery { row(battery.isCharging ? "bolt.fill" : "battery.75", batteryText, .green) }
                if stats.thermal != .nominal { row("thermometer.medium", thermalText, .orange) }
            }
            .frame(width: 118, alignment: .leading)
            .padding(.trailing, 20)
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
        .padding(.trailing, 24)
    }

    private var batteryText: String {
        if let minutes = battery.minutesRemaining {
            let time = "\(minutes / 60)h \(minutes % 60)m"
            return battery.isCharging ? "Full in \(time)" : "\(time) left"
        }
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
                extra()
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
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(color)
            if items.isEmpty {
                Text(emptyText)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.4))
            }
            ForEach(items) { item in
                HStack(spacing: 5) {
                    Group {
                        if let icon = item.icon {
                            Image(nsImage: icon).resizable()
                        } else {
                            Image(systemName: "gearshape.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .frame(width: 14, height: 14)
                    Text(item.name)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 2)
                    Text(format(item.value))
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(color)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: items)
    }
}
