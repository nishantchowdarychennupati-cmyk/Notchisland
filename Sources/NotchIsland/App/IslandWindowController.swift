import AppKit
import Combine
import SwiftUI

/// Borderless, transparent panel that sits over the notch and never steals focus.
/// (Typing happens in the app's Teleprompter editor window; the island only displays.)
final class IslandPanel: NSPanel {
    /// Grown modules are drawn with more pixels first, so their text stays as sharp as any other.
    static var sharpness: CGFloat = 1
    override var backingScaleFactor: CGFloat { super.backingScaleFactor * Self.sharpness }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    static func make(size: NSSize) -> IslandPanel {
        let panel = IslandPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.isMovable = false
        panel.stays()
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        // The island keeps answering while a file dialog is open.
        panel.worksWhenModal = true
        // Another app is nearly always the active one.
        panel.allowsToolTipsWhenApplicationIsInactive = true
        // The island is dark in light mode, too, and so are the menus that come out of it.
        panel.appearance = NSAppearance(named: .darkAqua)
        return panel
    }
}

extension NSWindow {
    /// For what floats above everything and isn't a window to you: it's there whichever app you're in, and stays when NotchIsland
    /// is hidden with ⌘H, or by "Hide Others" in another app.
    func stays() {
        hidesOnDeactivate = false
        canHide = false
    }
}

/// Lets buttons respond to the first click even though the panel is never key. For every window that floats above others.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    private let steady = SteadyScrolling()
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        steady.window = window
    }
}

