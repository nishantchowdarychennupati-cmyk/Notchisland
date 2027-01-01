import AppKit
import ApplicationServices

/// What the notch shows while ⌘Q is held.
struct QuitHint: Equatable {
    enum Phase { case held, released, quitting }
    let name: String
    let app: URL?
    var phase: Phase
    /// How long it has to be held.
    let seconds: Double
}

/// ⌘Q sits right beside ⌘W and ⌘Tab. With this on, a short press only shows a ring at the notch; the app quits once it has
/// been held until the ring is full.
///
/// An event tap takes the key before the app sees it. Every key that's typed goes by here, so it looks for nothing but ⌘Q
/// and keeps nothing. Needs Accessibility; while a password is typed macOS leaves taps out, and ⌘Q quits as ever.
final class HoldToQuit {
    /// Shows it at the notch, for so many seconds.
    var show: ((QuitHint, TimeInterval) -> Void)?
    /// Whether the notch can be seen at all. If not, nobody would know why ⌘Q does nothing.
    var canBeSeen: () -> Bool = { true }
    var seconds = 0.8
    /// Apps that quit at once all the same.
    var atOnce: Set<String> = []

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// (Only on the taps' own thread.)
    private var key = HeldKey()
    private var current: (app: NSRunningApplication, hint: QuitHint, work: DispatchWorkItem)?

    func start() {
        guard tap == nil, OtherApps.areAllowed else { return }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<HoldToQuit>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }
        // (Here macOS has already written down which app the key is meant for.)
        guard let tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        TapThread.shared.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { TapThread.shared.remove(source) }
        tap = nil
        source = nil
        current?.work.cancel()
        current = nil
    }

    // MARK: On the taps' own thread

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        let code = Int(event.getIntegerValueField(.keyboardEventKeycode)), flags = event.flags
        let read: HeldKey.Event
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            DispatchQueue.main.async { [weak self] in if let tap = self?.tap { CGEvent.tapEnable(tap: tap, enable: true) } }
            return pass
        case .keyDown:
            // Ordinary typing: on at once.
            guard flags.contains(.maskCommand) || key.code != nil else { return pass }
            var letters = [UniChar](repeating: 0, count: 4), count = 0
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &count, unicodeString: &letters)
            read = .down(code: code, text: String(utf16CodeUnits: letters, count: min(count, 4)), command: flags.contains(.maskCommand),
                         others: !flags.isDisjoint(with: [.maskShift, .maskAlternate, .maskControl]),
                         isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: read = .up(code: code)
        case .flagsChanged: read = .modifiers(command: flags.contains(.maskCommand))
        default: return pass
        }
        switch key.read(read) {
        case .pass: return pass
        case .take: return nil
        case .released(let take):
            DispatchQueue.main.async { [weak self] in self?.letGo() }
            return take ? nil : pass
        case .ask:
            let target = pid_t(event.getIntegerValueField(.eventTargetUnixProcessID))
            // Too busy to say: then it's held back as well. The app stays open, and that's the whole point.
            guard TapThread.ask(within: 0.25, { [weak self] in self?.press(code, for: target) ?? false }) ?? true else { return pass }
            key.begin(code)
            return nil
        }
    }

    // MARK: On the main thread

    private func press(_ code: Int, for target: pid_t) -> Bool {
        guard let app = (target > 0 ? NSRunningApplication(processIdentifier: target) : nil) ?? NSWorkspace.shared.frontmostApplication,
              app.activationPolicy == .regular, app != .current, canBeSeen() else { return false }
        let id = app.bundleIdentifier ?? ""
        guard !HeldKey.needsItself(id), !atOnce.contains(id) else { return false }
        current?.work.cancel()
        let hint = QuitHint(name: app.localizedName ?? "the app", app: app.bundleURL, phase: .held, seconds: seconds)
        let work = DispatchWorkItem { [weak self] in self?.quit(code) }
        current = (app, hint, work)
        show?(hint, seconds + 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        return true
    }

    private func letGo() {
        guard let (_, hint, work) = current else { return }
        work.cancel()
        current = nil
        var released = hint
        released.phase = .released
        show?(released, 1.3)
    }

    private func quit(_ code: Int) {
        guard let (app, hint, _) = current else { return }
        // Letting go may have gone unheard, so a look at the keys themselves.
        let states: [CGEventSourceStateID] = [.hidSystemState, .combinedSessionState]
        guard states.contains(where: { CGEventSource.keyState($0, key: CGKeyCode(code)) && CGEventSource.flagsState($0).contains(.maskCommand) }) else { return letGo() }
        current = nil
        var quitting = hint
        quitting.phase = .quitting
        show?(quitting, 1)
        app.terminate()
    }
}
