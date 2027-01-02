import AppKit
import ApplicationServices
import AVFoundation
import CoreAudio
import SwiftUI

// MARK: - Everything else goes dark

/// Dims all windows but the one you're in.
final class Dimmer {
    private var panels: [CGDirectDisplayID: OverlayPanel] = [:]
    private var tokens: [NSObjectProtocol] = []
    private var observer: AXObserver?
    private var level = 0.45

    func setOn(_ on: Bool, level: Double) {
        self.level = level
        guard on else { return stop() }
        if tokens.isEmpty {
            let center = NSWorkspace.shared.notificationCenter
            tokens = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didHideApplicationNotification].map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.look() }
            }
        }
        look()
    }

    private func stop() {
        tokens.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        tokens = []
        unwatch()
        panels.values.forEach { $0.fadeOut() }
        panels = [:]
    }

    private func look() {
        watch(NSWorkspace.shared.frontmostApplication)
        // (The window is on top a moment after its app is.)
        for wait in [0.02, 0.2] { DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in self?.place() } }
    }

    private func place() {
        guard !tokens.isEmpty else { return }
        let window = FrontWindow.find()
        let here = Set(NSScreen.screens.map(\.number))
        for (id, panel) in panels where !here.contains(id) { panel.orderOut(nil); panels[id] = nil }
        for screen in NSScreen.screens {
            let panel = panels[screen.number] ?? {
                let new = OverlayPanel(screen.frame, level: .normal)
                new.backgroundColor = .black
                new.alphaValue = 0
                new.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                panels[screen.number] = new
                return new
            }()
            if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
            // With no window in front (the desktop), nothing is dimmed.
            if let window { panel.order(.below, relativeTo: Int(window.id)) }
            NSAnimationContext.runAnimationGroup { $0.duration = 0.22; panel.animator().alphaValue = window == nil ? 0 : level }
        }
    }

    /// Another window of the same app comes to the front without the app saying so to everyone.
    private func watch(_ app: NSRunningApplication?) {
        unwatch()
        guard let app, app != .current, OtherApps.areAllowed else { return }
        var new: AXObserver?
        guard AXObserverCreate(app.processIdentifier, { _, _, _, me in
            guard let me else { return }
            Unmanaged<Dimmer>.fromOpaque(me).takeUnretainedValue().place()
        }, &new) == .success, let new else { return }
        let element = AX.app(app.processIdentifier, patience: 0.2)
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] { AXObserverAddNotification(new, element, name as CFString, Unmanaged.passUnretained(self).toOpaque()) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(new), .defaultMode)
        observer = new
    }
    private func unwatch() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
    }
}

// MARK: - Which font is that?

/// The font, its size and colour under the pointer, in any app that tells (most do, and browsers, too).
enum FontFinder {
    private static var panel: OverlayPanel?

