import AppKit
import Combine
import SwiftUI

/// Borderless, transparent panel that sits over the notch and never steals focus.
/// (Typing happens in the app's Teleprompter editor window; the island only displays.)
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Lets buttons respond to the first click even though the panel is never key.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Positions the island and decides when it opens and closes.
///
/// Battery: instead of polling the cursor, this reacts to mouse events (global + local monitors),
/// so it does no work at all while the mouse isn't moving.
final class IslandWindowController {
    let model: IslandModel
    private let prefs = Preferences.shared
    private let panel: IslandPanel
    private var monitors: [Any] = []
    private var openWork: DispatchWorkItem?
    private var closeWork: DispatchWorkItem?
    private var dragCountAtMouseDown = NSPasteboard(name: .drag).changeCount
    /// The real state of the left mouse button. (Tracking down/up events isn't reliable: when a drag
    /// ends in another app, the island often never sees the mouse-up and would stay open.)
    private var isButtonDown: Bool { NSEvent.pressedMouseButtons & 1 != 0 }
    private var isDragging = false
    private var scrollX: CGFloat = 0
    private var scrollY: CGFloat = 0
    private var gestureConsumed = false
    private var scrollingTabs = false
    /// Settles the slider if a swipe ends without a momentum glide following it.
    private var pendingSettle: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private lazy var snapOverlay = SnapOverlay(snapper: model.snapper)

    /// Fixed canvas; the island grows inside it. Transparent areas pass clicks through.
    private static let panelSize = NSSize(width: 1800, height: 600)

    init(model: IslandModel) {
        self.model = model
        panel = IslandPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        let host = IslandHostingView(rootView: IslandView(model: model, prefs: prefs))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: Self.panelSize)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host

        applyCollectionBehavior()
        reposition()

