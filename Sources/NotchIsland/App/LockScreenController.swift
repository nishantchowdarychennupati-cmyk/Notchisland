import AppKit
import Combine
import SkyLightWindow
import SwiftUI

/// What the lock screen's two windows agree on.
final class LockStage: ObservableObject {
    /// What replaces the wallpaper right now (`.wallpaper` for nothing).
    @Published var backdrop: LockBackground = .wallpaper
    /// Tucked away with the button on the player; back to normal the next time the Mac locks.
    @Published var isTucked = false
}

/// Where things go on the lock screen, as parts of the screen's height.
///
/// macOS keeps its clock in the top part and the password field in the bottom one. Nothing here ever covers
/// the password field, whatever the player looks like.
struct LockLayout {
    let screen: CGSize

    /// The bottom of the screen, left to macOS.
    static let login: CGFloat = 0.215
    var top: CGFloat { screen.height * 0.165 }
    var height: CGFloat { screen.height * (1 - Self.login) - top }
    /// macOS's own clock is taller than the slim one that comes with a background: this part of the
    /// height stays free under it.
    static let clockGap: CGFloat = 0.055 / (1 - 0.215 - 0.165)
}

/// Shows what's playing on the lock screen, and optionally a record or the cover in place of the wallpaper.
///
/// Normal windows can't appear over the lock screen, whatever their level. SkyLight (the window server)
/// lets a process create its own "space" at the lock screen's notification level, and windows moved into
/// it are drawn above the lock screen. The windows are moved there once and then only ordered in and out:
/// moving windows between spaces repeatedly is what makes SkyLight unstable.
final class LockScreenController {
    private let model: IslandModel
    private let stage = LockStage()
    private var window: NSPanel?
    private var backdrop: NSPanel?
    /// One for each display that shows it.
    private var desktops: [String: NSPanel] = [:]
    private lazy var snow = Snowfall(model: model)
    private var isLocked = false
    /// The background stays for a moment after a pause, so pausing to answer someone doesn't flip the screen.
    private var lingering = false
    private var lingerEnd: DispatchWorkItem?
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
        // A display plugged in or out, or a new resolution.
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update()
        })
        // Show or hide as playback starts and stops.
        model.media.$current
            .map { $0.map { $0.isPlaying ? 2 : 1 } ?? 0 }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.playbackChanged(playing: state == 2) }
            .store(in: &cancellables)
        model.timer.$remaining.map { $0 > 0 }.removeDuplicates()
            .merge(with: model.battery.$isPluggedIn.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        // (A published value changes just after it's announced, hence the hop.)
        Publishers.MergeMany(
            model.prefs.$lockScreenMedia.map { _ in () }.eraseToAnyPublisher(), model.prefs.$lockScreenStatus.map { _ in () }.eraseToAnyPublisher(),
            model.prefs.$lockScreenEvent.map { _ in () }.eraseToAnyPublisher(), model.prefs.$lockPlayerSize.map { _ in () }.eraseToAnyPublisher(),
            model.prefs.$lockBackground.map { _ in () }.eraseToAnyPublisher(), model.prefs.$desktopBackground.map { _ in () }.eraseToAnyPublisher(),
            model.prefs.$sceneHiddenDisplays.map { _ in () }.eraseToAnyPublisher(), model.prefs.$snow.map { _ in () }.eraseToAnyPublisher(), model.power.$isLowPowerMode.map { _ in () }.eraseToAnyPublisher(),
            model.power.$isScreenAsleep.map { _ in () }.eraseToAnyPublisher(),
            stage.$isTucked.map { _ in () }.eraseToAnyPublisher())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }
            .store(in: &cancellables)
    }

    private func setLocked(_ locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        if locked { stage.isTucked = false }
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

    private func playbackChanged(playing: Bool) {
        lingerEnd?.cancel()
        if playing {
            lingering = true
        } else if lingering {
            let work = DispatchWorkItem { [weak self] in
                self?.lingering = false
                self?.update()
            }
            lingerEnd = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
        }
        update()
    }

    /// Something worth showing on the lock screen: music, a running timer, or charging.
    private var hasContent: Bool {
        let prefs = model.prefs
        return (prefs.lockScreenMedia && model.media.current != nil)
            || (prefs.lockScreenStatus && (model.timer.isRunning || (model.battery.hasBattery && model.battery.isPluggedIn)
                                           || (prefs.weatherEnabled && model.weather.current != nil)))
    }

    private var screen: NSScreen? { NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first }

    private func update() {
        guard let frame = screen?.frame else { return }
        let prefs = model.prefs, playing = model.media.current != nil && lingering
        let wanted: LockBackground = isLocked && prefs.lockScreenMedia && playing && !stage.isTucked ? prefs.lockBackground : .wallpaper
        if stage.backdrop != wanted { withAnimation(.easeInOut(duration: 0.5)) { stage.backdrop = wanted } }

        if wanted != .wallpaper {
            let panel = backdrop ?? makeWindow(LockBackdropWindow(model: model, stage: stage), frame: frame, clickable: false)
            if backdrop == nil {
                backdrop = panel
                panel.level = .screenSaver
                SkyLightOperator.shared.delegateWindow(panel)
            }
            show(panel, at: frame)
            // The player always stays in front of it.
            if let window, window.isVisible { window.order(.above, relativeTo: panel.windowNumber) }
        } else {
            hide(backdrop, slowly: isLocked)
        }

        if isLocked && hasContent {
            let layout = LockLayout(screen: frame.size)
            let place = NSRect(x: frame.minX, y: frame.maxY - layout.top - layout.height, width: frame.width, height: layout.height)
            let panel = window ?? makeWindow(LockScreenContent(model: model, stage: stage), frame: place, clickable: true)
            if window == nil {
                window = panel
                SkyLightOperator.shared.delegateWindow(panel)
            }
            show(panel, at: place)
        } else {
            hide(window, slowly: false)
        }

        // Behind the desktop icons, while you work.
        let wantsDesktop = prefs.desktopBackground && prefs.lockBackground != .wallpaper && playing && !isLocked
        var used = Set<String>()
        for screen in NSScreen.screens where wantsDesktop && !prefs.sceneHiddenDisplays.contains(screen.localizedName) {
            let name = screen.localizedName
            used.insert(name)
            let panel = desktops[name] ?? makeWindow(DesktopBackdrop(model: model), frame: screen.frame, clickable: false)
            if desktops[name] == nil {
                desktops[name] = panel
                panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
                // Part of your desktop, so it's in your screenshots of it.
                panel.sharingType = .readOnly
            }
            show(panel, at: screen.frame)
        }
        for (name, panel) in desktops where !used.contains(name) { hide(panel, slowly: true) }
        snow.set(prefs.snow && playing && model.media.isPlaying && !isLocked && !model.power.isLowPowerMode && !model.power.isScreenAsleep && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private func show(_ panel: NSPanel, at frame: NSRect) {
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // Already up: its contents update by themselves. (Fading it in again made it flash.)
        guard !panel.isVisible || leaving.contains(ObjectIdentifier(panel)) else { return }
        leaving.remove(ObjectIdentifier(panel))
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.45
            panel.animator().alphaValue = 1
        }
    }

    /// Windows on their way out, which may be called back before they've gone.
    private var leaving: Set<ObjectIdentifier> = []

    /// Keeps the window (and its space) alive; just takes it off screen.
    private func hide(_ panel: NSPanel?, slowly: Bool) {
        guard let panel, panel.isVisible else { return }
        let id = ObjectIdentifier(panel)
        guard slowly else {
            leaving.remove(id)
            return panel.orderOut(nil)
        }
        guard leaving.insert(id).inserted else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.leaving.remove(id) != nil else { return }
            panel.orderOut(nil)
        })
    }

    private func makeWindow(_ view: some View, frame: NSRect, clickable: Bool) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.sharingType = .none
        // Set only when needed: leaving it alone is what lets clicks through the see-through parts.
        if !clickable { panel.ignoresMouseEvents = true }
        // In a plain view of its own: as the window's content view, SwiftUI resizes the window to fit whatever
        // it shows, which fights with the size set here until AppKit gives up and stops the app.
        let box = NSView(frame: NSRect(origin: .zero, size: frame.size))
        let host = IslandHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = box.bounds
        host.autoresizingMask = [.width, .height]
        box.addSubview(host)
        panel.contentView = box
        return panel
    }
}
