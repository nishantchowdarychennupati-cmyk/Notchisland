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
        model.prefs.$lockScreenMedia.merge(with: model.prefs.$lockScreenStatus)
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
                self?.model.showPeek(.info(symbol: "lock.open.fill", text: "Unlocked"), for: 1.4)
            }
        }
    }

    /// Something worth showing on the lock screen: music, a running timer, or charging.
    private var hasContent: Bool {
        let prefs = model.prefs
        return (prefs.lockScreenMedia && model.media.current != nil)
            || (prefs.lockScreenStatus && (model.timer.isRunning || (model.battery.hasBattery && model.battery.isPluggedIn)))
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
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 156),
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
        let host = NSHostingView(rootView: LockScreenContent(media: model.media, timer: model.timer,
                                                             battery: model.battery, prefs: model.prefs))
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
        let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height - 40)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

/// Status pill (timer, charging) above the media card.
private struct LockScreenContent: View {
    @ObservedObject var media: MediaController
    @ObservedObject var timer: QuickTimer
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var prefs: Preferences

    var body: some View {
        VStack(spacing: 10) {
            if prefs.lockScreenStatus && (timer.isRunning || (battery.hasBattery && battery.isPluggedIn)) {
                HStack(spacing: 14) {
                    if timer.isRunning {
                        Label(format(timer.remaining), systemImage: "timer")
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                    }
                    if battery.hasBattery && battery.isPluggedIn {
                        Label("\(battery.level)%", systemImage: battery.isCharging ? "battery.100percent.bolt" : "powerplug.fill")
                            .foregroundStyle(.green)
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(.ultraThinMaterial).environment(\.colorScheme, .dark))
                .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
            if prefs.lockScreenMedia && media.current != nil {
                LockScreenMediaCard(media: media, prefs: prefs)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 400, height: 156, alignment: .top)
        .animation(.easeInOut(duration: 0.25), value: timer.isRunning)
    }

    private func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The card itself: artwork, title, a progress line and the transport buttons.
private struct LockScreenMediaCard: View {
    @ObservedObject var media: MediaController
    @ObservedObject var prefs: Preferences

    var body: some View {
        Group {
            if let track = media.current {
                HStack(spacing: 14) {
                    artwork
                    VStack(alignment: .leading, spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                            Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                        }
                        if track.duration > 0 {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let fraction = media.position(at: context.date) / max(track.duration, 1)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(.white.opacity(0.18))
                                        Capsule().fill(.white.opacity(0.85))
                                            .frame(width: geo.size.width * CGFloat(min(max(fraction, 0), 1)))
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        HStack(spacing: 26) {
                            control("backward.fill", size: 15) { media.previousTrack() }
                            control(track.isPlaying ? "pause.fill" : "play.fill", size: 20) { media.playPause() }
                            control("forward.fill", size: 15) { media.nextTrack() }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(14)
                .foregroundStyle(.white)
                .background(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(.ultraThinMaterial)
                        .environment(\.colorScheme, .dark)
                        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black.opacity(0.25)))
                        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                )
                .transition(.opacity)
            }
        }
        .frame(width: 400, height: 112)
        .animation(.easeInOut(duration: 0.25), value: media.current?.title)
    }

    private var artwork: some View {
        Group {
            if let image = media.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: 26)).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(width: 84, height: 84)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
