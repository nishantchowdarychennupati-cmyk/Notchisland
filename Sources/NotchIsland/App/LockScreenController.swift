import AppKit
import Combine
import SkyLightWindow
import SwiftUI

/// Shows a Now Playing card on the lock screen.
///
/// Normal windows can't appear over the lock screen, whatever their level. SkyLight (the window server)
/// lets a process create its own "space" at the lock screen's notification level, and windows moved into
/// it are drawn above the lock screen. The window is moved there once and then only ordered in and out:
/// moving windows between spaces repeatedly is what makes SkyLight unstable.
final class LockScreenController {
    /// Room for the widgets and the big player.
    static let size = CGSize(width: 560, height: 330)

    private let model: IslandModel
    private var window: NSPanel?
    private var delegated = false
    private var isLocked = false
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()

    init(model: IslandModel) {
        self.model = model
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.setLocked(true)
        })
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.setLocked(false)
        })
        // Fast user switching back to this account also means we're unlocked.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.setLocked(false)
        })
        // Show or hide as playback starts and stops while locked.
        model.media.$current
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        model.timer.$remaining.map { $0 > 0 }.removeDuplicates()
            .merge(with: model.battery.$isPluggedIn.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        model.prefs.$lockScreenMedia.merge(with: model.prefs.$lockScreenStatus, model.prefs.$lockScreenLarge, model.prefs.$lockScreenEvent)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }
            .store(in: &cancellables)
    }

    private func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        update()
        // Welcome back: a little unlock activity in the notch (like iPhone's Face ID padlock).
        if !locked && model.prefs.unlockAnimation {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.model.showPeek(.unlocked, for: 1.7)
            }
        }
        // The first time each morning, with the weather and the day ahead.
        if !locked {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in self?.model.greet() }
        }
    }

    /// Something worth showing on the lock screen: music, a running timer, or charging.
    private var hasContent: Bool {
        let prefs = model.prefs
        return (prefs.lockScreenMedia && model.media.current != nil)
            || (prefs.lockScreenStatus && (model.timer.isRunning || (model.battery.hasBattery && model.battery.isPluggedIn)
                                           || (prefs.weatherEnabled && model.weather.current != nil)))
    }

    private func update() {
        let show = isLocked && hasContent
        if show {
            let panel = window ?? makeWindow()
            position(panel)
            if !delegated {
                SkyLightOperator.shared.delegateWindow(panel)
                delegated = true
            }
            // Already up: its contents update by themselves. (Fading it in again made it flash.)
            guard !panel.isVisible else { return }
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                panel.animator().alphaValue = 1
            }
        } else if let panel = window, panel.isVisible {
            // Keep the window (and its space) alive; just take it off screen.
            panel.orderOut(nil)
        }
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.sharingType = .none
        let host = NSHostingView(rootView: LockScreenContent(model: model))
        host.frame = panel.contentView?.bounds ?? .zero
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        window = panel
        return panel
    }

    /// Centred, a little below the middle of the built-in (or main) screen, clear of the clock and the
    /// password field.
    private func position(_ panel: NSPanel) {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.frame else { return }
        let size = panel.frame.size
        // The clock takes the top quarter and the password field the bottom fifth; this sits between them.
        let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.midY + frame.height * 0.08 - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

/// What's on the lock screen: small glass widgets, and the player under them.
private struct LockScreenContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var timer: QuickTimer
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var prefs: Preferences

    init(model: IslandModel) {
        self.model = model
        media = model.media
        timer = model.timer
        battery = model.battery
        prefs = model.prefs
    }

    var body: some View {
        VStack(spacing: 12) {
            if prefs.lockScreenStatus { widgets }
            if prefs.lockScreenMedia, let track = media.current {
                Group {
                    if prefs.lockScreenLarge {
                        LockScreenPlayer(media: media, audio: model.audio, track: track)
                    } else {
                        LockScreenMediaCard(media: media)
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            Spacer(minLength: 0)
        }
        .frame(width: LockScreenController.size.width, height: LockScreenController.size.height, alignment: .top)
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: media.current == nil)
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
    @State private var scrub: Double?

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
                LockButton(symbol: "backward.fill", size: 22) { media.previousTrack() }
                LockButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 32) { media.playPause() }
                LockButton(symbol: "forward.fill", size: 22) { media.nextTrack() }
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
        .padding(18)
        .frame(width: 380)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 30, style: .continuous)))
    }
}

/// A progress line that thickens while you drag it.
private struct LockBar: View {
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

private struct LockButton: View {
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
                        LockButton(symbol: "backward.fill", size: 15) { media.previousTrack() }
                        LockButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 20) { media.playPause() }
                        LockButton(symbol: "forward.fill", size: 15) { media.nextTrack() }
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
