import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Search, growing out of the notch: apps, files, what you've copied, sums, emoji, settings, and everything you can say to
/// the island. The same line also takes a new event, reminder, to-do or note (the ＋ in Agenda and Notes).
final class SearchPanel: NSObject, NSTextFieldDelegate {
    private unowned let model: IslandModel
    let state = State()
    let index: SearchIndex
    fileprivate let field = NSTextField()
    private var panel: KeyPanel?
    /// Takes the keyboard over when Search closes, and leaves with it.
    private lazy var relay = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var observer: NSObjectProtocol?
    /// What you typed before, the latest last: ↑ in the empty line goes through it. Forgotten when the app quits.
    private var history: [String] = []
    private var place: Int?
    private var shrink: DispatchWorkItem?
    /// You pressed Return before the results were in: the best one is taken as soon as they are.
    private var takesNext = false
    private var cover: DispatchWorkItem?, uncover: DispatchWorkItem?, leave: DispatchWorkItem?, appear: DispatchWorkItem?
    /// It covers the island completely.
    private var isLaid = false
    /// The size of the camera's housing on this screen.
    private var camera = CGSize(width: 200, height: 32)
    private var pointer = NSPoint.zero

    static let width: CGFloat = 640, radius: CGFloat = 30
    /// The window: with space for the shadow, and for the open island when Search takes its place.
    private var room = NSSize(width: 820, height: 620)
    private var watchers: [Any] = []
    private var glance: Timer?

    /// What the words are for: anything, or one thing in particular.
    enum Purpose {
        case anything, event, reminder, todo, note, translation

        var prompt: String {
            switch self {
            case .anything: return "Search or ask"
            case .event: return "Lunch with Sam tomorrow 1pm"
            case .reminder: return "Call mum at six"
            case .todo: return "New to-do"
            case .note: return "Jot something down"
            case .translation: return "What should be translated?"
            }
        }

        var verb: String { self == .translation ? "Translate" : "Add" }

        func intent(_ text: String) -> VoiceIntent {
            switch self {
            case .anything: return Assistant.understand(typed: text)
            case .event: return .event(text)
            case .reminder: return .reminder(text)
            case .todo: return .todo(text)
            case .note, .translation: return .note(text)
            }
        }
    }

    final class State: ObservableObject {
        @Published var isShown = false
        @Published var purpose = Purpose.anything
        @Published var scope = SearchIndex.Scope.all
        /// The app you were in: what Commands is about.
        @Published var front: (name: String, path: String) = ("", "")
        @Published var text = ""
        /// Nothing at all in the line, not even a space.
        @Published var isBlank = true
        @Published var finds: [Find] = []
        @Published var favourites: [Find] = []
        @Published var suggestions: [Find] = []
        @Published var selected = 0
        /// The line was chosen with the keys, and not by pointing at it.
        var isByKeys = false
        @Published var hint: Assistant.Reply?
        /// What the results are for. Nil while they're still being looked for.
        @Published var answered: String?
        /// Height below the line you type on.
        @Published var height: CGFloat = 0
        /// The island as it was when Search came out of it. It goes back to the same place.
        var isHome = false
        /// It took the place of the open island, so it's glass from the start and not black.
        var wasOpen = false
        var rest = CGSize(width: 200, height: 32), restRadius: CGFloat = 10, flare: CGFloat = 6, gap: CGFloat = 0, notch: CGFloat = 32

        var prompt: String { purpose == .anything && scope == .commands ? front.name.isEmpty ? "Do something" : "Do something in \(front.name)" : purpose.prompt }

        enum Page { case start, list, apps, emoji, one }
        var page: Page {
            if purpose != .anything { return .one }
            if scope == .emoji { return .emoji }
            if text.isEmpty { return scope == .all ? .start : scope == .apps ? .apps : .list }
            // (After the first letter there's nothing to show for a moment. What was there stays until there is.)
            if scope == .all, answered == "", finds.isEmpty { return .start }
            return .list
        }
        /// What ↑ ↓ ← → go through.
        var items: [Find] { page == .start ? favourites + suggestions : finds }
        var columns: Int { page == .emoji ? 13 : page == .apps ? 8 : 1 }
        var size: CGSize { CGSize(width: SearchPanel.width, height: gap + notch + SearchView.line + height) }
    }