    static func begin() {
        guard Toolbox.shared.mayReachApps(), panel == nil else { return }
        let all = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }, panel = OverlayPanel(all, clicks: true)
        panel.takesKeys = true
        panel.backgroundColor = NSColor(white: 0, alpha: 0.001)
        panel.contentView = Catcher(NSRect(origin: .zero, size: all.size)) { point in
            end()
            guard let point else { return }
            // Out of the way first, or it would find this panel.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { read(at: point) }
        }
        self.panel = panel
        panel.fade(in: 0.1)
        panel.makeKey()
        panel.makeFirstResponder(panel.contentView)
        Toolbox.shared.say("textformat", "Click on some text", for: 4)
    }

    private static func end() { panel?.orderOut(nil); panel = nil }

    private static func read(at mouse: NSPoint) {
        DispatchQueue.global(qos: .userInitiated).async {
            var point = CGPoint(x: mouse.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - mouse.y), found: AXUIElement?
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.6)
            guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &found) == .success, var element = found else { return nothing() }
            for _ in 0..<5 {
                if let at = AXValueCreate(.cgPoint, &point), let range = AX.ask(element, kAXRangeForPositionParameterizedAttribute, at) ?? firstLetters(element),
                   let text = AX.ask(element, kAXAttributedStringForRangeParameterizedAttribute, range), CFGetTypeID(text) == CFAttributedStringGetTypeID(), tell(text as! NSAttributedString) { return }
                guard let parent = AX.element(element, kAXParentAttribute) else { break }
                element = parent
            }
            nothing()
        }
    }
    private static func firstLetters(_ element: AXUIElement) -> CFTypeRef? {
        guard let count = AX.value(element, kAXNumberOfCharactersAttribute) as? Int, count > 0 else { return nil }
        var range = CFRange(location: 0, length: 1)
        return AXValueCreate(.cfRange, &range)
    }

    private static func tell(_ text: NSAttributedString) -> Bool {
        guard text.length > 0 else { return false }
        let about = text.attributes(at: 0, effectiveRange: nil)
        guard let font = about[NSAttributedString.Key(kAXFontTextAttribute.takeUnretainedValue() as String)] as? [String: Any] else { return false }
        let name = font[kAXVisibleNameKey.takeUnretainedValue() as String] as? String ?? font[kAXFontNameKey.takeUnretainedValue() as String] as? String ?? font[kAXFontFamilyKey.takeUnretainedValue() as String] as? String
        guard let name else { return false }
        let size = (font[kAXFontSizeKey.takeUnretainedValue() as String] as? NSNumber).map { String(format: "%g pt", ($0.doubleValue * 10).rounded() / 10) } ?? ""
        var hex = ""
        if let value = about[NSAttributedString.Key(kAXForegroundColorTextAttribute.takeUnretainedValue() as String)], CFGetTypeID(value as CFTypeRef) == CGColor.typeID,
           let colour = NSColor(cgColor: value as! CGColor)?.usingColorSpace(.sRGB) {
            hex = String(format: "#%02X%02X%02X", Int((colour.redComponent * 255).rounded()), Int((colour.greenComponent * 255).rounded()), Int((colour.blueComponent * 255).rounded()))
        }
        let whole = [name, size, hex].filter { !$0.isEmpty }.joined(separator: " · ")
        Toolbox.shared.card("font", "textformat", .indigo, name, [size, hex].filter { !$0.isEmpty }.joined(separator: " · "), ["Copy"], for: 12) { if $0 == 0 { Toolbox.shared.model?.clipboard.copyText(whole) } }
        return true
    }
    private static func nothing() { Toolbox.shared.say("textformat", "That app doesn’t say which font it uses", for: 3) }

    private final class Catcher: NSView {
        let done: (NSPoint?) -> Void
        init(_ frame: NSRect, _ done: @escaping (NSPoint?) -> Void) { self.done = done; super.init(frame: frame) }
        required init?(coder: NSCoder) { fatalError() }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { done(NSEvent.mouseLocation) }
        override func rightMouseDown(with event: NSEvent) { done(nil) }
        override func keyDown(with event: NSEvent) { if event.keyCode == 53 { done(nil) } }
    }
}

// MARK: - You in a corner of the screen

/// Your camera as a round picture on top of everything, also in recordings of the screen. Drag it, pinch or scroll to size it.
final class CameraBubble: NSObject {
    static let shared = CameraBubble()
    private var panel: NSPanel?
    var isOpen: Bool { panel != nil }

    func toggle() {
        if let panel {
            self.panel = nil
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; panel.animator().alphaValue = 0 }) { panel.orderOut(nil); panel.contentView = nil }
            Toolbox.shared.model?.camera.setDemand("bubble", false)
            Toolbox.shared.objectWillChange.send()
            return
        }
        guard let model = Toolbox.shared.model, let screen = NSScreen.underPointer else { return }
        let side = UserDefaults.standard.double(forKey: "bubbleSize").nonZero ?? 200, room = screen.visibleFrame
        let panel = BubblePanel(contentRect: NSRect(x: room.minX + 28, y: room.minY + 28, width: side, height: side), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.stays()
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = BubbleHost(rootView: AnyView(CameraBubbleView(camera: model.camera, prefs: model.prefs)))
        self.panel = panel
        model.camera.setDemand("bubble", true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; panel.animator().alphaValue = 1 }
        Toolbox.shared.objectWillChange.send()
    }

    private final class BubblePanel: NSPanel {
        override var canBecomeKey: Bool { false }
        private func size(_ by: CGFloat) {
            let side = min(max(frame.width * by, 110), 520), centre = NSPoint(x: frame.midX, y: frame.midY)
            setFrame(NSRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side), display: true)
            invalidateShadow()
            UserDefaults.standard.set(Double(side), forKey: "bubbleSize")
        }
        override func sendEvent(_ event: NSEvent) {
            switch event.type {
            case .scrollWheel: size(1 + event.scrollingDeltaY * 0.004)
            case .magnify: size(1 + event.magnification)
            case .leftMouseUp where event.clickCount == 2: CameraBubble.shared.toggle()
            default: super.sendEvent(event)
            }
        }
    }
    private final class BubbleHost: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { true }
        override var isOpaque: Bool { false }
    }
}

