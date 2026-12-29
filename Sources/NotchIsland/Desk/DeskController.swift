import AppKit
import Combine
import IOKit.pwr_mgt
import SwiftUI

/// A panel that can take the keyboard without bringing NotchIsland to the front.
final class DeskPanel: NSPanel {
    var takesKeys = true
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { takesKeys }
    override func keyDown(with event: NSEvent) { if onKey?(event) != true { super.keyDown(with: event) } }
    override func cancelOperation(_ sender: Any?) {}
}

/// Puts up the desk display, the breaks and the posture frost, and takes them down again.
final class DeskController: ObservableObject {
    @Published private(set) var isUp = false
    @Published private(set) var pausedUntil: Date?

    private let model: IslandModel
    private let store = DeskStore.shared
    private let state = DeskState()
    private var panel: DeskPanel?
    private var breakPanels: [DeskPanel] = []
    private var notice: DeskPanel?
    private var missed: DeskPanel?
    private var frost: DeskPanel?
    private var monitors: [Any] = []
    private var timer: Timer?
    private var hideControls: DispatchWorkItem?
    private var shownAt = Date()
    private var startedIdle = false
    private var idleBlocked = false
    private var assertion: IOPMAssertionID = 0
    private var cancellables = Set<AnyCancellable>()
    private var swipe: (x: CGFloat, y: CGFloat, axis: Int) = (0, 0, 0)
    /// How fast the fingers were going when they left: the last event itself no longer moves.
    private var speed: CGFloat = 0
    private var lidOn = false