    init(model: IslandModel) {
        self.model = model
        index = SearchIndex(model: model)
        super.init()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: 21, weight: .medium)
        field.textColor = .white
        field.delegate = self
        field.setAccessibilityLabel("Search")
        Rates.shared.onChange = { [weak self] in if self?.state.isShown == true { self?.look() } }
        index.reach.onRead = { [weak self] in
            guard let self, state.isShown, state.purpose == .anything, state.scope == .commands || state.scope == .all && !state.text.isEmpty else { return }
            look()
        }
    }

    /// Everything it needs, and the window itself, while there's nothing else to do: so the first time is as quick as the rest.
    func warmUp() {
        index.warmUp()
        guard panel == nil else { return }
        let panel = makePanel()
        stand(panel)
        panel.makeFirstResponder(field)
        index.favourites(8) { [weak self] in self?.state.favourites = $0 }
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    func toggle() { state.isShown ? hide() : show() }

    // MARK: Coming and going

    func show(for purpose: Purpose = .anything, in scope: SearchIndex.Scope = .all) {
        field.setAccessibilityPlaceholderValue(purpose.prompt)
        // It's open already: what you've typed stays, and only what it's for changes.
        guard !state.isShown else {
            (state.purpose, state.scope) = (purpose, scope)
            return look()
        }
        let panel = self.panel ?? makePanel()
        // (Out of sight, nothing of this may take its time: the outline would still be on its way to where it has to start from.)
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            (state.purpose, state.scope) = (purpose, scope)
            stand(panel)
            getReady()
        }
        let font = NSFont.systemFont(ofSize: 21, weight: .medium), letters = model.prefs.roundedFont ? font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 21) } ?? font : font
        if field.font != letters { field.font = letters }
        // (It can show what you've copied, so it stays out of recordings when the island does.)
        panel.sharingType = model.prefs.hideFromCapture ? .none : .readOnly
        model.shortcuts.loadIfNeeded()
        if purpose == .anything {
            index.reach.start()
            state.front = (index.reach.front?.localizedName ?? "", index.reach.front?.bundleURL?.path ?? "")
        }
        panel.contentView?.layoutSubtreeIfNeeded()
        // Takes the keyboard without bringing the whole app forward, so the window you were in stays as it is.
        panel.takesKeys = true
        panel.makeKeyAndOrderFront(nil)
        if field.currentEditor() == nil { panel.makeFirstResponder(field) }
        (field.currentEditor() as? NSTextView)?.insertionPointColor = .white
        pointer = NSEvent.mouseLocation
        // (The open one stays until there's something in its place.)
        if model.isOpen, !state.wasOpen { model.close() }
        // (It may have been on its way out.)
        uncover?.cancel()
        leave?.cancel()
        panel.ignoresMouseEvents = false
        model.isBehindSearch = state.isHome
        if model.prefs.haptics { NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now) }
        DispatchQueue.main.async { [self] in
            state.isShown = true
            watchPointer()
            // Its outline goes along with this one, so there's never a gap between the two, however late a window is.
            if state.wasOpen, model.isOpen { model.yieldsTo = state.size }
            lies(over: isLaid)
        }
        // What you type shows once there's something around it to show it on.
        showLetters(false, over: 0)
        let work = DispatchWorkItem { [weak self] in if self?.state.isShown == true { self?.showLetters(true) } }
        appear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    /// The window is larger than what you see of it. Beside that it's not there for the mouse, and a click puts Search away.
    private func watchPointer() {
        letThrough()
        guard watchers.isEmpty else { return }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        watchers = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks.union(.mouseMoved)) { [weak self] in $0.type == .mouseMoved ? self?.letThrough() : self?.clickedElsewhere() },
            NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseUp]) { [weak self] in self?.letThrough(); return $0 }
        ].compactMap { $0 }
        // (Not every move is announced: over a window of its own, for one.)
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.letThrough() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        glance = t
    }

    private func letThrough() {
        // (Not while something is dragged out of it.)
        guard let panel, state.isShown, NSEvent.pressedMouseButtons == 0 else { return }
        let mouse = NSEvent.mouseLocation, size = state.size
        let isBeside = abs(mouse.x - panel.frame.midX) > size.width / 2 + state.flare || mouse.y < panel.frame.maxY - size.height || mouse.y > panel.frame.maxY - state.gap + 1
        if panel.ignoresMouseEvents != isBeside { panel.ignoresMouseEvents = isBeside }
    }

    /// As a rule the click gives the keyboard to another window, and that puts Search away. One in the Dock doesn't, for example.
    /// (Never at once: the app you were in would be brought back while you're clicking on another one.)
    private func clickedElsewhere() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.hide() }
    }

    private func showLetters(_ isVisible: Bool, over seconds: Double = 0.12) {
        appear?.cancel()
        guard seconds > 0 else { field.alphaValue = isVisible ? 1 : 0; return }
        NSAnimationContext.runAnimationGroup {
            $0.duration = seconds
            field.animator().alphaValue = isVisible ? 1 : 0
        }
    }

    /// The page it opens with. Done when it has closed too, so that opening it changes next to nothing.
    private func getReady() {
        field.stringValue = ""
        place = nil
        state.selected = 0
        state.suggestions = state.purpose == .anything ? index.suggestions(3) : []
        index.favourites(8) { [weak self] apps in
            guard let self, apps.map({ $0.id + $0.verb }) != state.favourites.map({ $0.id + $0.verb }) else { return }
            state.favourites = apps
            if state.page == .start { fit(at: true) }
        }
        look()
        fit(at: true)
    }

    /// The island would shine through the glass, so it's gone while Search lies over it, and back before that lifts.
    /// (It goes a moment later: they're two windows, and one can reach the screen before the other.)
    fileprivate func lies(over isOver: Bool) {
        isLaid = isOver
        cover?.cancel()
        guard isOver, state.isShown, state.isHome else { if model.isCovered { model.isCovered = false }; return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, isLaid, state.isShown else { return }
            if !model.isCovered { model.isCovered = true }
            guard model.isYielding else { return }
            // (Closing the open one is work. That can wait until Search has settled.)
            let close = DispatchWorkItem { [weak self] in self?.hasYielded() }
            cover = close
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: close)
        }
        cover = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// The open island has made way, and closes out of sight.
    private func hasYielded() {
        guard model.isYielding else { return }
        model.isCovered = true
        model.close()
        model.yieldsTo = nil
    }

    /// What Search grows out of and goes back into: the closed island as it is just now.
    private func measureRest() {
        guard state.isHome else { return }
        (state.rest, state.restRadius, state.flare) = (model.isVisible ? model.currentSize : camera, model.isVisible ? model.bottomRadius : 10, max(model.topRadius, 6))
    }

    /// Exactly over the island, so that one seems to turn into the other.
    private func stand(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main else { return }
        let (notch, isReal) = IslandWindowController.notch(of: screen), bar = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        let isHome = model.isOn(screen) && (isReal || !model.isFloating)
        state.isHome = isHome
        state.wasOpen = isHome && model.isOpen
        if isHome {
            camera = CGSize(width: notch.width, height: notch.height)
            measureRest()
            (state.gap, state.notch) = (0, max(notch.height, 30))
        } else {
            // No camera to grow out of: it floats just below the menu bar.
            (state.rest, state.restRadius, state.flare, state.gap, state.notch) = (CGSize(width: 220, height: bar + 30), 15, 0, bar + 6, 34)
        }
        room.width = max(820, state.wasOpen ? (state.rest.width / 2 + state.flare + 30).rounded(.up) * 2 : 0)
        panel.setFrame(NSRect(x: screen.frame.midX - room.width / 2, y: screen.frame.maxY - room.height, width: room.width, height: room.height), display: true)
        let scale = max(screen.backingScaleFactor, 1), gap = ((SearchView.line - 1 - SearchView.letters) / 2 * scale).rounded(.down) / scale
        let line = NSRect(x: (room.width - Self.width) / 2 + SearchView.inset, y: room.height - state.gap - state.notch - gap - SearchView.letters,
                          width: Self.width - SearchView.inset - 20, height: SearchView.letters)
        if field.frame != line { field.frame = line }
    }

    func hide() {
        guard state.isShown else { return }
        model.isBehindSearch = false
        cover?.cancel()
        hasYielded()
        state.wasOpen = false
        // (A song may have started meanwhile, or a timer ended: the island isn't always as wide as it was.)
        measureRest()
        state.isShown = false
        takesNext = false
        index.stop()
        index.reach.stop()
        uncover?.cancel()
        showLetters(false, over: 0.07)
        let show = DispatchWorkItem { [model] in if model.isCovered { model.isCovered = false } }
        uncover = show
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: show)
        // Lets go of the keyboard at once, and of the screen when it's back in the notch.
        letGoOfKeys()
        panel?.ignoresMouseEvents = true
        watchers.forEach(NSEvent.removeMonitor)
        watchers = []
        glance?.invalidate()
        glance = nil
        let leave = DispatchWorkItem { [weak self] in
            guard let self, !state.isShown else { return }
            panel?.orderOut(nil)
            state.finds = []
            state.purpose = .anything
            state.scope = .all
            getReady()
            if field.currentEditor() == nil { panel?.makeFirstResponder(field) }
            DispatchQueue.main.async { [weak self] in if self?.state.isShown == false { self?.panel?.contentView?.layoutSubtreeIfNeeded() } }
        }
        self.leave = leave
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: leave)
    }

    /// What you type next, and what's pasted for you, goes to the app you were in. A panel only gives the keyboard back when it
    /// leaves the screen, and this one is still on its way into the notch: so another, too small to see, takes it and leaves.
    private func letGoOfKeys() {
        guard let panel, panel.isKeyWindow else { return }
        // Opened by a link, or over one of its own windows since closed, NotchIsland itself is the app in front.
        Front.giveBack()
        panel.takesKeys = false
        relay.level = panel.level
        relay.alphaValue = 0
        relay.isReleasedWhenClosed = false
        relay.setFrameOrigin(panel.frame.origin)
        relay.makeKeyAndOrderFront(nil)
        relay.orderOut(nil)
    }

    // MARK: Looking

    fileprivate func turn(to scope: SearchIndex.Scope) {
        guard state.purpose == .anything, state.scope != scope else { return }
        state.scope = scope
        state.selected = 0
        // (Lines would be drawn as icons for a moment, or the other way round.)
        state.finds = []
        state.answered = nil
        if model.prefs.tabHaptics { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        look()
    }

    private func look() {
        let line = field.currentEditor()?.string ?? field.stringValue, text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if state.isBlank != line.isEmpty { state.isBlank = line.isEmpty }
        if state.text != text { state.text = text }
        guard state.purpose == .anything else {
            state.hint = text.isEmpty ? nil : state.purpose == .translation ? .init(symbol: "character.bubble.fill", color: .cyan, title: "Translate", text: "to " + TranslateView.name(model.prefs.translateTarget))
                : Assistant.preview(of: state.purpose.intent(text), typed: text)
            return fit()
        }
        state.hint = nil
        if text.isEmpty, state.scope == .all {
            index.stop()
            state.finds = []
            state.answered = text
            state.selected = 0
            return fit()
        }
        let scope = state.scope
        index.find(text, in: scope) { [weak self] finds, isAll in
            guard let self, state.scope == scope else { return }
            // What you've moved to stays chosen when files come in; otherwise it's always the best one.
            let chosen = state.selected > 0 && state.items.indices.contains(state.selected) ? state.items[state.selected].id : nil
            state.finds = finds
            // (Nothing yet isn't the same as nothing.)
            if isAll || !finds.isEmpty { state.answered = text }
            state.selected = chosen.flatMap { id in finds.firstIndex { $0.id == id } } ?? 0
            fit()
            if takesNext, state.answered == text { takesNext = false; take() }
        }
    }

    /// Grows at once and shrinks a moment later, so the edge doesn't jump up and down with every letter.
    private func fit(at once: Bool = false) {
        shrink?.cancel()
        if !once, state.purpose == .anything, state.page != .start, state.finds.isEmpty, state.answered != state.text { return }
        let wanted = SearchView.height(of: state)
        guard wanted < state.height, !once else {
            // (The pointer may be over it now without having moved.)
            if state.height != wanted { state.height = wanted; letThrough() }
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.state.height = wanted; self?.letThrough() }
        shrink = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    /// The pointer chooses a line, but only when it's the pointer that moves and not the list under it.
    fileprivate func point(at i: Int) {
        let mouse = NSEvent.mouseLocation
        guard abs(mouse.x - pointer.x) + abs(mouse.y - pointer.y) > 1 else { return }
        pointer = mouse
        state.isByKeys = false
        if state.selected != i { state.selected = i }
    }

    // MARK: Doing

    fileprivate func take(_ i: Int? = nil, other: Bool = false) {
        let text = state.text
        if !text.isEmpty {
            history.removeAll { $0 == text }
            history.append(text)
            if history.count > 30 { history.removeFirst() }
        }
        if state.purpose != .anything {
            guard !text.isEmpty else { return hide() }
            let intent = state.purpose.intent(text), isTranslation = state.purpose == .translation
            hide()
            if isTranslation { return model.translate(text) }
            return model.assistant.type(text, as: intent)
        }
        let items = state.items, i = i ?? state.selected
        guard items.indices.contains(i) else { return }
        let find = items[i]
        if other {
            guard let step = find.other else { return }
            hide()
            return step.go()
        }
        index.chose(find, for: text)
        hide()
        // (The keyboard is back with the app you were in by then, which is where a paste should land.)
        MainLoop.perform(after: find.kind == .clip || find.kind == .emoji ? 0.08 : 0) { [model] in
            find.go()
            if find.verb == "Copy" { model.showPeek(.copied, for: 1.4) }
        }
    }

    private func move(_ step: Int) {
        let items = state.items
        guard !items.isEmpty else { return }
        let next = min(max(state.selected + step, 0), items.count - 1)
        guard next != state.selected else { return }
        state.isByKeys = true
        state.selected = next
        pointer = NSEvent.mouseLocation
        if let panel { NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [.announcement: "\(items[next].title), \(items[next].verb)", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
    }

    private func upOrDown(_ step: Int) {
        if state.page == .start {
            let icons = state.favourites.count
            // The row of icons is one line, however many there are.
            if state.selected < icons { return step > 0 ? (state.suggestions.isEmpty ? () : move(icons - state.selected)) : recall(-1) }
            if step < 0, state.selected == icons { return move(-icons) }
            return move(step)
        }
        move(step * state.columns)
    }

    private func recall(_ step: Int) {
        guard !history.isEmpty else { return }
        let next = (place ?? history.count) + step
        guard next >= 0 else { return }
        place = next < history.count ? next : nil
        field.stringValue = place.map { history[$0] } ?? ""
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        look()
    }

    // MARK: Keys

    func controlTextDidChange(_ notification: Notification) {
        place = nil
        takesNext = false
        state.selected = 0
        look()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let isGrid = state.page == .start || state.page == .emoji || state.page == .apps
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if state.purpose == .anything, state.answered != state.text { takesNext = true } else { take() }
        case #selector(NSResponder.cancelOperation(_:)):
            // As in Spotlight: the first time it clears the line.
            if field.stringValue.isEmpty { hide() } else {
                field.stringValue = ""
                place = nil
                look()
            }
        case #selector(NSResponder.moveUp(_:)): upOrDown(-1)
        case #selector(NSResponder.moveDown(_:)): upOrDown(1)
        case #selector(NSResponder.moveLeft(_:)) where isGrid && (state.text.isEmpty || state.selected > 0): move(-1)
        case #selector(NSResponder.moveRight(_:)) where isGrid && textView.selectedRange().location == (textView.string as NSString).length: move(1)
        case #selector(NSResponder.insertTab(_:)): turn(to: SearchIndex.Scope(rawValue: (state.scope.rawValue + 1) % SearchIndex.Scope.allCases.count)!)
        case #selector(NSResponder.insertBacktab(_:)): turn(to: SearchIndex.Scope(rawValue: (state.scope.rawValue + SearchIndex.Scope.allCases.count - 1) % SearchIndex.Scope.allCases.count)!)
        default: return false
        }
        return true
    }

    /// ⌘1–6 what to search, ⌘↩ the other thing to do, ⌘C copies, ⌘Y Quick Look, ⌘, settings.
    fileprivate func command(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]) == .command else { return false }
        if event.keyCode == 36 || event.keyCode == 76 { take(other: true); return true }
        let key = event.charactersIgnoringModifiers ?? ""
        if let number = Int(key), let scope = SearchIndex.Scope(rawValue: number - 1) { turn(to: scope); return true }
        // There's no menu bar to do these while another app is in front.
        let edits: [String: Selector] = ["x": #selector(NSText.cut(_:)), "c": #selector(NSText.copy(_:)), "v": #selector(NSText.paste(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:"))]
        if key == "c", (field.currentEditor()?.selectedRange.length ?? 0) == 0, state.items.indices.contains(state.selected) {
            // What you'd copy yourself: the file, the emoji, the answer, the whole of a text.
            let find = state.items[state.selected]
            hide()
            model.clipboard.withoutPasting {
                if let file = find.file { model.clipboard.copyText(file.path, isFile: true) } else if find.kind == .clip || find.kind == .emoji || find.verb == "Copy" { find.go() } else { model.clipboard.copyText(find.title) }
            }
            model.showPeek(.copied, for: 1.4)
            return true
        }
        // A whole document in one line would take seconds to lay out. Its start will do.
        if key == "v", let text = NSPasteboard.general.string(forType: .string), text.utf8.count > 4000, let editor = field.currentEditor() as? NSTextView {
            editor.insertText(text.prefix(2000).split(whereSeparator: \.isNewline).joined(separator: " "), replacementRange: editor.selectedRange())
            return true
        }
        if let action = edits[key] { return NSApp.sendAction(action, to: field.currentEditor(), from: self) }
        switch key {
        case "y":
            if state.items.indices.contains(state.selected), let file = state.items[state.selected].file { FileTools.quickLook([file]) }
        case ",": hide(); model.openSettings(at: .actions)
        // (The last ones, too: otherwise they'd be for the whole island, which would quit or hide.)
        case "w", ".", "q", "h", "m": hide()
        default: return false
        }
        return true
    }

    // MARK: Window

    private final class KeyPanel: NSPanel {
        var onCommand: ((NSEvent) -> Bool)?
        var takesKeys = true
        weak var line: NSView?
        override var canBecomeKey: Bool { takesKeys }
        /// Only the line you type on ever gets the keys: a click on a button or a result changes nothing about that.
        @discardableResult override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
            if let line, let responder, responder !== line, responder !== self, !(responder is NSTextView) { return false }
            return super.makeFirstResponder(responder)
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool { onCommand?(event) == true || super.performKeyEquivalent(with: event) }
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: room), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.worksWhenModal = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.stays()
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = true
        panel.onCommand = { [weak self] event in self?.command(event) ?? false }
        let host = IslandHostingView(rootView: SearchView(state: state, search: self, prefs: model.prefs, accent: model.accent))
        host.sizingOptions = []
        // The line you type on lies over all of that and keeps still. Inside it, it would be drawn anew for every picture of
        // the opening, and wait for the screen each time.
        let root = NSView(frame: NSRect(origin: .zero, size: room))
        root.wantsLayer = true
        host.frame = root.bounds
        host.autoresizingMask = [.width, .height]
        root.addSubview(host)
        root.addSubview(field)
        panel.contentView = root
        panel.line = field
        // A click anywhere else puts it away.
        observer = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in self?.hide() }
        self.panel = panel
        return panel
    }

    fileprivate func speak() {
        hide()
        model.assistant.listen()
    }

    fileprivate func forget(_ find: Find) { index.forget(find.id); state.suggestions = index.suggestions(3); fit() }
}