private struct CameraBubbleView: View {
    @ObservedObject var camera: CameraController
    @ObservedObject var prefs: Preferences
    var body: some View {
        ZStack {
            Color.black
            if camera.status == .denied || camera.status == .restricted {
                Button("Allow Camera") { PermissionCenter.shared.ask(.camera) }
            } else {
                CameraSurface(camera: camera, prefs: prefs).allowsHitTesting(false)
            }
        }
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 3))
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
    }
}

extension Double { var nonZero: Double? { self == 0 ? nil : self } }

// MARK: - The microphone that stays

/// Keeps the microphone you chose: AirPods sound thin while they're a microphone as well.
final class InputLock: ObservableObject {
    struct Input: Identifiable, Equatable { let id: String; let name: String }
    @Published private(set) var inputs: [Input] = []
    private var chosen = ""
    private var isWatching = false
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    static func text(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
        var place = address(selector), value: Unmanaged<CFString>?, size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(id, &place, 0, nil, &size, $0) }) == noErr else { return "" }
        return (value?.takeRetainedValue() as String?) ?? ""
    }
    static func all(input: Bool) -> [(id: AudioObjectID, uid: String, name: String)] {
        var place = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &place, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &place, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput), size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &size) == noErr, size > 0 else { return nil }
            let uid = text(id, kAudioDevicePropertyDeviceUID), name = text(id, kAudioObjectPropertyName)
            return uid.isEmpty || uid.hasPrefix("NotchIsland") || uid.hasPrefix("CADefaultDevice") ? nil : (id, uid, name)
        }
    }
    static func makeDefault(_ uid: String, input: Bool) {
        guard let device = all(input: input).first(where: { $0.uid == uid }) else { return }
        var place = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), now = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(system, &place, 0, nil, &size, &now)
        guard now != device.id else { return }
        var new = device.id
        AudioObjectSetPropertyData(system, &place, 0, nil, size, &new)
    }
    static func current(input: Bool) -> String {
        var place = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice), now = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &place, 0, nil, &size, &now) == noErr, now != 0 else { return "" }
        return text(now, kAudioDevicePropertyDeviceUID)
    }

    func refresh() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let list = Self.all(input: true).map { Input(id: $0.uid, name: $0.name) }
            DispatchQueue.main.async { if self?.inputs != list { self?.inputs = list } }
        }
    }

    func keep(_ uid: String) {
        guard uid != chosen else { return }
        chosen = uid
        refresh()
        hold()
        guard !uid.isEmpty, !isWatching else { return }
        isWatching = true
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var place = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(Self.system, &place, .main) { [weak self] _, _ in
                self?.refresh()
                // (Headphones announce themselves more than once while they connect.)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.hold() }
            }
        }
    }
    private func hold() {
        guard !chosen.isEmpty else { return }
        let uid = chosen
        DispatchQueue.global(qos: .userInitiated).async { Self.makeDefault(uid, input: true) }
    }
}

// MARK: - Who used the microphone and camera

/// A list of when the microphone and camera were on, and for which app, as far as macOS tells. It stays on this Mac.
final class SensorLog: ObservableObject {
    struct Entry: Codable, Equatable, Identifiable {
        var id = UUID()
        var isCamera: Bool
        /// The app's name. For the camera macOS doesn't say, so it's the app that was in front.
        var app: String
        var start: Date
        var end: Date?
    }
    let store = Saved("sensors", [Entry](), inFile: true)
    private var tokens: [AnyObject] = []
    private var isOn = false

