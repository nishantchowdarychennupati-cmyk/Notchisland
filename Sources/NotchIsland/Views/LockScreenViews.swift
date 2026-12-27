import AppKit
import SwiftUI

/// What's on the lock screen: small glass widgets, and the player under them.
struct LockScreenContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var stage: LockStage
    @ObservedObject var media: MediaController
    @ObservedObject var timer: QuickTimer
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var prefs: Preferences

    init(model: IslandModel, stage: LockStage) {
        self.model = model
        self.stage = stage
        media = model.media
        timer = model.timer
        battery = model.battery
        prefs = model.prefs
    }

    var body: some View {
        GeometryReader { geo in
            let gap = stage.backdrop == .wallpaper ? geo.size.height * LockLayout.clockGap : 0
            let height = geo.size.height - gap
            let room = stage.backdrop == .vinyl && prefs.recordScene != .turntable
            let size: LockPlayerSize = stage.isTucked ? .compact : (room && prefs.lockPlayerSize == .full ? .large : prefs.lockPlayerSize)
            let full = size == .full && prefs.lockScreenMedia && media.current != nil
            // The record sits on the left, so everything else moves over to the right of it.
            let beside = stage.backdrop == .vinyl && !room
            VStack(spacing: 12) {
                if prefs.lockScreenStatus { widgets }
                if prefs.lockScreenMedia, let track = media.current {
                    Group {
                        switch size {
                        case .compact: LockScreenMediaCard(media: media)
                        case .large: LockScreenPlayer(media: media, audio: model.audio, track: track)
                        case .full:
                            FullLockPlayer(model: model, stage: stage, track: track,
                                           room: CGSize(width: beside ? geo.size.width * 0.4 : min(geo.size.width - 80, 1080),
                                                        height: height - (prefs.lockScreenStatus ? 60 : 0)))
                        }
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            // The smaller players sit just under the clock's part of the screen; the full one fills what there is.
            .padding(.top, full || beside || room ? 0 : max(min(height * 0.34, height - 350), 0))
            .frame(width: room ? 420 : beside ? geo.size.width * 0.44 : geo.size.width, height: height, alignment: full || beside ? .center : .top)
            .frame(maxWidth: .infinity, alignment: beside || room ? .trailing : .center)
            .padding(.top, gap)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: media.current == nil)
        .animation(.spring(response: 0.5, dampingFraction: 0.88), value: stage.isTucked)
        .animation(.easeInOut(duration: 0.25), value: timer.isRunning)
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private var widgets: some View {
        HStack(spacing: 10) {
            if timer.isRunning {
                // (Not what it's for: anyone can read the lock screen.)
                widget("timer", .orange, timer.kind.label) {
                    Text(formatTime(timer.remaining.rounded(.up))).monospacedDigit().foregroundStyle(.orange)
                }
            }
            if prefs.weatherEnabled, let now = model.weather.current {
                HStack(spacing: 8) {
                    Image(systemName: WeatherService.symbol(code: now.code, isDay: now.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(model.weather.formatted(now.temperature)).font(.system(size: 15, weight: .semibold)).monospacedDigit()
                        Text(model.weather.rainText ?? WeatherService.describe(code: now.code)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                .lockWidget()
            }
            if battery.hasBattery && battery.isPluggedIn {
                widget(battery.isCharging ? "bolt.fill" : "powerplug.fill", .green, chargeText) { Text("\(battery.level)%").monospacedDigit() }
            }
            if prefs.lockScreenEvent, let next = model.nextEvent, next.start.timeIntervalSinceNow < 12 * 3600 {
                // Names of meetings are private, so only the time shows while the Mac is locked.
                widget("calendar", .red, "Next event") { Text(next.start.formatted(date: .omitted, time: .shortened)) }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var chargeText: String {
        guard battery.isCharging, let minutes = battery.minutesRemaining else { return battery.isCharging ? "Charging" : "Plugged in" }
        return minutes >= 60 ? "Full in \(minutes / 60)h \(minutes % 60)m" : "Full in \(minutes) min"
    }

    private func widget(_ symbol: String, _ color: Color, _ caption: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(color)
            VStack(alignment: .leading, spacing: 0) {
                value().font(.system(size: 15, weight: .semibold))
                Text(caption).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
            }
        }
        .lockWidget()
    }
}

private extension View {
    func lockWidget() -> some View {
        padding(.horizontal, 14)
            .frame(height: 48)
            .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
            .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }
}

/// The big player: cover, song, a progress bar you can drag, controls and volume.
private struct LockScreenPlayer: View {
    @ObservedObject var media: MediaController
    @ObservedObject var audio: SystemAudio
    let track: NowPlaying

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                LockArtwork(image: media.artwork, size: 72)
                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            LockTransport(media: media, audio: audio, track: track)
        }
        .padding(18)
        .frame(width: 380)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 30, style: .continuous)))
    }
}

/// The song's progress, the buttons and the volume, shared by the two bigger players.
struct LockTransport: View {
    @ObservedObject var media: MediaController
    @ObservedObject var audio: SystemAudio
    let track: NowPlaying
    @State private var scrub: Double?

    var body: some View {
        VStack(spacing: 14) {
            if track.duration > 0 {
                TimelineView(.periodic(from: .now, by: track.isPlaying ? 1 : 3600)) { context in
                    let position = scrub.map { $0 * track.duration } ?? media.position(at: context.date)
                    VStack(spacing: 5) {
                        LockBar(value: position / max(track.duration, 1)) { scrub = $0 } onEnd: { value in
                            media.seek(to: value * track.duration)
                            // Hold the new place until the player reports it.
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { scrub = nil }
                        }
                        HStack {
                            Text(formatTime(position))
                            Spacer()
                            Text("-" + formatTime(max(track.duration - position, 0)))
                        }
                        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            HStack(spacing: 44) {
                LockButton(symbol: media.skipSymbol(false), size: 22) { media.previousTrack() }
                LockButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 32) { media.playPause() }
                LockButton(symbol: media.skipSymbol(true), size: 22) { media.nextTrack() }
            }
            if audio.canSetVolume {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.fill").font(.system(size: 11))
                    LockBar(value: audio.isMuted ? 0 : Double(audio.volume)) { audio.setVolume(Float($0)) } onEnd: { _ in }
                    Image(systemName: "speaker.wave.3.fill").font(.system(size: 11))
                }
                .foregroundStyle(.white.opacity(0.7))
            }
        }
    }
}

/// A progress line that thickens while you drag it.
struct LockBar: View {
    let value: Double
    let onChange: (Double) -> Void
    let onEnd: (Double) -> Void
    @State private var dragging = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(.white.opacity(dragging ? 1 : 0.85)).frame(width: geo.size.width * CGFloat(min(max(value, 0), 1)))
            }
            .frame(height: dragging ? 9 : 6)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    dragging = true
                    onChange(min(max(Double(drag.location.x / max(geo.size.width, 1)), 0), 1))
                }
                .onEnded { drag in
                    dragging = false
                    onEnd(min(max(Double(drag.location.x / max(geo.size.width, 1)), 0), 1))
                })
        }
        .frame(height: 16)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: dragging)
    }
}

struct LockButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + 20, height: size + 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }
}

private struct LockArtwork: View {
    let image: NSImage?
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: size * 0.32)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.17, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
    }
}

/// The compact card: artwork, title, a progress line and the transport buttons.
private struct LockScreenMediaCard: View {
    @ObservedObject var media: MediaController

    var body: some View {
        if let track = media.current {
            HStack(spacing: 14) {
                LockArtwork(image: media.artwork, size: 84)
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                    }
                    if track.duration > 0 {
                        TimelineView(.periodic(from: .now, by: track.isPlaying ? 1 : 3600)) { context in
                            LockBar(value: media.position(at: context.date) / max(track.duration, 1)) { _ in } onEnd: { media.seek(to: $0 * track.duration) }
                                .frame(height: 6)
                        }
                    }
                    HStack(spacing: 14) {
                        LockButton(symbol: media.skipSymbol(false), size: 15) { media.previousTrack() }
                        LockButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 20) { media.playPause() }
                        LockButton(symbol: media.skipSymbol(true), size: 15) { media.nextTrack() }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(14)
            .frame(width: 380)
            .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 26, style: .continuous)))
        }
    }
}