/// Positions the island and decides when it opens and closes.
///
/// Battery: instead of polling the cursor, this reacts to mouse events (global + local monitors),
/// so it does no work at all while the mouse isn't moving.
final class IslandWindowController {
    let model: IslandModel
    private let prefs = Preferences.shared
    private let panel: IslandPanel
    /// Copies of the closed island on the other displays ("Every Display"). The real one moves to whichever
    /// display you reach for the notch on.
    private var satellites: [CGDirectDisplayID: IslandPanel] = [:]
    private var activeDisplay: CGDirectDisplayID?
    private var monitors: [Any] = []
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var dragCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    /// The real state of the left mouse button. (Tracking down/up events isn't reliable: when a drag
    /// ends in another app, the island often never sees the mouse-up and would stay open.)
    private var isButtonDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }
    private var isDragging = false
    /// The icon you're resting on with a file in hand.
    private var springTab: IslandTab?
    private var springWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private lazy var snapOverlay = SnapOverlay(snapper: model.snapper)

    // Trackpad swipes
    private var scrollX: CGFloat = 0
    private var scrollY: CGFloat = 0
    private var gestureConsumed = false
    private var scrollingTabs = false
    /// The teleprompter's script is what moves.
    private var scrollingScript = false
    /// Settles the slider if a swipe ends without a momentum glide following it.
    private var pendingSettle: DispatchWorkItem?

    // Mouse
    /// A press on the closed island that may become a pull or a sideways drag.
    private struct Grab {
        enum Axis { case down, sideways }
        let start: NSPoint
        var axis: Axis?
        var done = false
    }
    private var grab: Grab?
    private var holdWork: DispatchWorkItem?
    private var lastTabStep = Date.distantPast
    /// How far a smooth wheel has turned towards its next click.
    private var wheelTravel: CGFloat = 0
    private var lastWheel: TimeInterval = 0
    private var pace = PointerPace()

    /// Fixed canvas; the island grows inside it. Transparent areas pass clicks through.
    private static let panelSize = NSSize(width: 1800, height: 620)

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel.make(size: Self.panelSize)
        let host = IslandHostingView(rootView: IslandView(model: model, prefs: prefs))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.panelSize)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        // (Hidden for this app, or not over full screen: then ⌘Q quits as ever, as nothing could say why it doesn't.)
        model.quitKey.canBeSeen = { [weak self] in
            guard let self else { return false }
            return prefs.islandEnabled && !appHidden && panel.isVisible && panel.isOnActiveSpace
        }
        applyCollectionBehavior()
        reposition()
        prefs.$pillWidth.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.reposition() }.store(in: &cancellables)
        // (While it's closed, or when you've let go: never in the middle of a movement.)
        Publishers.Merge5(prefs.$expandedWidth.map { _ in () }, prefs.$contentHeight.map { _ in () }, prefs.$mirrorSize.map { _ in () }, prefs.$contentZoom.map { _ in () }, model.$isOpen.filter { !$0 }.map { _ in () })
            .debounce(for: .milliseconds(450), scheduler: DispatchQueue.main).sink { [weak self] in self?.sharpen() }.store(in: &cancellables)

        prefs.$displayChoice.map { _ in () }
            .merge(with: prefs.$floatingPill.map { _ in () })
            .dropFirst(2)
            .sink { [weak self] _ in DispatchQueue.main.async { self?.reposition() } }
            .store(in: &cancellables)
        // Show or hide the whole island.
        prefs.$islandEnabled
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] enabled in DispatchQueue.main.async { self?.setIslandVisible(enabled) } }
            .store(in: &cancellables)
        prefs.$hideFromCapture
            .sink { [weak self] hide in
                // .none keeps the island out of screenshots, recordings and screen sharing.
                DispatchQueue.main.async {
                    guard let self else { return }
                    for panel in [self.panel] + Array(self.satellites.values) { panel.sharingType = hide ? .none : .readOnly }
                }
            }
            .store(in: &cancellables)
        // Autofade: step out of the way while chosen apps are in front (presentations, games…).
        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .map { _ in () }
            .merge(with: prefs.$autoHideApps.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.updateAppHidden() }
            .store(in: &cancellables)
        prefs.$showInFullScreen
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.applyCollectionBehavior() } }
            .store(in: &cancellables)
        // When the teleprompter stops, close the island if the cursor already left.
        model.teleprompter.$isPlaying
            .dropFirst()
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // The same once it has answered you, or stopped following your voice.
        model.assistant.$phase.map { $0 == .idle }
            .merge(with: model.pacer.$isListening.map { !$0 })
            .dropFirst(2)
            .filter { $0 }
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // When the island changes size under a still cursor, re-check hover state.
        model.$isOpen
            .dropFirst()
            .debounce(for: .milliseconds(450), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // Closed while the pointer is still on the notch (a swipe up, a click on the pin): stay closed until
        // the pointer has left, instead of springing open again at the next twitch of the mouse.
        model.$isOpen
            .dropFirst()
            .removeDuplicates()
            .filter { !$0 }
            .sink { [weak self] _ in
                guard let self else { return }
                self.waitForExit = self.notchRect().insetBy(dx: -30, dy: -20).contains(NSEvent.mouseLocation)
            }
            .store(in: &cancellables)
        // An alert came or went under a resting pointer: without looking again, its buttons can't be pressed until the
        // mouse moves, and once it has gone the empty space where it was swallows the next click.
        model.$peek
            .map { $0?.key }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // Switching to a narrower/wider tab changes the island's size too.
        model.$page
            .dropFirst()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // Unpinned with the pointer elsewhere: close.
        model.$isPinned
            .dropFirst()
            .removeDuplicates()
            .filter { !$0 }
            .sink { [weak self] _ in DispatchQueue.main.async { self?.evaluate() } }
            .store(in: &cancellables)
    }

    private var appHidden = false
    /// Don't open on hover until the pointer has left the notch once.
    private var waitForExit = false

    private func updateAppHidden() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        let hide = !front.isEmpty && prefs.autoHideApps.contains(front)
        guard hide != appHidden else { return }
        appHidden = hide
        if hide {
            model.close()
            panel.ignoresMouseEvents = true
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.3
            for panel in [panel] + Array(satellites.values) { panel.animator().alphaValue = hide ? 0 : 1 }
        }
        if !hide { evaluate() }
    }

    private func setIslandVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
            satellites.values.forEach { $0.orderFrontRegardless() }
        } else {
            model.close()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
            satellites.values.forEach { $0.orderOut(nil) }
        }
    }

    func show() {
        if prefs.islandEnabled { panel.orderFrontRegardless() }
        // flagsChanged lets the pass-through key take effect without moving the mouse (where macOS delivers it).
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .flagsChanged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handle(event)
        }) {
            monitors.append(global)
        }
        // Scroll and button events only reach us while the cursor is over the island, so this costs nothing elsewhere.
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask.union([.scrollWheel, .otherMouseDown]), handler: { [weak self] event in
            guard let self else { return event }
            let ours = event.window === self.panel
            switch event.type {
            case .scrollWheel:
                guard ours else { return event }
                // A trackpad or Magic Mouse says when a gesture begins and ends. Other mice don't, even those that
                // scroll smoothly.
                if !event.hasPreciseScrollingDeltas || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
                    if self.handleWheel(event) { return nil }
                    return self.mouseWheelSideways(event) ?? event
                }
                return self.handleScroll(event) ? nil : event
            case .otherMouseDown:
                return ours && self.handleButton(event.buttonNumber) ? nil : event
            case .leftMouseDown where ours: self.beginGrab()
            case .leftMouseDragged where self.grab != nil: self.moveGrab()
            case .leftMouseUp:
                self.holdWork?.cancel()
                if self.grab != nil { self.endGrab() }
            default: break
            }
            self.handle(event)
            return event
        }) {
            monitors.append(local)
        }
    }

    private func applyCollectionBehavior() {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if prefs.showInFullScreen { behavior.insert(.fullScreenAuxiliary) }
        for panel in [panel] + Array(satellites.values) { panel.collectionBehavior = behavior }
    }

    // MARK: - Displays

    private var targetScreen: NSScreen? {
        let builtIn = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        switch prefs.displayChoice {
        case .builtIn: return builtIn
        case .main: return NSScreen.screens.first ?? NSScreen.main
        case .active: return Self.screenWithPointer ?? NSScreen.main
        case .all: return NSScreen.screens.first { $0.displayID == activeDisplay } ?? builtIn
        }
    }

    private static var screenWithPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    /// Frame of the screen the island is on, to notice when the pointer moves to another display.
    private var currentScreenFrame = NSRect.zero

    /// Size of the camera housing, or of the pill that stands in for it on other screens.
    static func notch(of screen: NSScreen) -> (size: CGSize, isReal: Bool) {
        let inset = screen.safeAreaInsets.top
        if inset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return (CGSize(width: screen.frame.width - left.width - right.width, height: inset), true)
        }
        // For trying it out on a screen without one: defaults write local.notchisland.app pretendNotch 190x34
        if let pretend = pretendNotch { return (pretend, true) }
        let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        return (CGSize(width: Preferences.shared.pillWidth, height: inset > 0 ? inset : min(bar, 40)), inset > 0)
    }

    private static let pretendNotch: CGSize? = UserDefaults.standard.string(forKey: "pretendNotch").flatMap { words in
        let parts = words.split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 && (80...400).contains(parts[0]) && (20...60).contains(parts[1]) ? CGSize(width: parts[0], height: parts[1]) : nil
    }

    private static func frame(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.midX - panelSize.width / 2, y: screen.frame.maxY - panelSize.height,
               width: panelSize.width, height: panelSize.height)
    }

    private func sharpen() {
        guard UserDefaults.standard.object(forKey: "noSharpen") == nil else { return }
        // (By the size you've chosen, not by module: drawing everything anew while you change tabs is what made that stutter.)
        let zoom = model.usualZoom, wanted: CGFloat = zoom > 1.9 ? 2 : zoom > 1.2 ? 1.5 : 1
        guard wanted != IslandPanel.sharpness else { return }
        IslandPanel.sharpness = wanted
        func tell(_ view: NSView) { view.viewDidChangeBackingProperties(); view.subviews.forEach(tell) }
        panel.contentView.map(tell)
        NotificationCenter.default.post(name: NSWindow.didChangeBackingPropertiesNotification, object: panel)
    }

    /// Places the panel at the top-centre of the chosen display and measures its notch.
    func reposition() {
        guard let screen = targetScreen else { return }
        currentScreenFrame = screen.frame
        model.display = screen.displayID
        if prefs.displayChoice == .all { activeDisplay = screen.displayID }
        updateSatellites(except: screen)

        // (Only what changed: this runs every time you switch Spaces, and each change redraws the island.)
        let notch = Self.notch(of: screen)
        if model.hasNotch != notch.isReal { model.hasNotch = notch.isReal }
        if model.notchSize != notch.size { model.notchSize = notch.size }
        // Leave a margin at the screen edges for the island's shadow and corners.
        let widest = min(screen.frame.width - 60, Self.panelSize.width - 60)
        if model.maxOpenWidth != widest { model.maxOpenWidth = widest }

        let frame = Self.frame(on: screen)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // macOS sometimes drops floating panels after sleep or a display change; bring it back.
        if prefs.islandEnabled && !panel.isVisible { panel.orderFrontRegardless() }
    }

    private func updateSatellites(except active: NSScreen) {
        let wanted = prefs.displayChoice == .all ? NSScreen.screens.filter { $0.displayID != active.displayID } : []
        let ids = Set(wanted.map(\.displayID))
        for (id, panel) in satellites where !ids.contains(id) {
            panel.orderOut(nil)
            satellites[id] = nil
        }
        for screen in wanted {
            let notch = Self.notch(of: screen)
            let view = SatelliteIsland(model: model, prefs: prefs, notch: notch.size, hasNotch: notch.isReal)
            if let panel = satellites[screen.displayID] {
                (panel.contentView as? NSHostingView<SatelliteIsland>)?.rootView = view
                panel.setFrame(Self.frame(on: screen), display: true)
            } else {
                let panel = IslandPanel.make(size: Self.panelSize)
                panel.contentView = NSHostingView(rootView: view)
                panel.collectionBehavior = self.panel.collectionBehavior
                panel.sharingType = self.panel.sharingType
                panel.setFrame(Self.frame(on: screen), display: true)
                satellites[screen.displayID] = panel
                if prefs.islandEnabled && !appHidden { panel.orderFrontRegardless() }
            }
        }
    }

    /// "Display with the pointer" follows at once; with an island on every display, the real one goes to the
    /// display whose notch you reach for.
    private func followPointer(_ mouse: NSPoint) {
        guard prefs.displayChoice == .active || prefs.displayChoice == .all, !model.isOpen,
              let screen = Self.screenWithPointer, screen.frame != currentScreenFrame else { return }
        if prefs.displayChoice == .all {
            guard mouse.y > screen.frame.maxY - 160, abs(mouse.x - screen.frame.midX) < 420 else { return }
            activeDisplay = screen.displayID
        }
        reposition()
    }

    // MARK: - Mouse handling

    /// The video effects belong to Control Centre, like everything that drops down from the right of the menu bar.
    private static func isControlCentre(at point: NSPoint) -> Bool {
        let place = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - point.y)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { window in
            guard let box = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }), box.contains(place), let owner = window[kCGWindowOwnerPID as String] as? pid_t else { return false }
            return NSRunningApplication(processIdentifier: owner)?.bundleIdentifier == "com.apple.controlcenter"
        }
    }

    private func handle(_ event: NSEvent) {
        // Caps Lock arrives as a modifier change (or is noticed on the next mouse move).
        model.checkCapsLock()
        switch event.type {
        case .leftMouseDown where prefs.snapEnabled:
            model.snapper.mouseDown(at: NSEvent.mouseLocation)
            fallthrough
        case .leftMouseDown:
            // Opened with a shortcut: a click anywhere else dismisses it.
            if model.keyboardHold && !model.isPinned && !islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) {
                model.close()
            }
            // Clicks in the effects window keep the island; one anywhere else means you're done with it.
            if model.effectsHold != .off, !Self.isControlCentre(at: NSEvent.mouseLocation) { model.effectsHold = .off }
            isDragging = false
            // Whatever was being dragged out has landed by now. (Nobody says so when it lands in another app, and
            // with this left on, the next files you dragged in were taken for your own and ignored.)
            dragIsOver()
            dragCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            if !model.isOpen, !panel.ignoresMouseEvents, islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) {
                model.isPressed = true
            }
        case .leftMouseUp:
            if model.isPressed { model.isPressed = false }
            if isDragging { model.basket.dragEnded() }
            isDragging = false
            if model.apps.carried != nil { model.apps.carried = nil }
            if model.snapper.isShowing { model.snapper.mouseUp() }
        case .leftMouseDragged:
            if NSPasteboard(name: .drag).changeCount != dragCountAtMouseDown { isDragging = true }
            if isDragging && !FileDrag.outgoing && prefs.basketEnabled {
                model.basket.dragMoved(to: NSEvent.mouseLocation)
            }
            if prefs.snapEnabled && !isDragging, let screen = Self.screenWithPointer {
                model.snapper.mouseDragged(to: NSEvent.mouseLocation, screen: screen)
            }
        case .mouseMoved:
            pace.move(to: NSEvent.mouseLocation, at: event.timestamp)
        default:
            break
        }
        evaluate()
    }

    // MARK: Press and drag

    /// The closed island can be pulled with the mouse just like with two fingers: down to open it, sideways
    /// to skip a song or bring up the next activity.
    private func beginGrab() {
        model.wasDragged = false
        grab = nil
        holdWork?.cancel()
        let start = NSEvent.mouseLocation
        let onClosedIsland = !model.isOpen && model.card == nil && islandRect(expandedForDrag: false).contains(start)
        if prefs.assistantEnabled && prefs.holdToSpeak && (onClosedIsland || notchRect().contains(start)) {
            // Pressed and held still, like the side button on an iPhone: it listens. (On the notch itself this
            // works with the island open too, since it opens as soon as you point at it.)
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isButtonDown, !self.model.wasDragged, !self.model.assistant.isBusy,
                      hypot(NSEvent.mouseLocation.x - start.x, NSEvent.mouseLocation.y - start.y) < 5 else { return }
                self.model.wasDragged = true
                self.model.isPressed = false
                self.grab = nil
                self.model.assistant.listen()
            }
            holdWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: work)
        }
        guard prefs.mouseDrag, onClosedIsland else { return }
        grab = Grab(start: start)
    }

    private func moveGrab() {
        guard var g = grab, !g.done else { return }
        let mouse = NSEvent.mouseLocation
        let down = g.start.y - mouse.y, across = mouse.x - g.start.x
        if g.axis == nil {
            guard max(abs(down), abs(across)) > 4 else { return }
            let canSkip = canStepSideways
            g.axis = abs(across) > abs(down) && canSkip ? .sideways : .down
            model.wasDragged = true
            if model.isPressed { model.isPressed = false }
        }
        switch g.axis {
        case .down:
            let pull = max(down, 0) / 64
            if pull >= 1 {
                g.done = true
                model.open()
            } else {
                setPull(pull)
            }
        case .sideways:
            if stepSideways(across, reach: 58) { g.done = true }
        case nil:
            break
        }
        grab = g
    }

    private func endGrab() {
        holdWork?.cancel()
        grab = nil
        if model.pull != 0 && !model.isOpen { model.pull = 0 }
        if model.lean != 0 { model.lean = 0 }
    }

    /// Whether going sideways on the closed island does anything right now.
    private var canStepSideways: Bool {
        model.activities.count > 1 || (prefs.swipeTrack && model.compact == .media)
    }

    /// Leans the closed island the way you're going, and skips once you've gone far enough. True when it did.
    private func stepSideways(_ distance: CGFloat, reach: CGFloat) -> Bool {
        guard abs(distance) >= reach else {
            // Resists more the further it goes.
            let share = distance / reach
            let lean = share * (1.35 - 0.35 * abs(share))
            if abs(lean - model.lean) > 0.015 { model.lean = max(-1, min(1, lean)) }
            return false
        }
        let flip = prefs.swipeReversed ? -1 : 1
        let forward = (distance < 0 ? 1 : -1) * flip > 0
        if model.activities.count > 1 {
            model.cycleActivity(by: forward ? 1 : -1)
        } else {
            forward ? model.media.nextTrack() : model.media.previousTrack()
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        }
        model.lean = 0
        return true
    }

    // MARK: Wheel and buttons

    /// A regular mouse wheel turns what's under the pointer: tabs over the top row, the volume over the
    /// player, the song over its progress bar, minutes on the timer's dial… Lists keep scrolling.
    /// Returns false when it should just scroll.
    private func handleWheel(_ event: NSEvent) -> Bool {
        guard prefs.mouseWheel else { return false }
        // What your finger does, whatever "natural scrolling" is set to: positive is rolling away from you.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? -1 : 1
        let up = event.scrollingDeltaY * sign, across = event.scrollingDeltaX * sign
        guard up != 0 || across != 0 else { return false }
        let sideways = abs(across) > abs(up)
        // One click of the wheel is one step; spinning it goes faster. (Zero while a smooth wheel is still on its
        // way to the next one.)
        let clicks = wheelClicks(sideways ? across : up, event)

        guard model.isOpen else {
            // Rolling towards you pulls the island down.
            if clicks < 0, !sideways, prefs.scrollToOpen { model.open() }
            return true
        }

        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        let overHeader = point.y <= model.notchSize.height + 4
        // Shift (or a tilting wheel) goes sideways: tabs, unless there's a row to scroll.
        if sideways || overHeader {
            if sideways && !overHeader && tabScrollsSideways { return false }
            if clicks != 0 { stepTab(clicks < 0 ? 1 : -1) }
            return true
        }
        // The words of the song scroll like any other text.
        if model.tab == .home && model.isShowingAllLyrics { return false }
        if model.tab == .teleprompter, !sideways {
            if event.hasPreciseScrollingDeltas { model.teleprompter.nudge(by: -event.scrollingDeltaY) } else { model.teleprompter.roll(by: -event.scrollingDeltaY * 14) }
            return true
        }
        if let turn = model.wheelTargets.action(at: point) {
            if clicks != 0 { turn(Double(clicks)) }
            return true
        }
        return false
    }

    /// Turns a movement of the wheel into clicks. Mice with smooth scrolling send many small movements instead
    /// of clicks, so those are added up.
    private func wheelClicks(_ amount: CGFloat, _ event: NSEvent) -> Int {
        guard event.hasPreciseScrollingDeltas else { return Int(amount > 0 ? 1 : -1) * Int(max(1, min(abs(amount).rounded(), 4))) }
        if event.timestamp - lastWheel > 0.35 || wheelTravel * amount < 0 { wheelTravel = 0 }
        lastWheel = event.timestamp
        wheelTravel += amount
        let clicks = Int(wheelTravel / 16)
        wheelTravel -= CGFloat(clicks) * 16
        return max(-4, min(4, clicks))
    }

    /// One tab per click, however fast the wheel spins.
    private func stepTab(_ offset: Int) {
        guard Date().timeIntervalSince(lastTabStep) > 0.07 else { return }
        lastTabStep = Date()
        model.switchTab(by: offset)
    }

    private var tabScrollsSideways: Bool {
        model.tab == .clipboard || (model.tab == .shelf && !model.shelf.items.isEmpty) || (model.tab == .capture && !model.captures.items.isEmpty)
            || (model.tab == .apps && model.apps.page != .favourites)
    }

    /// Middle click plays or pauses. The side buttons go back and forth: songs on the closed island, tabs on the open one.
    private func handleButton(_ number: Int) -> Bool {
        guard prefs.mouseButtons else { return false }
        switch number {
        case 2:
            guard model.media.current != nil else { return false }
            model.media.playPause()
        case 3, 4:
            let forward = number == 4
            if model.isOpen {
                model.switchTab(by: forward ? 1 : -1)
            } else {
                guard model.media.current != nil else { return false }
                forward ? model.media.nextTrack() : model.media.previousTrack()
            }
        default:
            return false
        }
        if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        return true
    }

    // MARK: - Trackpad gestures

    /// Two-finger swipes: left/right switches tabs, down opens the island, up closes it.
    ///
    /// In continuous mode the tabs behave like a slider: they keep advancing as the fingers travel
    /// (one tab per "step"), and the flick's momentum carries on through more tabs.
    /// Returns true when the event was used and shouldn't reach the content.
    private func handleScroll(_ event: NSEvent) -> Bool {
        let continuous = prefs.swipeStyle == .continuous
        let isMomentum = !event.momentumPhase.isEmpty

        if isMomentum {
            // Let go of, the script rolls on like any other text.
            if scrollingScript, model.isOpen, model.tab == .teleprompter {
                model.teleprompter.nudge(by: -event.scrollingDeltaY)
                return true
            }
            // Momentum only matters for a continuous tab swipe that is already under way.
            guard scrollingTabs && continuous && prefs.swipeMomentum && model.isOpen else {
                return gestureConsumed || scrollingTabs
            }
            pendingSettle?.cancel()
            pendingSettle = nil
            if event.momentumPhase == .ended || event.momentumPhase == .cancelled {
                finishSwipe()
                return true
            }
        } else {
            if event.phase == .began || event.phase == .mayBegin {
                if pendingSettle != nil { finishSwipe() }
                scrollX = 0
                scrollY = 0
                gestureConsumed = false
                scrollingTabs = false
                scrollingScript = false
            }
            if event.phase == .ended || event.phase == .cancelled {
                let consumed = gestureConsumed || scrollingTabs || model.pull != 0 || model.lean != 0
                // Let go before it gave way: spring back.
                if model.pull != 0 { model.pull = 0 }
                if model.lean != 0 { model.lean = 0 }
                scrollY = 0
                // Keep the swipe alive for momentum; otherwise settle now. A slow lift produces no
                // momentum at all, so settle shortly afterwards if none arrives.
                if scrollingTabs && continuous && prefs.swipeMomentum {
                    pendingSettle?.cancel()
                    let work = DispatchWorkItem { [weak self] in self?.finishSwipe() }
                    pendingSettle = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
                } else {
                    finishSwipe()
                }
                return consumed
            }
            if gestureConsumed { return true }
        }

        // Finger movement, independent of the natural-scrolling setting (right and down are positive).
        let inverted = event.isDirectionInvertedFromDevice
        let fingerX = inverted ? event.scrollingDeltaX : -event.scrollingDeltaX
        let fingerY = inverted ? event.scrollingDeltaY : -event.scrollingDeltaY
        scrollX += fingerX
        scrollY += fingerY

        let horizontal = abs(scrollX) > abs(scrollY) * 1.3
        let vertical = abs(scrollY) > abs(scrollX) * 1.3
        let mouse = NSEvent.mouseLocation
        let overHeader = mouse.y >= panel.frame.maxY - model.notchSize.height - 4
        let sensitivity = CGFloat(max(prefs.swipeSensitivity, 0.25))
        let flip: Int = prefs.swipeReversed ? -1 : 1

        if model.isOpen && prefs.swipeTabs && (horizontal || scrollingTabs) && model.pull == 0 {
            // Tabs whose content scrolls sideways keep their own scrolling unless you swipe on the header.
            if !scrollingTabs && tabScrollsSideways && !overHeader { return false }

            if continuous {
                scrollingTabs = true
                let step = 34 / sensitivity
                while abs(scrollX) >= step {
                    let offset = (scrollX < 0 ? 1 : -1) * flip
                    if model.switchTab(by: offset) {
                        scrollX += scrollX < 0 ? step : -step
                    } else {
                        // The first or the last one: it stays pulled until your fingers come back.
                        scrollX = scrollX < 0 ? -step : step
                        break
                    }
                }
                let pulled = Double(max(-1, min(1, -scrollX / step))) * Double(flip)
                // (Beyond the ends it only gives a little, like everything elastic.)
                let progress = model.neighbour(pulled < 0 ? -1 : 1) != nil ? pulled : pulled * 0.2
                if abs(progress - model.swipeProgress) > 0.04 { model.swipeProgress = progress }
                return true
            }

            let threshold = 45 / sensitivity
            guard abs(scrollX) > threshold else { return true }
            model.switchTab(by: (scrollX < 0 ? 1 : -1) * flip)
            gestureConsumed = true
            return true
        }

        // Two-finger scroll over the teleprompter moves through the script. (The way you've set scrolling up, as everywhere else.)
        if model.isOpen && model.tab == .teleprompter && !overHeader && !scrollingTabs && abs(fingerY) >= abs(fingerX) {
            scrollingScript = true
            model.teleprompter.nudge(by: -event.scrollingDeltaY)
            return true
        }

        // An alert goes up and away with a flick, like a notification on the iPhone.
        if !model.isOpen && model.card != nil && (vertical || model.pull != 0) && (scrollY < 0 || model.pull < 0) {
            let pull = max(-scrollY, 0) * sensitivity / 38
            if pull >= 1 {
                model.pull = 0
                model.flickAway()
                gestureConsumed = true
            } else {
                setPull(-pull)
            }
            return true
        }

        // Closed island: sideways skips a song, or brings the next activity to the front.
        if !model.isOpen && model.card == nil && canStepSideways && model.pull == 0 && (horizontal || model.lean != 0) {
            if stepSideways(scrollX, reach: 52 / sensitivity) { gestureConsumed = true }
            return true
        }

        // The island gives as you pull it down (or push it up), and opens or closes once it's pulled far enough.
        if prefs.scrollToOpen && !scrollingTabs && (vertical || model.pull != 0) {
            let reach = 52 / sensitivity
            if !model.isOpen && (scrollY > 0 || model.pull > 0) {
                let pull = max(scrollY, 0) / reach
                if pull >= 1 {
                    model.open()
                    gestureConsumed = true
                } else {
                    setPull(pull)
                }
                return true
            }
            if model.isOpen && (scrollY < 0 || model.pull < 0) && (overHeader || !contentScrollsVertically) {
                let pull = max(-scrollY, 0) / reach
                if pull >= 1 {
                    model.close()
                    gestureConsumed = true
                } else {
                    setPull(-pull)
                }
                return true
            }
        }
        return false
    }

    private func setPull(_ value: CGFloat) {
        // Resists a little more the further it goes, like everything elastic on the Mac.
        let share = min(max(value, -1), 1)
        let eased = share < 0 ? -(1 - pow(1 + share, 1.6)) : 1 - pow(1 - share, 1.6)
        if abs(eased - model.pull) > 0.01 || (eased == 0 && model.pull != 0) { model.pull = eased }
    }

    /// Tabs with a list that scrolls up and down keep that; everywhere else a swipe up closes the island.
    private var contentScrollsVertically: Bool {
        switch model.tab {
        case .home:
            if model.isShowingAllLyrics { return true }
            if prefs.showLyrics, case .plain = model.lyrics.state { return true }
            return false
        case .timer, .shelf, .clipboard, .mirror, .capture, .dashboard, .controls, .apps: return false
        default: return true
        }
    }

    /// Over modules whose lists run sideways (Clipboard, File Shelf, Capture's recent strip) a mouse wheel
    /// scrolls them along — as Shift does elsewhere.
    private func mouseWheelSideways(_ event: NSEvent) -> NSEvent? {
        guard model.isOpen, tabScrollsSideways, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
              NSEvent.mouseLocation.y < panel.frame.maxY - model.notchSize.height - 4,
              let cg = event.cgEvent?.copy() else { return nil }
        let lines = cg.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: lines)
        cg.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        let points = cg.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: points)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        let fixed = cg.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixed)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        return NSEvent(cgEvent: cg)
    }

    /// Ends a swipe and snaps the slider onto an icon: if it was dragged more than halfway
    /// towards the next tab, it moves there; otherwise it springs back.
    private func finishSwipe() {
        pendingSettle?.cancel()
        pendingSettle = nil
        let progress = model.swipeProgress
        scrollX = 0
        scrollingTabs = false
        if abs(progress) >= 0.5 {
            model.switchTab(by: progress > 0 ? 1 : -1)
        }
        if model.swipeProgress != 0 {
            withAnimation(islandSpring) { model.swipeProgress = 0 }
        }
    }

    // MARK: - Where things are

    private func islandRect(expandedForDrag: Bool) -> NSRect {
        let size = model.currentSize
        let width = size.width + 2 * model.topRadius
        let frame = panel.frame
        var rect = NSRect(x: frame.midX - width / 2, y: frame.maxY - size.height, width: width, height: size.height)
            .insetBy(dx: -6, dy: -6)
        if expandedForDrag { rect = rect.insetBy(dx: -60, dy: -30) }
        return rect
    }

    /// The physical notch (plus a small margin). Nothing in the menu bar lives here.
    private func notchRect() -> NSRect {
        let frame = panel.frame
        let w = model.notchSize.width + 8
        return NSRect(x: frame.midX - w / 2, y: frame.maxY - model.notchSize.height - 2,
                      width: w, height: model.notchSize.height + 4)
    }

    /// The menu bar strip covered by a live activity beside the notch.
    private func activityZone() -> NSRect {
        let frame = panel.frame
        let w = model.notchSize.width + 2 * model.fullCompactSide + 24
        return NSRect(x: frame.midX - w / 2, y: frame.maxY - model.notchSize.height - 4,
                      width: w, height: model.notchSize.height + 6)
    }

    /// Where hovering opens the closed island.
    private func hoverZoneContains(_ point: NSPoint) -> Bool {
        // Nothing to reach for: an empty pill isn't even drawn on screens without a camera housing.
        if !model.isVisible { return false }
        if notchRect().contains(point) { return true }
        // An alert card is there to be read and pressed, so passing over it doesn't open the island.
        if model.card != nil { return false }
        return !prefs.effectiveOpenFromNotchOnly && !model.yieldsToMenuBar && islandRect(expandedForDrag: false).contains(point)
    }

    /// "Rubber band": 0…1 as the pointer comes within ~70 pt of the closed notch.
    private func updateApproach(mouse: NSPoint, inside: Bool) {
        var value: CGFloat = 0, isNear = false
        if !model.isOpen && !inside && !model.yieldsToMenuBar {
            let notch = notchRect()
            let dx = max(notch.minX - mouse.x, 0, mouse.x - notch.maxX)
            let dy = max(notch.minY - mouse.y, 0)
            let distance = (dx * dx + dy * dy).squareRoot()
            isNear = distance < 52 && prefs.openMode == .hover
            if prefs.hoverStretch { value = max(0, 1 - distance / 70) }
        }
        if model.isNear != isNear { model.isNear = isNear }
        if abs(value - model.approach) > 0.08 || (value == 0 && model.approach != 0) {
            model.approach = value
        }
    }

    /// The small bubbles for more live activities, just right of the closed island.
    private func bubblesRect() -> NSRect {
        let count = CGFloat(model.bubbles.count)
        let frame = panel.frame
        let diameter = model.bubbleSize
        let x = frame.midX + (model.currentSize.width + 2 * model.topRadius) / 2 + 6
        return NSRect(x: x - 3, y: frame.maxY - model.floatGap - diameter - 3, width: count * (diameter + 6), height: diameter + model.floatGap + 6)
    }

    private func setYield(_ yield: Bool) {
        if model.yieldsToMenuBar != yield { model.yieldsToMenuBar = yield }
    }

    private var teleprompterHoldsOpen: Bool {
        prefs.tpKeepOpen && model.tab == .teleprompter && (model.teleprompter.isActive || model.pacer.isListening)
    }

    /// Reasons to stay open with the pointer elsewhere.
    private var isHeldOpen: Bool {
        teleprompterHoldsOpen || model.effectsHold != .off || model.keyboardHold || model.isPinned || model.assistant.isBusy
            // A menu is open: the pointer is on its way to one of the lines.
            || RunLoop.main.currentMode == .eventTracking
    }

    /// The island is closed and at rest and the pointer is nowhere near it. This is the case for nearly every
    /// mouse movement, so it's decided first and costs next to nothing.
    private func nothingToDo(at mouse: NSPoint) -> Bool {
        guard !model.isOpen, !isDragging, !model.isPressed, !model.isHovering, !model.isNear, model.approach == 0, !model.yieldsToMenuBar,
              !waitForExit, !model.isFileDragActive, openWork == nil, closeWork == nil, panel.ignoresMouseEvents,
              !model.snapper.isShowing,
              prefs.displayChoice == .builtIn || prefs.displayChoice == .main || NSMouseInRect(mouse, currentScreenFrame, false)
        else { return false }
        let frame = panel.frame
        return mouse.y < frame.maxY - 150 || abs(mouse.x - frame.midX) > model.notchSize.width / 2 + 330
    }

    // MARK: - Open or close?

    private func evaluate() {
        guard prefs.islandEnabled, !appHidden else { return }
        let mouse = NSEvent.mouseLocation
        if nothingToDo(at: mouse) {
            snapOverlay.hideIfNeeded()
            return
        }
        if model.isPressed && !isButtonDown { model.isPressed = false }
        if grab != nil && !isButtonDown { endGrab() }
        if isDragging && !isButtonDown {
            model.basket.dragEnded()
            isDragging = false
            dragIsOver()
        }
        // Window snap: keep the layout strip in step with the pointer (and finish if the mouse-up was missed).
        if model.snapper.isShowing && !isButtonDown { model.snapper.mouseUp() }
        if model.snapper.isShowing, let screen = Self.screenWithPointer {
            snapOverlay.update(mouse: mouse, screen: screen, notchHeight: model.notchSize.height)
        } else {
            snapOverlay.hideIfNeeded()
        }
        followPointer(mouse)

        // Search stands in front of it, or a part of the screen is being chosen. Afterwards it opens once you've been away from it.
        if model.isBehindSearch || AreaSelector.isChoosing, !isDragging {
            for work in [openWork, closeWork] { work?.cancel() }
            (openWork, closeWork) = (nil, nil)
            waitForExit = true
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            if model.isHovering { model.isHovering = false }
            model.trail.follow(nil)
            setYield(false)
            updateApproach(mouse: mouse, inside: true)
            return
        }

        // Holding the pass-through key: get out of the way completely so menu bar items can be used
        // (including ⌘-dragging them to rearrange).
        if prefs.effectivePassThroughKey.isPressed && !isDragging {
            openWork?.cancel()
            openWork = nil
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            if model.isHovering { model.isHovering = false }
            setYield(prefs.effectiveYieldToMenuBar && activityZone().contains(mouse))
            if model.isOpen && !isHeldOpen && !isButtonDown { model.close() }
            return
        }

        // Files coming in from other apps (not ones being dragged out of the island).
        let draggingToShelf = isDragging && !FileDrag.outgoing && prefs.shelfOpenOnDrag && (prefs.isEnabled(.shelf) || prefs.dropRing)
        let inside: Bool
        var onBubble = false
        if model.isOpen || draggingToShelf {
            setYield(false)
            inside = islandRect(expandedForDrag: draggingToShelf && !model.isOpen).contains(mouse)
        } else {
            let onNotch = notchRect().contains(mouse)
            // (Not while it's being dragged: it would slip out from under the pointer.)
            setYield(prefs.effectiveYieldToMenuBar && !onNotch && grab == nil && activityZone().contains(mouse))
            inside = hoverZoneContains(mouse) || grab != nil
                || (model.card != nil && islandRect(expandedForDrag: false).contains(mouse))
            onBubble = !model.bubbles.isEmpty && bubblesRect().contains(mouse)
        }

        let acceptsMouse = inside || onBubble
        if panel.ignoresMouseEvents == acceptsMouse { panel.ignoresMouseEvents = !acceptsMouse }
        let fileDrag = draggingToShelf && inside
        if model.isFileDragActive != fileDrag { model.isFileDragActive = fileDrag }
        updateApproach(mouse: mouse, inside: inside)
        // Once the pointer reaches an island opened with a shortcut, it behaves normally again.
        if inside && model.keyboardHold { model.keyboardHold = false }
        // Back from the effects window: from now on it closes as always.
        if model.effectsHold == .waiting, !inside { model.effectsHold = .there } else if model.effectsHold == .there, inside { model.effectsHold = .off }
        let hovering = inside && !model.isOpen
        if model.isHovering != hovering { model.isHovering = hovering }
        // Behind the camera the pointer can't be seen: the black swells where it is.
        let isBehind = hovering && !isDragging && model.hasNotch && prefs.pointerSwell && notchRect().contains(mouse)
        model.trail.follow(isBehind ? (mouse.x - panel.frame.midX).rounded() : nil)
        if waitForExit && !inside && !notchRect().insetBy(dx: -30, dy: -20).contains(mouse) { waitForExit = false }

        spring(at: mouse)

        if inside {
            closeWork?.cancel()
            closeWork = nil
            guard !model.isOpen else { return }
            if draggingToShelf {
                model.open(tab: .shelf)
                return
            }
            guard prefs.openMode == .hover, !waitForExit, !isButtonDown, openWork == nil, hoverZoneContains(mouse) else { return }
            openWhenSettled(after: prefs.hoverDelay, patience: 20)
        } else {
            openWork?.cancel()
            openWork = nil
            // Stay open while a button is held (dragging a file out, scrubbing, etc.),
            // and while the teleprompter is running so you can read without hovering.
            guard model.isOpen, !isButtonDown, closeWork == nil, !isHeldOpen else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.closeWork = nil
                if !self.islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) && !self.isButtonDown && !self.isHeldOpen {
                    self.model.close()
                }
            }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + prefs.closeDelay, execute: work)
        }
    }

    private func dragIsOver() {
        FileDrag.outgoing = false
        if model.apps.carried != nil { model.apps.carried = nil }
    }

    /// Rest on an icon with a file in hand and its page opens, like a folder in Finder. (Only pages that take files.)
    private func spring(at mouse: NSPoint) {
        let row = model.row
        var tab: IslandTab?
        if isDragging, model.isOpen, row.frame.width > 8, panel.frame.maxY - mouse.y <= row.frame.maxY,
           let over = row.tab(at: mouse.x - panel.frame.minX - row.frame.minX, of: model.rowTabs), [.shelf, .convert, .apps].contains(over) { tab = over }
        guard tab != springTab else { return }
        springTab = tab
        springWork?.cancel()
        guard let tab, tab != model.tab, NSPasteboard(name: .drag).canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, springTab == tab, isDragging, model.isOpen else { return }
            model.select(tab)
        }
        springWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
    }

    /// Opens once the pointer has settled on the notch. One that's only passing by, on its way to a menu, gets a few more
    /// moments before the island makes up its mind.
    private func openWhenSettled(after delay: TimeInterval, patience: Int) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.openWork = nil
            guard self.hoverZoneContains(NSEvent.mouseLocation), !self.isButtonDown, !self.waitForExit, !self.model.isOpen,
                  !self.prefs.effectivePassThroughKey.isPressed else { return }
            if self.prefs.hoverIntent, patience > 0, self.pace.isPassing(NSEvent.mouseLocation, at: ProcessInfo.processInfo.systemUptime) {
                self.openWhenSettled(after: 0.045, patience: patience - 1)
            } else {
                self.model.open()
            }
        }
        openWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

/// The closed island as shown on the displays the real one isn't on.
struct SatelliteIsland: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    let notch: CGSize
    let hasNotch: Bool

    var body: some View {
        let floating = !hasNotch && prefs.floatingPill
        let side = model.fullCompactSide
        let flare: CGFloat = floating ? 0 : 6
        let shape = NotchShape(topRadius: flare, bottomRadius: floating ? 40 : 10, gap: floating ? 2 : 0)
        let shown = hasNotch || side > 0 || prefs.noNotchPill
        ZStack(alignment: .top) {
            shape.fill(.black)
            CompactView(model: model, prefs: prefs, notch: notch, side: side)
        }
        .frame(width: notch.width + 2 * side + 2 * flare, height: floating ? notch.height - 2 : notch.height, alignment: .top)
        .clipShape(shape)
        .opacity(shown ? 1 : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fontDesign(prefs.roundedFont ? .rounded : .default)
        .environment(\.colorScheme, .dark)
        .animation(islandSpring, value: side)
        .animation(islandSpring, value: model.compact.key)
        .allowsHitTesting(false)
    }
}
