import AppKit
import CoreAudio
import SwiftUI

/// The equaliser for everything the Mac plays: bands, more volume, and both ears the same. Works like the volume of single
/// apps: the sound is taken, changed and played again. With nothing set, nothing is touched.
final class EqualiserKeeper: ObservableObject {
    static let shared = EqualiserKeeper()
    @Published private(set) var problem: String?
    private var player: AnyObject?
    private var settings = EqualiserSettings()
    private let queue = DispatchQueue(label: "notchisland.equaliser", qos: .userInitiated)
    private var isWatching = false
    /// Apps whose own volume is set are played by the mixer, with the same equaliser.
    private var elsewhere: [AudioObjectID] = []

    func set(_ new: EqualiserSettings) {
        guard new != settings else { return }
        settings = new
        guard #available(macOS 14.2, *) else { return }
        VolumeTap.share(new)
        let needed = new.isOn && !new.isFlat
        if needed, player == nil { start() } else if !needed, player != nil { stop() }
    }

    func leaveOut(_ objects: [AudioObjectID]) {
        guard objects.sorted() != elsewhere.sorted() else { return }
        elsewhere = objects
        if player != nil { restart() }
    }

    @available(macOS 14.2, *)
    private func start() {
        guard let me = VolumeTap.ownProcess() else { return problem = "macOS gives no access to the sound" }
        problem = nil
        let tap = VolumeTap(objects: [me] + elsewhere, gain: 1, isForAllOthers: true)
        player = tap
        queue.async { [weak self] in
            guard !tap.start() else { return }
            tap.stop()
            DispatchQueue.main.async {
                guard self?.player === tap else { return }
                self?.player = nil
                self?.problem = "macOS has to allow NotchIsland to handle the sound of other apps."
            }
        }
        guard !isWatching else { return }
        isWatching = true
        var place = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &place, .main) { [weak self] _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if self?.player != nil { self?.restart() } }
        }
    }

    func stop() {
        guard #available(macOS 14.2, *), let tap = player as? VolumeTap else { return }
        player = nil
        queue.async { tap.stop() }
    }
    private func restart() {
        stop()
        if #available(macOS 14.2, *) { start() }
    }
}

// MARK: - Someone who lives on the notch

/// A small animal that sits under the notch. It looks about, sleeps when you're away or late at night, and bobs along to
/// music. Drawn once as a few small pictures; the window server flips through them, so it costs nothing.
final class PetKeeper {
    private var panel: OverlayPanel?
    private let sprite = CALayer()
    private var tokens: [AnyObject] = []
    private var mood = ""
    private var kind = ""
    private var timer: Timer?

    func setOn(_ on: Bool) {
        let kind = Toolbox.shared.s.petKind
        guard on else { tokens = []; timer?.invalidate(); timer = nil; panel?.fadeOut(); panel = nil; return }
        if panel != nil, self.kind == kind { return }
        self.kind = kind
        mood = ""
        guard let model = Toolbox.shared.model else { return }
        if panel == nil {
            let panel = OverlayPanel(NSRect(x: 0, y: 0, width: 30, height: 24), level: .statusBar, clicks: true), view = PetView(frame: NSRect(x: 0, y: 0, width: 30, height: 24))
            view.wantsLayer = true
            sprite.frame = view.bounds
            sprite.magnificationFilter = .nearest
            sprite.contentsGravity = .resizeAspect
            view.layer?.addSublayer(sprite)
            view.onPet = { [weak self] in self?.pet() }
            panel.contentView = view
            self.panel = panel
            place()
            panel.fade(in: 0.3)
        }
        tokens = [model.objectWillChange.receive(on: DispatchQueue.main).throttle(for: .milliseconds(120), scheduler: DispatchQueue.main, latest: true).sink { [weak self] _ in self?.look() },
                  NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification).sink { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self?.place() } }]
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.look() }
        timer?.tolerance = 20
        look()
    }

    private func place() {
        guard let panel, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        let top = screen.frame.maxY - max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY), notch = screen.auxiliaryTopRightArea.map { $0.minX } ?? screen.frame.midX + 90
        panel.setFrameOrigin(NSPoint(x: notch - 40, y: top - 22))
    }

    private func look() {
        guard let model = Toolbox.shared.model, let panel else { return }
        // The island takes its place while it's open.
        let away = model.isOpen || model.peek != nil || BreakKeeper.isFullScreen
        if away != (panel.alphaValue == 0) { NSAnimationContext.runAnimationGroup { $0.duration = 0.15; panel.animator().alphaValue = away ? 0 : 1 }; panel.ignoresMouseEvents = away }
        let hour = Calendar.current.component(.hour, from: Date()), idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        show(idle > 240 || hour < 6 ? "sleep" : model.media.isPlaying ? "dance" : "sit")
    }

    private func show(_ new: String) {
        guard new != mood else { return }
        mood = new
        sprite.removeAllAnimations()
        let frames = PetArt.frames(kind, new)
        sprite.contents = frames.first
        guard frames.count > 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let turn = CAKeyframeAnimation(keyPath: "contents")
        turn.values = frames + [frames[0]]
        // Mostly still, with a blink or a flick of the tail now and then.
let pauses: [Double] = [0, 0.72, 0.76, 0.96]
        let times: [Double] = new == "sit" ? pauses + [1] : (0...frames.count).map { Double($0) / Double(frames.count) }
        turn.keyTimes = times.map { NSNumber(value: $0) }
        turn.calculationMode = .discrete
        turn.duration = ["sit": 5.5, "dance": 0.9, "sleep": 2.8][new] ?? 1
        turn.repeatCount = .infinity
        sprite.add(turn, forKey: "pet")
    }

    private func pet() {
        let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
        hop.values = [0, 5, 0, 3, 0]
        hop.duration = 0.5
        sprite.add(hop, forKey: "hop")
        mood = ""
        show("sit")
        Toolbox.shared.say("heart.fill", ["Purr", "That’s nice", "Again!", "Mew"].randomElement()!, for: 1.2)
    }

    private final class PetView: NSView {
        var onPet: () -> Void = {}
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { onPet() }
    }
}