    init(model: IslandModel) {
        self.model = model
        model.jobs.onSignal = { [weak self] in self?.signal($0) }
        model.breaks.$phase.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in self?.follow($0) }.store(in: &cancellables)
        store.$s.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.apply() }.store(in: &cancellables)
        model.power.$isScreenAsleep.receive(on: DispatchQueue.main).sink { [weak self] asleep in if asleep, self?.state.isSecond == false { self?.hide(back: false) }; self?.apply() }.store(in: &cancellables)
        LidSensor.shared.onTilt = { [weak self] in
            guard let self, self.pausedUntil == nil, !self.isUp, !self.model.power.isScreenAsleep, !Self.isLocked else { return }
            self.show()
        }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.apply() }
    }

    private static var isLocked: Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false }

    // MARK: Following the settings

    private func apply() {
        let s = store.s, awake = !model.power.isScreenAsleep, night = isNight(Date())
        if state.night != night { state.night = night }
        model.breaks.setRunning(awake && (s.breaks || s.posture || s.faces.contains { $0.face == .streak && $0.on }))
        model.posture.setOn(s.posture && awake)
        showFrost(s.posture && awake)
        LidSensor.shared.limit = s.lidStart ? s.lidAngle : nil
        if s.lidStart != lidOn { lidOn = s.lidStart; lidOn ? LidSensor.shared.start() : LidSensor.shared.stop() }
        if s.stays && awake && s.display > 0 && NSScreen.screens.count > 1 { if !isUp { show(second: true) } } else if state.isSecond && isUp { hide(back: false) }
        if isUp { feed(true) }
        model.updateDeskHelpers()
    }

    func pause(_ on: Bool) { pausedUntil = on ? Date().addingTimeInterval(3600) : nil }

    /// What the display will do next, in words.
    var plan: String {
        let s = store.s
        if let pausedUntil { return "Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))" }
        if !s.idleStart { return s.lidStart ? "Starts when you tilt the lid back" : "Starts when you ask" }
        if model.battery.hasBattery, !model.battery.isPluggedIn, !s.onBattery { return "Starts by itself on the charger" }
        return "Starts after \(s.idleMinutes) \(s.idleMinutes == 1 ? "minute" : "minutes") away"
    }

    private func tick() {
        let s = store.s, now = Date()
        if let until = pausedUntil, until < now { pausedUntil = nil }
        let night = isNight(now)
        if state.night != night { state.night = night }
        guard isUp else {
            let idle = IdleMonitor.secondsIdle
            if idle < 5 { idleBlocked = false }
            guard s.idleStart, pausedUntil == nil, !idleBlocked, idle >= Double(s.idleMinutes * 60), !IdleMonitor.somethingKeepsDisplayAwake, !model.power.isScreenAsleep,
                  s.onBattery || model.battery.isPluggedIn || !model.battery.hasBattery, !Self.isLocked, model.breaks.phase == .none else { return }
            return show(idle: true)
        }
        guard !state.isSecond else { return }
        let up = now.timeIntervalSince(shownAt)
        if model.battery.hasBattery, !model.battery.isPluggedIn, model.battery.level <= 20 || (up > 1800 && !s.onBattery) { return hide() }
        if s.offAfterHours > 0, up > Double(s.offAfterHours) * 3600 { idleBlocked = true; return hide(back: false) }
        if s.lockWhile > 0, up > Double(s.lockWhile * 60) { idleBlocked = true; hide(back: false); SystemSwitches.lockScreen() }
    }

    private func isNight(_ now: Date) -> Bool {
        let s = store.s, minute = Calendar.current.component(.hour, from: now) * 60 + Calendar.current.component(.minute, from: now)
        func between(_ a: Int, _ b: Int) -> Bool { a == b ? true : (a < b ? minute >= a && minute < b : minute >= a || minute < b) }
        switch s.night {
        case .off: return false
        case .always: return true
        case .hours: return between(s.nightFrom, s.nightUntil)
        case .sun: return DeskSun.today(model, now).map { now < $0.rise || now > $0.set } ?? between(21 * 60, 6 * 60)
        }
    }

    // MARK: Up and down

    func toggle() { isUp && !state.isSecond ? hide() : show() }

    private func screen() -> NSScreen? {
        let list = NSScreen.screens, wanted = store.s.display
        if wanted > 0, wanted <= list.count { return list[wanted - 1] }
        return list.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    func show(idle: Bool = false, second: Bool = false, tips: Bool = false) {
        if isUp { guard state.isSecond, !second else { return }; hide(back: false) }
        guard let screen = screen() else { return }
        model.jobs.forgetMissed()
        missed?.orderOut(nil)
        state.isSecond = second
        state.night = isNight(Date())
        (state.controls, state.drag, state.trying, state.hint) = (false, 0, nil, 0)
        state.page = min(state.page, max(store.s.pages.count - 1, 0))
        let panel = make(DeskDisplayView(model: model, state: state) { [weak self] in
            guard let self else { return }
            // On a screen of its own a click only tidies up.
            self.state.isSecond ? self.model.jobs.clearOver() : self.hide()
        }, on: screen.frame, level: second ? .normal : .screenSaver)
        panel.takesKeys = !second
        if second { panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1) }
        panel.acceptsMouseMovedEvents = true
        panel.onKey = { [weak self] in self?.key($0) ?? false }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        if !second { panel.makeKey(); NSCursor.setHiddenUntilMouseMoves(true) }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.7; panel.animator().alphaValue = 1 }
        self.panel = panel
        (isUp, shownAt, startedIdle) = (true, Date(), idle)
        model.breaks.isAway = !second
        feed(true)
        if !second {
            IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "NotchIsland desk display" as CFString, &assertion)
            watchMouse()
            let first = UserDefaults.standard.integer(forKey: "deskTips") < 2 && !idle
            if tips || first { if !tips { UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "deskTips") + 1, forKey: "deskTips") }; giveTips() }
        }
    }

    private func giveTips() {
        for (i, step) in [1, 2, 3, 0].enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(i) * 3.4) { [weak self] in guard let self, self.isUp else { return }; withAnimation(.easeInOut(duration: 0.4)) { self.state.hint = step } }
        }
    }

    /// `back`: someone has returned, rather than the display putting itself away.
    func hide(back: Bool = true) {
        guard isUp, let panel else { return }
        let up = Date().timeIntervalSince(shownAt), second = state.isSecond
        (isUp, self.panel) = (false, nil)
        state.isSecond = false
        monitors.forEach { NSEvent.removeMonitor($0) }
        monitors = []
        model.breaks.isAway = false
        feed(false)
        model.deskClosed()
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
        NSCursor.unhide()
        let lock = back && !second && store.s.lockAfter > 0 && up >= Double(store.s.lockAfter * 60)
        if lock { SystemSwitches.lockScreen() }
        NSAnimationContext.runAnimationGroup({ $0.duration = lock ? 0.6 : 0.28; panel.animator().alphaValue = 0 }, completionHandler: { panel.orderOut(nil); panel.contentView = nil; Front.giveBack() })
        if back && !second && !model.jobs.missed.isEmpty { showMissed(model.jobs.missed) }
    }

    /// Live data for the faces that are on, only while they can be seen.
    private func feed(_ on: Bool) {
        let s = store.s, kinds = Set(s.faces.filter(\.on).compactMap(\.face.board).flatMap { s.boards[$0].widgets.map(\.kind) })
        model.jobs.setWatching(on || isResting)
        model.deskNeedsWeather = on || !kinds.isDisjoint(with: [.weather, .temperature, .hourly, .nextDays, .wind, .brief, .sun]) && on
        let mac = on && !kinds.isDisjoint(with: [.system, .cpu, .memory, .disk, .network])
        if mac { model.stats.start(interval: 2) } else if !on { model.stats.stop() }
        model.bluetooth.setVisible(on && kinds.contains(.batteries))
        if on { model.calendar.reload(); if kinds.contains(.batteries) { model.watch.readAccessories() } }
        model.updateDeskHelpers()
    }
    private var isResting: Bool { if case .on = model.breaks.phase { return true } else { return false } }

    private func make(_ view: some View, on frame: NSRect, level: NSWindow.Level) -> DeskPanel {
        let panel = DeskPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        let box = NSView(frame: NSRect(origin: .zero, size: frame.size)), host = IslandHostingView(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = box.bounds
        host.autoresizingMask = [.width, .height]
        box.addSubview(host)
        panel.contentView = box
        panel.setFrame(frame, display: false)
        return panel
    }

    // MARK: Hands on

    private func key(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 123: turn(-1)
        case 124: turn(1)
        case 125: change(1)
        case 126: change(-1)
        default: hide()
        }
        return true
    }

    private func watchMouse() {
        let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            if event.type == .scrollWheel { self.scroll(event); return nil }
            let up = Date().timeIntervalSince(self.shownAt)
            // Still here after all.
            if self.startedIdle && up < 10 { if up > 0.6 { self.hide() }; return event }
            if up > 1 {
                self.state.controls = true
                self.hideControls?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.state.controls = false; if self?.isUp == true { NSCursor.setHiddenUntilMouseMoves(true) } }
                self.hideControls = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
            }
            return event
        }
        if let local { monitors.append(local) }
    }

    /// Pages follow the fingers, and settle on whichever is nearer or where they were thrown.
    private func scroll(_ event: NSEvent) {
        guard let width = panel?.frame.width else { return }
        if event.phase.isEmpty && event.momentumPhase.isEmpty {
            // An ordinary wheel: one step at a time.
            swipe.y += event.scrollingDeltaY + event.scrollingDeltaX
            if abs(swipe.y) >= (event.hasPreciseScrollingDeltas ? 40 : 1) { turn(swipe.y < 0 ? 1 : -1); swipe.y = 0 }
            return
        }
        if event.phase == .began || event.phase == .mayBegin { swipe = (0, 0, 0); speed = 0 }
        if event.phase == .changed {
            swipe.x += event.scrollingDeltaX
            swipe.y += event.scrollingDeltaY
            speed = speed * 0.6 + event.scrollingDeltaX * 0.4
            if swipe.axis == 0, max(abs(swipe.x), abs(swipe.y)) > 8 { swipe.axis = abs(swipe.x) > abs(swipe.y) ? 1 : 2 }
            if swipe.axis == 1, store.s.pages.count > 1 { state.drag = min(max(swipe.x / (width * 0.55), -1), 1) }
            if swipe.axis == 2, abs(swipe.y) > 70 { change(swipe.y < 0 ? 1 : -1); swipe.axis = 3 }
        }
        if event.phase == .ended || event.phase == .cancelled, swipe.axis == 1 {
            let go = event.phase == .ended && speed * swipe.x >= 0 && (abs(swipe.x) > 110 || abs(speed) > 7 && abs(swipe.x) > 25)
            settle(go ? (state.drag < 0 ? 1 : -1) : 0)
        }
    }

    private func settle(_ step: Int) {
        let count = store.s.pages.count, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        guard step != 0, count > 1 else { return withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { state.drag = 0 } }
        if state.drag == 0 { state.drag = step > 0 ? -0.001 : 0.001 }
        let land = { [weak self] in
            guard let self else { return }
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { self.state.page = (self.state.page + step + count) % count; self.state.drag = 0; self.state.trying = nil }
        }
        if still { return land() }
        withAnimation(.spring(response: 0.42, dampingFraction: 0.9), completionCriteria: .logicallyComplete) { state.drag = step > 0 ? -1 : 1 } completion: { land() }
    }

    func turn(_ step: Int) { guard abs(state.drag) < 0.5 else { return }; settle(step) }

    /// Another look for this face. The main page keeps it; a starred one only tries it.
    private func change(_ step: Int) {
        let pages = store.s.pages
        guard state.page < pages.count else { return }
        let page = pages[state.page], looks = page.face.looks, now = state.trying ?? page
        guard looks.count > 1, let index = looks.firstIndex(of: now) else { return }
        let next = looks[(index + step + looks.count) % looks.count]
        state.turnedVertically = CGFloat(step)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.88)) {
            if let face = store.s.faces.firstIndex(where: { $0.face == page.face }), store.s.faces[face].look == page, store.s.faces[face].stars.isEmpty { store.s.faces[face].look = next } else { state.trying = next }
        }
    }

    // MARK: Jobs

    private func signal(_ job: DeskJob) {
        let s = store.s
        guard isUp || isResting else { return }
        if isUp, let page = s.pages.firstIndex(where: { $0.face == .jobs }), page != state.page { withAnimation(.easeInOut(duration: 0.5)) { state.trying = nil; state.page = page } }
        guard !state.night, !model.mic.isInUse else { return }
        switch job.state {
        case .needs: if s.chimeNeeds { Chime.play(.needs, volume: s.chimeVolume) }
        case .failed: if s.chimeFailed { Chime.play(.failed, volume: s.chimeVolume) }
        case .done, .finished: if s.chimeDone { Chime.play(.done, volume: s.chimeVolume) }
        case .running: break
        }
    }

    private func showMissed(_ list: [DeskJob]) {
        guard let screen = NSScreen.main else { return }
        missed?.orderOut(nil)
        let size = NSSize(width: 410, height: min(CGFloat(list.count), 6) * 47 + 116), area = screen.visibleFrame
        let card = make(MissedCard(jobs: model.jobs, list: list) { [weak self] in self?.missed?.orderOut(nil); self?.missed = nil; self?.model.jobs.forgetMissed() }, on: NSRect(x: area.maxX - size.width, y: area.maxY - size.height, width: size.width, height: size.height), level: .statusBar)
        card.takesKeys = false
        card.orderFrontRegardless()
        missed = card
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak card, weak self] in if let card, self?.missed === card { card.orderOut(nil); self?.missed = nil } }
    }

    // MARK: Breaks

    private func follow(_ phase: BreakKeeper.Phase) {
        notice?.orderOut(nil)
        notice = nil
        if case .on = phase {} else if !breakPanels.isEmpty {
            let old = breakPanels
            breakPanels = []
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.5; old.forEach { $0.animator().alphaValue = 0 } }, completionHandler: { old.forEach { $0.orderOut(nil); $0.contentView = nil }; Front.giveBack() })
            model.jobs.setWatching(isUp)
        }
        switch phase {
        case .none: break
        case .soon(let kind, let at):
            guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
            let size = NSSize(width: 470, height: 96), top = max(screen.safeAreaInsets.top, 26)
            let panel = make(BreakNotice(breaks: model.breaks, kind: kind, at: at), on: NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - top - size.height + 12, width: size.width, height: size.height), level: .statusBar)
            panel.onKey = { [weak self] event in
                guard let self else { return true }
                switch event.charactersIgnoringModifiers {
                case "1": if self.model.breaks.canPostpone { self.model.breaks.postpone(1) }
                case "5": if self.model.breaks.canPostpone { self.model.breaks.postpone(5) }
                case "s": if !self.store.s.strict { self.model.breaks.skip() }
                // Meant for the app you're in. (The keys only go back to it once the notice has left the screen.)
                default: self.notice?.orderOut(nil); self.notice?.orderFrontRegardless()
                }
                return true
            }
            panel.orderFrontRegardless()
            notice = panel
        case .on(let kind, let until, let length):
            guard breakPanels.isEmpty else { return }
            for (i, screen) in NSScreen.screens.enumerated() {
                let panel = make(BreakView(model: model, kind: kind, until: until, length: length), on: screen.frame, level: .screenSaver)
                panel.onKey = { [weak self] event in
                    if let self, event.keyCode == 53, !self.store.s.strict || self.model.breaks.isPreview { self.model.breaks.skip() }
                    return true
                }
                panel.orderFrontRegardless()
                if i == 0 { panel.makeKey() }
                breakPanels.append(panel)
            }
            model.jobs.setWatching(true)
        }
    }

    /// The keyboard for the ten-second notice.
    func focusNotice() { notice?.makeKeyAndOrderFront(nil) }

    private func showFrost(_ on: Bool) {
        if on, frost == nil, let screen = NSScreen.main {
            let panel = make(PostureFrost(posture: model.posture), on: screen.frame, level: .statusBar)
            panel.ignoresMouseEvents = true
            panel.takesKeys = false
            panel.sharingType = .none
            panel.orderFrontRegardless()
            frost = panel
        } else if !on, let frost {
            frost.orderOut(nil)
            self.frost = nil
        }
    }
}