    func setOn(_ on: Bool) {
        guard on != isOn, let model = Toolbox.shared.model else { return }
        isOn = on
        guard on else { return tokens = [] }
        // Anything still open is from before the app was last quit.
        for i in store.v.indices where store.v[i].end == nil { store.v[i].end = store.v[i].start }
        tokens = [model.mic.$isInUse.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in self?.note($0, isCamera: false) },
                  model.cameraWatch.$isInUse.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in self?.note($0, isCamera: true) }]
    }

    private func note(_ on: Bool, isCamera: Bool) {
        if !on {
            for i in store.v.indices where store.v[i].isCamera == isCamera && store.v[i].end == nil { store.v[i].end = Date() }
            return
        }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "An app", start = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let names = isCamera ? [] : Self.listening()
            DispatchQueue.main.async {
                guard let self, self.isOn else { return }
                let own = isCamera ? Toolbox.shared.model?.camera.isRunning == true : false
                for name in own ? ["NotchIsland"] : names.isEmpty ? [front] : names { self.store.v.insert(Entry(isCamera: isCamera, app: name, start: start), at: 0) }
                if self.store.v.count > 200 { self.store.v.removeLast(self.store.v.count - 200) }
            }
        }
    }

    /// Who's recording right now.
    private static func listening() -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        var place = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &place, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &place, 0, nil, &size, &ids) == noErr else { return [] }
        let apps = NSWorkspace.shared.runningApplications
        let names: [String] = ids.compactMap { id in
            var on: UInt32 = 0, pid: pid_t = 0, size = UInt32(4)
            var running = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningInput, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(id, &running, 0, nil, &size, &on) == noErr, on != 0 else { return nil }
            var owner = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            size = UInt32(MemoryLayout<pid_t>.size)
            guard AudioObjectGetPropertyData(id, &owner, 0, nil, &size, &pid) == noErr else { return nil }
            let bundle = InputLock.text(id, kAudioProcessPropertyBundleID)
            let app = apps.first { $0.processIdentifier == pid } ?? apps.first { $0.activationPolicy == .regular && $0.bundleIdentifier.map(bundle.hasPrefix) == true }
            return app?.localizedName ?? (bundle.isEmpty ? nil : bundle.components(separatedBy: ".").last)
        }
        return Array(Set(names)).sorted()
    }
}

// MARK: - While others see your screen

/// When somebody watches your screen, notifications and the clipboard stay out of sight, and a plain cover lies over the
/// files on your desktop.
final class SharingVeil {
    private(set) var isWatched = false
    private var isOn = false, coversDesktop = true
    private var timer: Timer?
    private var tokens: [AnyObject] = []
    private var covers: [OverlayPanel] = []

    func setOn(_ on: Bool, desktop: Bool) {
        coversDesktop = desktop
        defer { if isWatched { cover(isOn && desktop) } }
        guard on != isOn, let model = Toolbox.shared.model else { return }
        isOn = on
        tokens = []
        guard on else { timer?.invalidate(); timer = nil; set(false); return }
        // macOS doesn't announce it. Somebody only watches during a call or a recording, so that's when it's looked at.
        tokens = [model.mic.$isInUse.combineLatest(model.cameraWatch.$isInUse).map { $0 || $1 }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] in self?.look(during: $0) },
                  NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification).sink { [weak self] _ in self?.check() }]
    }

    private func look(during call: Bool) {
        timer?.invalidate()
        timer = nil
        check()
        guard call else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.check() }
        timer.tolerance = 1
        self.timer = timer
    }

    private func check() {
        // (Its own recordings don't count: those you've started yourself.)
        let own = Toolbox.shared.model.map { $0.screenCapture.isRecording } ?? false
        set(BreakKeeper.isScreenWatched && !own)
    }

    private func set(_ watched: Bool) {
        guard watched != isWatched else { return }
        isWatched = watched
        cover(watched && coversDesktop)
        Toolbox.shared.say(watched ? "eye.slash.fill" : "eye.fill", watched ? "Screen shared: private things are hidden" : "Nobody’s watching any more")
        Toolbox.shared.model?.objectWillChange.send()
    }

    private func cover(_ on: Bool) {
        covers.forEach { $0.fadeOut() }
        covers = []
        guard on else { return }
        covers = NSScreen.screens.map { screen in
            let panel = OverlayPanel(screen.frame, level: NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)), view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
            view.layer?.contentsGravity = .resizeAspectFill
            if let url = NSWorkspace.shared.desktopImageURL(for: screen), let picture = NSImage(contentsOf: url) { view.layer?.contents = picture }
            panel.contentView = view
            panel.fade()
            return panel
        }
    }
}