enum PetArt {
    static let kinds = [("cat", "Cat"), ("dog", "Dog"), ("ghost", "Ghost")]

    /// Each letter is a pixel: # the body, o darker, w white, k eyes, p pink, . nothing.
    private static let art: [String: [String]] = [
        "cat": [".#...#.........", ".##.##........#.", ".#####.......##", ".#k#k#......##.", ".##p##..###.#..", "..#########.#..", "..##########...", "..##########...", "..##.##.##.#...", "..##.##.##.#..."],
        "dog": ["...............", ".oo###oo.......", ".oo###oo......#", ".o#k#k#o.....#.", "..#####..######", "..##k###########", "...wwww#######.", "....##########.", "....##.##.####.", "....oo.oo.oo.oo"],
        "ghost": ["....#####......", "...#######.....", "..#########....", "..##k###k##....", "..##k###k##....", "..#########....", "..###ppp###....", "..#########....", "..#########....", "..#.##.##.#...."]
    ]
    private static let colours: [String: NSColor] = ["cat": NSColor(srgbRed: 0.96, green: 0.62, blue: 0.28, alpha: 1), "dog": NSColor(srgbRed: 0.80, green: 0.58, blue: 0.38, alpha: 1), "ghost": NSColor(srgbRed: 0.93, green: 0.93, blue: 0.99, alpha: 1)]

    static func frames(_ kind: String, _ mood: String) -> [CGImage] {
        let base = art[kind] ?? art["cat"]!, closed = base.map { $0.replacingOccurrences(of: "k", with: "o") }
        switch mood {
        case "sleep": return [draw(closed, kind, down: 2), draw(closed, kind, down: 3)].compactMap { $0 }
        case "dance": return [draw(base, kind, down: 0), draw(closed, kind, down: 1), draw(base, kind, down: 0), draw(base, kind, down: 1)].compactMap { $0 }
        default: return [draw(base, kind, down: 1), draw(closed, kind, down: 1), draw(base, kind, down: 1), draw(base, kind, down: 0)].compactMap { $0 }
        }
    }

    private static func draw(_ rows: [String], _ kind: String, down: Int) -> CGImage? {
        guard let context = CGContext(data: nil, width: 16, height: 13, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let body = colours[kind] ?? .orange
        // (Feet stay where they are; only the rest sinks when it breathes.)
        for (y, row) in rows.enumerated() { for (x, letter) in row.enumerated() where x < 16 {
            let colour: NSColor? = ["#": body, "o": body.blended(withFraction: 0.45, of: .black) ?? body, "w": .white, "k": .black, "p": NSColor(srgbRed: 1, green: 0.55, blue: 0.62, alpha: 1)][letter] ?? nil
            guard let colour else { continue }
            context.setFillColor(colour.cgColor)
            let sink = y < rows.count - 2 ? down : 0
            context.fill(CGRect(x: x, y: rows.count - 1 - y - sink + 1, width: 1, height: 1))
        } }
        return context.makeImage()
    }
}