// MARK: - What you see

struct SearchView: View {
    @ObservedObject var state: SearchPanel.State
    let search: SearchPanel
    @ObservedObject var prefs: Preferences
    let accent: Color
    @Namespace private var mark

    /// The line you type on: its height, the letters' own, and where they begin.
    static let line: CGFloat = 50, letters: CGFloat = 28, inset: CGFloat = 61
    private static let row: CGFloat = 42, icon = CGSize(width: 76, height: 84), glyph: CGFloat = 47

    /// There's more than can be seen at once.
    private static func overflows(_ state: SearchPanel.State) -> Bool {
        switch state.page {
        case .list: return state.finds.reduce(0) { $0 + ($1.kind == .answer ? 60 : row) } > row * 8.5
        case .apps: return state.finds.count > 24
        case .emoji: return state.finds.count > 65
        case .start, .one: return false
        }
    }

    static func height(of state: SearchPanel.State) -> CGFloat {
        switch state.page {
        case .one: return state.hint == nil ? 0 : 48
        case .start: return (state.favourites.isEmpty ? 0 : icon.height + 14) + CGFloat(state.suggestions.count) * row + (state.suggestions.isEmpty ? 0 : 8)
        case .list:
            guard !state.finds.isEmpty else { return state.text.isEmpty ? 0 : 74 }
            return min(state.finds.prefix(9).reduce(0) { $0 + ($1.kind == .answer ? 60 : row) }, row * 8.5) + 14
        case .apps: return min(ceil(CGFloat(state.finds.count) / 8), 3.4) * icon.height + 14
        case .emoji: return state.finds.isEmpty ? 74 : min(ceil(CGFloat(state.finds.count) / 13), 5.4) * glyph + 14
        }
    }