        prefs.$displayChoice
            .dropFirst()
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
                DispatchQueue.main.async { self?.panel.sharingType = hide ? .none : .readOnly }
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
        // When the island changes size under a still cursor, re-check hover state.
        model.$isOpen
            .dropFirst()
            .debounce(for: .milliseconds(450), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &cancellables)
        // Closed while the pointer is still on the notch (a swipe up, Esc, the shortcut): stay closed until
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
        // Switching to a narrower/wider tab changes the island's size too.
        model.$tab
            .dropFirst()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.evaluate() }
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
            panel.animator().alphaValue = hide ? 0 : 1
        }
        if !hide { evaluate() }
    }

    private func setIslandVisible(_ visible: Bool) {
        if visible {
            panel.orderFrontRegardless()
        } else {
            model.close()
            panel.ignoresMouseEvents = true
            panel.orderOut(nil)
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
        // Scroll events only reach us while the cursor is over the island, so this costs nothing elsewhere.
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask.union(.scrollWheel), handler: { [weak self] event in
            guard let self else { return event }
            if event.type == .scrollWheel {
                if let turned = self.mouseWheelSideways(event) { return turned }
                return self.handleScroll(event) ? nil : event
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
        panel.collectionBehavior = behavior
    }

    private var targetScreen: NSScreen? {
        switch prefs.displayChoice {
        case .builtIn:
            return NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
        case .main:
            return NSScreen.screens.first ?? NSScreen.main
        case .active:
            return Self.screenWithPointer ?? NSScreen.main
        }
    }

    private static var screenWithPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    /// Frame of the screen the island is on, to notice when the pointer moves to another display.
    private var currentScreenFrame = NSRect.zero

    /// Places the panel at the top-centre of the chosen display and measures its notch.
    func reposition() {
        guard let screen = targetScreen else { return }
        currentScreenFrame = screen.frame

        let topInset = screen.safeAreaInsets.top
        // Macs without a notch (and external displays) get a slimmer virtual notch.
        var notchWidth: CGFloat = 180
        if topInset > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = screen.frame.width - left.width - right.width
        }
        let height = topInset > 0 ? topInset : max(screen.frame.maxY - screen.visibleFrame.maxY, 24)

        // (Only what changed: this runs every time you switch Spaces, and each change redraws the island.)
        if model.hasNotch != (topInset > 0) { model.hasNotch = topInset > 0 }
        let notch = CGSize(width: notchWidth, height: height)
        if model.notchSize != notch { model.notchSize = notch }
        // Leave a margin at the screen edges for the island's shadow and corners.
        let widest = min(screen.frame.width - 60, Self.panelSize.width - 60)
        if model.maxOpenWidth != widest { model.maxOpenWidth = widest }

        let size = Self.panelSize
        let frame = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // macOS sometimes drops floating panels after sleep or a display change; bring it back.
        if prefs.islandEnabled && !panel.isVisible { panel.orderFrontRegardless() }
    }

    // MARK: - Mouse handling

    private func handle(_ event: NSEvent) {
        // Caps Lock arrives as a modifier change (or is noticed on the next mouse move).
        model.checkCapsLock()
        switch event.type {
        case .leftMouseDown where prefs.snapEnabled:
            model.snapper.mouseDown(at: NSEvent.mouseLocation)
            fallthrough
        case .leftMouseDown:
            // Opened with the keyboard: a click anywhere else dismisses it.
            if model.keyboardHold && !islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) {
                model.close()
            }
            isDragging = false
            dragCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            if !model.isOpen, !panel.ignoresMouseEvents, islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) {
                model.isPressed = true
            }
        case .leftMouseUp:
            if model.isPressed { model.isPressed = false }
            if isDragging { model.basket.dragEnded() }
            isDragging = false
            if model.snapper.isShowing { model.snapper.mouseUp() }
        case .leftMouseDragged:
            if NSPasteboard(name: .drag).changeCount != dragCountAtMouseDown { isDragging = true }
            if isDragging && !FileDrag.outgoing && prefs.basketEnabled {
                model.basket.dragMoved(to: NSEvent.mouseLocation)
            }
            if prefs.snapEnabled && !isDragging, let screen = Self.screenWithPointer {
                model.snapper.mouseDragged(to: NSEvent.mouseLocation, screen: screen)
            }
        default:
            break
        }
        evaluate()
    }

    // MARK: - Trackpad gestures

    /// Two-finger swipes: left/right switches tabs, down opens the island, up (on the header) closes it.
    ///
    /// In continuous mode the tabs behave like a slider: they keep advancing as the fingers travel
    /// (one tab per "step"), and the flick's momentum carries on through more tabs.
    /// Returns true when the event was used and shouldn't reach the content.
    private func handleScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false } // trackpad / Magic Mouse only
        let continuous = prefs.swipeStyle == .continuous
        let isMomentum = !event.momentumPhase.isEmpty

        if isMomentum {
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
            }
            if event.phase == .ended || event.phase == .cancelled {
                let consumed = gestureConsumed || scrollingTabs || model.pull != 0
                // Let go before it gave way: spring back.
                if model.pull != 0 { model.pull = 0 }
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

        if model.isOpen && prefs.swipeTabs && (horizontal || scrollingTabs) {
            if !scrollingTabs {
                // Tabs whose content scrolls sideways keep their own scrolling unless you swipe on the header.
                let contentScrollsSideways = model.tab == .clipboard || (model.tab == .shelf && !model.shelf.items.isEmpty)
                    || (model.tab == .capture && !model.captures.items.isEmpty)
                if contentScrollsSideways && !overHeader { return false }
            }

            if continuous {
                scrollingTabs = true
                let step = 34 / sensitivity
                while abs(scrollX) >= step {
                    let offset = (scrollX < 0 ? 1 : -1) * flip
                    if model.switchTab(by: offset) {
                        scrollX += scrollX < 0 ? step : -step
                    } else {
                        scrollX = 0 // reached the first/last tab
                        break
                    }
                }
                let progress = Double(max(-1, min(1, -scrollX / step))) * Double(flip)
                if abs(progress - model.swipeProgress) > 0.04 { model.swipeProgress = progress }
                return true
            }

            let threshold = 45 / sensitivity
            guard abs(scrollX) > threshold else { return true }
            model.switchTab(by: (scrollX < 0 ? 1 : -1) * flip)
            gestureConsumed = true
            return true
        }

        // Two-finger scroll over the teleprompter moves through the script.
        if model.isOpen && model.tab == .teleprompter && !overHeader && !scrollingTabs && abs(fingerY) >= abs(fingerX) {
            model.teleprompter.nudge(by: -fingerY)
            return true
        }

        // Closed island showing music: swipe sideways to skip or go back a track.
        if !model.isOpen && horizontal && prefs.swipeTrack && model.compact == .media && model.activities.count <= 1 {
            guard abs(scrollX) > 50 / sensitivity else { return true }
            if (scrollX < 0 ? 1 : -1) * flip > 0 { model.media.nextTrack() } else { model.media.previousTrack() }
            if prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            gestureConsumed = true
            return true
        }

        // Closed island with several live activities: swipe sideways to bring another one to the front.
        if !model.isOpen && horizontal && model.activities.count > 1 {
            guard abs(scrollX) > 40 / sensitivity else { return true }
            model.cycleActivity(by: (scrollX < 0 ? 1 : -1) * flip)
            gestureConsumed = true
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
        let eased = value < 0 ? -(1 - pow(1 + value, 1.6)) : 1 - pow(1 - value, 1.6)
        if abs(eased - model.pull) > 0.01 || (eased == 0 && model.pull != 0) { model.pull = eased }
    }

    /// Tabs with a list that scrolls up and down keep that; everywhere else a swipe up closes the island.
    private var contentScrollsVertically: Bool {
        switch model.tab {
        case .home:
            if prefs.showLyrics, case .plain = model.lyrics.state { return true }
            return false
        case .timer, .shelf, .clipboard, .mirror, .capture, .dashboard: return false
        default: return true
        }
    }

    /// A regular mouse wheel only scrolls up and down. Over modules whose lists run sideways
    /// (Clipboard, File Shelf, Capture's recent strip) turn it into a sideways scroll — as Shift does.
    private func mouseWheelSideways(_ event: NSEvent) -> NSEvent? {
        guard !event.hasPreciseScrollingDeltas, model.isOpen,
              [.clipboard, .shelf, .capture].contains(model.tab),
              abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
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

    private var teleprompterHoldsOpen: Bool {
        prefs.tpKeepOpen && model.tab == .teleprompter && model.teleprompter.isActive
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
        if notchRect().contains(point) { return true }
        // An alert card is there to be read and pressed, so passing over it doesn't open the island.
        if model.card != nil { return false }
        return !prefs.effectiveOpenFromNotchOnly && !model.yieldsToMenuBar && islandRect(expandedForDrag: false).contains(point)
    }

    /// "Rubber band": 0…1 as the pointer comes within ~70 pt of the closed notch.
    private func updateApproach(mouse: NSPoint, inside: Bool) {
        var value: CGFloat = 0
        if prefs.hoverStretch && !model.isOpen && !inside && !model.yieldsToMenuBar {
            let notch = notchRect()
            let dx = max(notch.minX - mouse.x, 0, mouse.x - notch.maxX)
            let dy = max(notch.minY - mouse.y, 0)
            let distance = (dx * dx + dy * dy).squareRoot()
            value = max(0, 1 - distance / 70)
        }
        if abs(value - model.approach) > 0.08 || (value == 0 && model.approach != 0) {
            model.approach = value
        }
    }

    /// The small bubble for a second live activity, just right of the closed island.
    private func bubbleRect() -> NSRect {
        let frame = panel.frame
        let size = model.currentSize
        let diameter = model.notchSize.height
        let x = frame.midX + (size.width + 2 * model.topRadius) / 2 + 6
        return NSRect(x: x - 3, y: frame.maxY - diameter - 3, width: diameter + 6, height: diameter + 6)
    }

    private func setYield(_ yield: Bool) {
        if model.yieldsToMenuBar != yield { model.yieldsToMenuBar = yield }
    }

    /// The island is closed and at rest and the pointer is nowhere near it. This is the case for nearly every
    /// mouse movement, so it's decided first and costs next to nothing.
    private func nothingToDo(at mouse: NSPoint) -> Bool {
        guard !model.isOpen, !isDragging, !model.isPressed, !model.isHovering, model.approach == 0, !model.yieldsToMenuBar,
              !waitForExit, !model.isFileDragActive, openWork == nil, closeWork == nil, panel.ignoresMouseEvents,
              !model.snapper.isShowing, prefs.displayChoice != .active || NSMouseInRect(mouse, currentScreenFrame, false)
        else { return false }
        let frame = panel.frame
        return mouse.y < frame.maxY - 150 || abs(mouse.x - frame.midX) > model.notchSize.width / 2 + 330
    }

    private func evaluate() {
        guard prefs.islandEnabled, !appHidden else { return }
        let mouse = NSEvent.mouseLocation
        if nothingToDo(at: mouse) {
            snapOverlay.hideIfNeeded()
            return
        }
        if model.isPressed && !isButtonDown { model.isPressed = false }
        if isDragging && !isButtonDown {
            model.basket.dragEnded()
            isDragging = false
            FileDrag.outgoing = false
        }
        // Window snap: keep the layout strip in step with the pointer (and finish if the mouse-up was missed).
        if model.snapper.isShowing && !isButtonDown { model.snapper.mouseUp() }
        if let screen = Self.screenWithPointer {
            snapOverlay.update(mouse: mouse, screen: screen, notchHeight: model.notchSize.height)
        }
        // "Display with the pointer": follow the pointer to another screen (only while closed).
        if prefs.displayChoice == .active, !model.isOpen, let screen = Self.screenWithPointer,
           screen.frame != currentScreenFrame {
            reposition()
        }

        // Holding the pass-through key: get out of the way completely so menu bar items can be used
        // (including ⌘-dragging them to rearrange).
        if prefs.effectivePassThroughKey.isPressed && !isDragging {
            openWork?.cancel()
            openWork = nil
            if !panel.ignoresMouseEvents { panel.ignoresMouseEvents = true }
            if model.isHovering { model.isHovering = false }
            setYield(prefs.effectiveYieldToMenuBar && activityZone().contains(mouse))
            if model.isOpen && !teleprompterHoldsOpen && !isButtonDown { model.close() }
            return
        }

        // Files coming in from other apps (not ones being dragged out of the island).
        let draggingToShelf = isDragging && !FileDrag.outgoing && prefs.shelfOpenOnDrag && prefs.isEnabled(.shelf)
        let inside: Bool
        var onBubble = false
        if model.isOpen || draggingToShelf {
            setYield(false)
            inside = islandRect(expandedForDrag: draggingToShelf && !model.isOpen).contains(mouse)
        } else {
            let onNotch = notchRect().contains(mouse)
            setYield(prefs.effectiveYieldToMenuBar && !onNotch && activityZone().contains(mouse))
            inside = hoverZoneContains(mouse) || (model.card != nil && islandRect(expandedForDrag: false).contains(mouse))
            onBubble = model.secondaryActivity != nil && bubbleRect().contains(mouse)
        }

        let acceptsMouse = inside || onBubble
        if panel.ignoresMouseEvents == acceptsMouse { panel.ignoresMouseEvents = !acceptsMouse }
        let fileDrag = draggingToShelf && inside
        if model.isFileDragActive != fileDrag { model.isFileDragActive = fileDrag }
        updateApproach(mouse: mouse, inside: inside)
        // Once the pointer reaches an island opened from the keyboard, it behaves normally again.
        if inside && model.keyboardHold { model.keyboardHold = false }
        let hovering = inside && !model.isOpen
        if model.isHovering != hovering { model.isHovering = hovering }
        if waitForExit && !inside && !notchRect().insetBy(dx: -30, dy: -20).contains(mouse) { waitForExit = false }

        if inside {
            closeWork?.cancel()
            closeWork = nil
            guard !model.isOpen else { return }
            if draggingToShelf {
                model.open(tab: .shelf)
                return
            }
            guard prefs.openMode == .hover, !waitForExit, !isButtonDown, openWork == nil, hoverZoneContains(mouse) else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.openWork = nil
                if self.hoverZoneContains(NSEvent.mouseLocation) && !self.isButtonDown && !self.prefs.effectivePassThroughKey.isPressed {
                    self.model.open()
                }
            }
            openWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + prefs.hoverDelay, execute: work)
        } else {
            openWork?.cancel()
            openWork = nil
            // Stay open while a button is held (dragging a file out, scrubbing, etc.),
            // and while the teleprompter is running so you can read without hovering.
            guard model.isOpen, !isButtonDown, closeWork == nil, !teleprompterHoldsOpen, !model.keyboardHold else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.closeWork = nil
                if !self.islandRect(expandedForDrag: false).contains(NSEvent.mouseLocation) && !self.isButtonDown
                    && !self.teleprompterHoldsOpen && !self.model.keyboardHold {
                    self.model.close()
                }
            }
            closeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + prefs.closeDelay, execute: work)
        }
    }
}