    var body: some View {
        let isOpen = state.isShown, still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let size = isOpen || still ? state.size : state.rest
        let shape = NotchShape(topRadius: state.flare, bottomRadius: isOpen || still ? SearchPanel.radius : state.restRadius, gap: state.gap)
        let glass = prefs.islandStyle.isGlass && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency && !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let down = isOpen ? islandSpring : islandCloseSpring, across = isOpen ? islandSpreadSpring : islandCloseSpring
        let appearing: Animation? = state.isHome && !state.wasOpen && !still ? nil : .easeOut(duration: 0.1)

        ZStack(alignment: .top) {
            // (Darker than the island itself: a list has to be readable over anything.)
            // (Frosted even where the island is clear: words behind the ones you type would be in the way.)
            IslandBackground(shape: shape, style: glass ? .glass : .black, dim: max(prefs.glassDim, 0.52), isOpen: isOpen || state.wasOpen, notchHeight: state.notch, accent: accent, dropTargeted: false, clearsAfter: state.wasOpen ? nil : 0.05)
                .background {
                    shape.fill(.black).shadow(color: .black.opacity(0.45), radius: 22, y: 10)
                        .mask(OutsideShape(base: shape).fill(style: FillStyle(eoFill: true)))
                        .opacity(isOpen ? 1 : 0)
                }
            // Laid out at its final size, but without a say in the outline's: that one grows out of the notch around it.
            Color.clear
                .overlay(alignment: .top) {
                    page
                        .frame(width: SearchPanel.width, height: state.size.height, alignment: .top)
                        .modifier(ContentReveal(style: prefs.contentEntrance, shown: isOpen))
                }
                .clipShape(shape)
        }
        .frame(width: size.width + 2 * state.flare)
        .animation(across, value: size.width)
        .frame(height: size.height, alignment: .top)
        .animation(isOpen ? .spring(response: 0.34, dampingFraction: 0.9) : islandCloseSpring, value: state.height)
        .animation(down, value: isOpen)
        // It lies over the closed island from the first frame, as black as that one is, and is lifted off once they're the same again.
        .animation(isOpen ? appearing : .easeIn(duration: 0.1).delay(0.2)) { $0.opacity(isOpen ? 1 : 0) }
        // (What's under it is back a moment before.)
        .animation(isOpen ? appearing : .linear(duration: 0.02).delay(0.14)) { $0.modifier(Laid(amount: isOpen ? 1 : 0, onChange: search.lies)) }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .fontDesign(prefs.roundedFont ? .rounded : .default)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.onGlass, glass)
    }

    private struct Shown: Equatable { let page: SearchPanel.State.Page, text: String, ids: [String] }

    private var page: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: state.gap)
            header.frame(height: state.notch)
            HStack(spacing: 13) {
                lead.frame(width: 28, height: 28)
                // (Starts just beside the line you type at, so that it doesn't stand in the first letter.)
                Text(state.prompt).font(.system(size: 21, weight: .medium)).foregroundStyle(.white.opacity(0.38)).lineLimit(1)
                    .padding(.leading, 4)
                    .frame(maxWidth: .infinity, minHeight: Self.letters, maxHeight: Self.letters, alignment: .topLeading)
                    .opacity(state.isBlank ? 1 : 0)
                    .transaction(value: state.isBlank) { $0.animation = nil }
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .frame(height: Self.line - 1)
            Rectangle().fill(.white.opacity(state.height > 0 ? 0.1 : 0)).frame(height: 0.75).padding(.horizontal, 20)
            // New results are simply there, as in Spotlight: lines that slide past each other or fade can't be read.
            results.transaction(value: Shown(page: state.page, text: state.text, ids: state.finds.map(\.id))) { $0.animation = nil }
        }
    }

    /// What to search, beside the camera, where the island has its row of modules.
    private var header: some View {
        HStack(spacing: 0) {
            if state.purpose == .anything {
                HStack(spacing: 2) {
                    ForEach(SearchIndex.Scope.allCases) { scope in
                        let isOn = scope == state.scope
                        Button { search.turn(to: scope) } label: {
                            Image(systemName: scope.symbol).font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(isOn ? 1 : 0.55))
                                .frame(width: 32, height: 22)
                                .background { if isOn { Capsule().fill(.white.opacity(0.2)).matchedGeometryEffect(id: "scope", in: mark) } }
                                .frame(maxHeight: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                        .hint("\(scope.title) (⌘\(scope.rawValue + 1))")
                        .accessibilityLabel(scope.title)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.84), value: state.scope)
            }
            Spacer(minLength: 0)
            if prefs.assistantEnabled {
                Button { search.speak() } label: { Image(systemName: "waveform") }
                    .buttonStyle(HeaderButtonStyle(active: false, accent: accent))
                    .hint("Say it instead")
                    .accessibilityLabel("Speak to the island")
            }
        }
        .padding(.horizontal, 16)
    }

    /// The picture of what Return takes.
    @ViewBuilder private var lead: some View {
        let item = state.items.indices.contains(state.selected) && !state.text.isEmpty && state.page == .list ? state.items[state.selected] : nil
        ZStack {
            if state.scope == .commands, state.purpose == .anything, !state.front.path.isEmpty {
                AppIcon(path: state.front.path).frame(width: 28, height: 28).transition(.scale(scale: 0.7).combined(with: .opacity))
            } else if let item, case .app = item.picture {
                FindPicture(picture: item.picture, size: 28).id(item.id).transition(.scale(scale: 0.7).combined(with: .opacity))
            } else {
                Image(systemName: state.hint?.symbol ?? state.scope.symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(state.hint?.color ?? Color.white.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: item?.id)
        .animation(.spring(response: 0.26, dampingFraction: 0.8), value: state.scope)
    }

    @ViewBuilder private var results: some View {
        switch state.page {
        case .one:
            if let hint = state.hint {
                HStack(spacing: 8) {
                    Text(hint.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).layoutPriority(1)
                    Text(hint.text).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    Spacer(minLength: 0)
                    ReturnMark(verb: state.purpose.verb)
                }
                .padding(.horizontal, 20)
                .frame(height: 48)
            }
        case .start:
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(state.favourites.enumerated()), id: \.element.id) { i, app in
                        IconCell(find: app, isChosen: i == state.selected, mark: mark) { search.take(i) } onPoint: { search.point(at: i) }.frame(width: Self.icon.width, height: Self.icon.height)
                    }
                }
                .padding(.vertical, 7)
                ForEach(Array(state.suggestions.enumerated()), id: \.element.id) { i, find in line(find, i + state.favourites.count) }
            }
            .animation(.spring(response: 0.24, dampingFraction: 0.88), value: state.selected)
        case .list where state.finds.isEmpty:
            // (Not before everything has been looked through.)
            if !state.text.isEmpty, state.answered == state.text {
                Text("Nothing called “\(state.text)” here").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1).frame(height: 74)
            }
        case .list, .apps, .emoji:
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        if state.page == .list {
                            LazyVStack(spacing: 0) { ForEach(Array(state.finds.enumerated()), id: \.element.id) { i, find in line(find, i) } }
                        } else {
                            let side = state.page == .apps ? Self.icon : CGSize(width: Self.glyph, height: Self.glyph)
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(side.width), spacing: 0), count: state.columns), spacing: 0) {
                                ForEach(Array(state.finds.enumerated()), id: \.element.id) { i, find in
                                    IconCell(find: find, isChosen: i == state.selected, mark: mark) { search.take(i) } onPoint: { search.point(at: i) }.frame(width: side.width, height: side.height)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 7)
                    .animation(Motion.quick, value: state.selected)
                }
                .frame(height: state.height)
                // With more below, it fades out there instead of ending in the middle of a word.
                .mask {
                    ZStack(alignment: .bottom) {
                        Color.black.padding(.bottom, 17.5)
                        LinearGradient(stops: [.init(color: .black, location: 0.15), .init(color: .black.opacity(Self.overflows(state) ? 0 : 1), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 20)
                    }
                }
                // (Not for the pointer: a list that moves away from under it is hard to hit.)
                .onChange(of: state.selected) { _, i in if state.isByKeys, state.finds.indices.contains(i) { withAnimation(.spring(response: 0.26, dampingFraction: 0.92)) { proxy.scrollTo(state.finds[i].id) } } }
                .onChange(of: state.text) { if let first = state.finds.first { proxy.scrollTo(first.id, anchor: .top) } }
            }
        }
    }

    private func line(_ find: Find, _ i: Int) -> some View {
        FindLine(find: find, isChosen: i == state.selected, showsKind: state.scope == .all, mark: mark)
            .frame(height: find.kind == .answer ? 60 : Self.row)
            .contentShape(Rectangle())
            .onTapGesture { search.take(i) }
            .onContinuousHover { if case .active = $0 { search.point(at: i) } }
            .modifier(DragsOut(file: find.file))
            .contextMenu {
                Button(find.verb) { search.take(i) }
                if let other = find.other { Button(other.verb) { search.state.selected = i; search.take(other: true) } }
                if let file = find.file { Button("Quick Look") { FileTools.quickLook([file]) } }
                if search.index.remembers(find.id) { Button("Forget This") { search.forget(find) } }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(i == state.selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { search.take(i) }
    }
}

/// Says when Search has covered what it grew out of, and when it's about to let go of it, however long the frames took.
private struct Laid: ViewModifier, Animatable {
    var amount: Double
    let onChange: (Bool) -> Void
    var animatableData: Double { get { amount } set { amount = newValue } }

    func body(content: Content) -> some View {
        content.onChange(of: amount > 0.99) { _, isOver in onChange(isOver) }
    }
}

/// A file or an app can be dragged straight out of the list.
private struct DragsOut: ViewModifier {
    let file: URL?
    @ViewBuilder func body(content: Content) -> some View {
        if let file { content.onDrag { FileDrag.outgoing = true; return NSItemProvider(contentsOf: file) ?? NSItemProvider() } } else { content }
    }
}

private struct ReturnMark: View {
    let verb: String
    var body: some View {
        HStack(spacing: 5) {
            Text(verb).font(.system(size: 12, weight: .semibold))
            Image(systemName: "return").font(.system(size: 10.5, weight: .bold))
        }
        .foregroundStyle(.white.opacity(0.75))
        .fixedSize()
    }
}

private struct FindLine: View {
    let find: Find
    let isChosen: Bool
    /// Not where all of them are the same.
    let showsKind: Bool
    let mark: Namespace.ID

    var body: some View {
        HStack(spacing: 12) {
            FindPicture(picture: find.picture, size: find.kind == .answer ? 32 : 26)
            if find.kind == .answer {
                VStack(alignment: .leading, spacing: 1) {
                    Text(find.title).font(.system(size: find.title.count > 40 ? 14 : 21, weight: .semibold)).monospacedDigit().lineLimit(find.title.count > 40 ? 2 : 1).minimumScaleFactor(0.8)
                        .contentTransition(.numericText())
                    if !find.detail.isEmpty { Text(find.detail).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1) }
                }
            } else {
                // The end of a file's name matters, that of a text doesn't. And a short word beside it is shown whole.
                Text(find.title).font(.system(size: 14, weight: .semibold)).lineLimit(1).truncationMode(find.kind == .file ? .middle : .tail).layoutPriority(1)
                if !find.detail.isEmpty {
                    let isShort = find.detail.count < 25
                    Text(find.detail).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.5)).lineLimit(1).truncationMode(.head)
                        .fixedSize(horizontal: isShort, vertical: false).layoutPriority(isShort ? 2 : 0)
                }
            }
            Spacer(minLength: 8)
            if !find.keys.isEmpty { Text(find.keys).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(isChosen ? 0.75 : 0.5)).fixedSize() }
            if isChosen { ReturnMark(verb: find.verb).transition(.opacity) } else if showsKind, find.keys.isEmpty, !find.kind.rawValue.isEmpty, find.detail != find.kind.rawValue {
                Text(find.kind.rawValue).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.38)).fixedSize().transition(.opacity)
            }
        }
        .padding(.horizontal, 11)
        .frame(maxHeight: .infinity)
        .background {
            if isChosen { RoundedRectangle(cornerRadius: 13, style: .continuous).fill(.white.opacity(0.15)).padding(.vertical, 1).matchedGeometryEffect(id: "chosen", in: mark) }
        }
        .padding(.horizontal, 9)
    }
}

private struct IconCell: View {
    let find: Find
    let isChosen: Bool
    let mark: Namespace.ID
    let onTake: () -> Void
    let onPoint: () -> Void

    var body: some View {
        let isText: Bool = { if case .text = find.picture { return true }; return false }()
        Button(action: onTake) {
            VStack(spacing: 5) {
                FindPicture(picture: find.picture, size: isText ? 28 : 46)
                    .scaleEffect(isChosen ? 1.08 : 1)
                    .overlay(alignment: .bottom) { if find.kind == .app, find.verb == "Switch" { Circle().fill(.white.opacity(0.85)).frame(width: 3.5, height: 3.5).offset(y: 4.5) } }
                if !isText { Text(find.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(isChosen ? 1 : 0.75)).lineLimit(1).padding(.horizontal, 3) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { if isChosen { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.14)).padding(1.5).matchedGeometryEffect(id: "chosen", in: mark) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .onContinuousHover { if case .active = $0 { onPoint() } }
        .modifier(DragsOut(file: find.file))
        .help(find.title)
        .accessibilityLabel(find.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The picture at the beginning of a line.
struct FindPicture: View {
    let picture: Find.Picture
    let size: CGFloat

    var body: some View {
        switch picture {
        case .app(let path): AppIcon(path: path).frame(width: size, height: size)
        case .file(let type): AppIcon(type: type).frame(width: size, height: size)
        case .text(let text): Text(text).font(.system(size: size * 0.92)).fixedSize().frame(width: size, height: size)
        case .swatch(let hex): RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Color(hex: hex) ?? .gray).overlay(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.75)).frame(width: size, height: size)
        case .image(let path): FileThumbnail(url: URL(fileURLWithPath: path), size: size)
        case .symbol(let name, let color):
            // Like the icons in Settings: a coloured tile, so a list of them can be told apart at a glance.
            LinearGradient(colors: [tile(color).opacity(0.95), tile(color).opacity(0.72)], startPoint: .top, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
                .overlay { Image(systemName: name).font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(.white) }
                .frame(width: size, height: size)
        }
    }

    private func tile(_ color: Color) -> Color { color == .white || color == .gray ? Color(white: 0.42) : color }

    /// The kinds of files most people have, drawn ahead of time.
    static func warm() {
        AppIcon.warm([UTType.folder, .pdf, .plainText, .rtf, .jpeg, .png, .heic, .mpeg4Movie, .quickTimeMovie, .mp3, .mpeg4Audio, .zip, .html, .commaSeparatedText, .presentation, .spreadsheet, .data] + ["docx", "xlsx", "pptx", "pages", "numbers", "key", "md"].compactMap({ UTType(filenameExtension: $0) }))
    }
}
