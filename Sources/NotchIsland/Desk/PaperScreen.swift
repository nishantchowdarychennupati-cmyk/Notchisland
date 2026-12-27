import AppKit
import Combine

/// Lays a sheet of paper over the screen: grain, a little warmth, less glare. It's one still picture that the window
/// server blends in, so it costs nothing while it's there. Clicks and typing go straight through.
final class PaperScreen: ObservableObject {
    static let shared = PaperScreen()

    @Published var s: PaperSettings { didSet { if s != oldValue { save(); update() } } }
    /// The paper lying there now, if any.
    @Published private(set) var showing: PaperKind?
    @Published private(set) var snoozedUntil: Date?
    /// Why there's none right now although it's on.
    @Published private(set) var resting: String?

    private final class Sheet {
        let panel: NSPanel, paper = CALayer(), warmth = CALayer(), veil = CALayer()
        var key = ""
        init(_ panel: NSPanel) { self.panel = panel }
    }
    private var sheets: [String: Sheet] = [:]
    private var made: [String: CGImage] = [:]
    private var pluggedIn = true, front = "", isFilm = false, isLocked = false
    private var sun: (rise: Int, set: Int)?
    private var clock: Timer?, saving: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = [], cancellables = Set<AnyCancellable>()
    private let queue = DispatchQueue(label: "notchisland.paper", qos: .userInitiated)

    private init() { s = PaperSettings.read(UserDefaults.standard.data(forKey: "paperSettings")) }

    private func save() {
        saving?.cancel()
        let work = DispatchWorkItem { [weak self] in if let self, let data = try? JSONEncoder().encode(self.s) { UserDefaults.standard.set(data, forKey: "paperSettings") } }
        saving = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }
    func saveNow() { saving?.cancel(); if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: "paperSettings") } }

    /// Watches what decides whether the paper lies there. Everything is announced by macOS; nothing is polled.
    func start(battery: BatteryMonitor, weather: WeatherService) {
        front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? ""
        pluggedIn = !battery.hasBattery || battery.isPluggedIn
        battery.$isPluggedIn.receive(on: DispatchQueue.main).sink { [weak self, weak battery] on in self?.pluggedIn = on || battery?.hasBattery == false; self?.update() }.store(in: &cancellables)
        weather.objectWillChange.debounce(for: .seconds(2), scheduler: DispatchQueue.main).sink { [weak self, weak weather] _ in self?.learnSun(weather) }.store(in: &cancellables)
        learnSun(weather)
        let desk = NSWorkspace.shared.notificationCenter, all = DistributedNotificationCenter.default(), here = NotificationCenter.default
        observers.append(desk.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.front = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier ?? ""
            self?.update()
        })
        observers.append(desk.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            // (The menu bar takes a moment to leave.)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.update() }
        })
        observers.append(desk.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.update(again: true) })
        observers.append(here.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.update(again: true) })
        observers.append(all.addObserver(forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self?.update() }
        })
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            observers.append(all.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in self?.isLocked = locked; self?.update() })
        }
        update()
    }

    private func learnSun(_ weather: WeatherService?) {
        guard let at = weather?.coordinate, let today = SkyMath.sun(on: Date(), latitude: at.latitude, longitude: at.longitude) else { return }
        func minute(_ d: Date) -> Int { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return (c.hour ?? 0) * 60 + (c.minute ?? 0) }
        sun = (minute(today.rise), minute(today.set))
        if s.on && s.hasNight && s.change == .sun { update() }
    }

    static var isDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    /// The paper for this time of day.
    var current: PaperKind {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return s.isNight(minute: (c.hour ?? 0) * 60 + (c.minute ?? 0), isDark: Self.isDark, sun: sun) ? s.night : s.paper
    }

    /// Chooses the paper you'd see now.
    func choose(_ kind: PaperKind) { if s.hasNight && current == s.night && s.night != s.paper { s.night = kind } else { s.paper = kind } }

    func toggle() {
        if snoozedUntil != nil { snoozedUntil = nil; if !s.on { s.on = true } else { update() } } else { s.on.toggle() }
    }

    func snooze(minutes: Int?) {
        snoozedUntil = minutes.map { Date().addingTimeInterval(Double($0) * 60) }
        update()
    }

    // MARK: Whether

    private func reasonToRest() -> String? {
        if let until = snoozedUntil {
            if until > Date() { return "Snoozed until \(until.formatted(date: .omitted, time: .shortened))" }
            snoozedUntil = nil
        }
        if isLocked { return "The screen is locked" }
        if s.restsOnBattery && !pluggedIn { return "On battery" }
        if !s.allows(app: front) { return s.rule == .only ? "Only in the apps you chose" : "Off in this app" }
        // Films keep the display awake, and fill it.
        if s.restsInFilms, IdleMonitor.somethingKeepsDisplayAwake, BreakKeeper.isFullScreen { return "During a film" }
        return nil
    }

    func update(again: Bool = false) {
        let why = s.on ? reasonToRest() : nil, kind = s.on && why == nil ? current : nil
        if resting != why { resting = why }
        if showing != kind { showing = kind }
        // A clock only while something hangs on the time.
        let needsClock = s.on && (snoozedUntil != nil || s.hasNight && s.change != .appearance)
        if needsClock != (clock != nil) {
            clock?.invalidate(); clock = nil
            if needsClock {
                let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.update() }
                t.tolerance = 5
                RunLoop.main.add(t, forMode: .common)
                clock = t
            }
        }
        guard let kind else { return away(sheets) }
        var used = Set<String>()
        for screen in NSScreen.screens where !s.hiddenDisplays.contains(screen.localizedName) {
            let id = "\(screen.displayID)"
            used.insert(id)
            lay(kind, on: screen, id, again: again)
        }
        away(sheets.filter { !used.contains($0.key) })
    }

    private func away(_ gone: [String: Sheet]) {
        for (id, sheet) in gone {
            sheets[id] = nil
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; sheet.panel.animator().alphaValue = 0 }, completionHandler: { sheet.panel.orderOut(nil) })
        }
        if sheets.isEmpty { made = [:] }
    }

    // MARK: The sheet

    private func lay(_ kind: PaperKind, on screen: NSScreen, _ id: String, again: Bool) {
        let dark = Self.isDark, sheet = sheets[id] ?? sheetFor(screen), isNew = sheets[id] == nil
        sheets[id] = sheet
        if sheet.panel.frame != screen.frame { sheet.panel.setFrame(screen.frame, display: true) }
        let kinds: NSWindow.SharingType = s.hiddenFromPictures ? .none : .readOnly
        if sheet.panel.sharingType != kinds { sheet.panel.sharingType = kinds }
        CATransaction.begin()
        CATransaction.setAnimationDuration(isNew ? 0 : 0.3)
        sheet.paper.opacity = Float(s.strength(kind, dark: dark))
        sheet.warmth.opacity = Float(s.warmth * 0.24)
        sheet.veil.opacity = Float(s.softness * 0.22)
        CATransaction.commit()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for part in [sheet.paper, sheet.warmth, sheet.veil] { part.frame = CGRect(origin: .zero, size: screen.frame.size) }
        CATransaction.commit()
        let key = "\(kind.rawValue)|\(dark)|\(screen.backingScaleFactor)|\(s.grain)"
        if key != sheet.key || again {
            sheet.key = key
            paper(kind, dark: dark) { [weak sheet, weak self] image in
                guard let self, let sheet, sheet.key == key else { return }
                // One pixel of paper for one of the screen, unless you like it larger.
                let points = CGFloat(PaperMill.side) / screen.backingScaleFactor * CGFloat(self.s.grain)
                if sheet.paper.backgroundColor != nil { let t = CATransition(); t.duration = 0.45; sheet.paper.add(t, forKey: "change") }
                CATransaction.begin(); CATransaction.setDisableActions(true)
                sheet.paper.backgroundColor = NSColor(patternImage: NSImage(cgImage: image, size: NSSize(width: points, height: points))).cgColor
                CATransaction.commit()
                // (Not "is it new": change the paper while the first is still being made and it's no longer new, but
                // nobody has put it on the screen yet either.)
                if !sheet.panel.isVisible { sheet.panel.orderFrontRegardless(); NSAnimationContext.runAnimationGroup { $0.duration = 0.45; sheet.panel.animator().alphaValue = 1 } }
            }
        }
        if again { sheet.panel.orderFrontRegardless() }
    }

    private func paper(_ kind: PaperKind, dark: Bool, _ done: @escaping (CGImage) -> Void) {
        let key = "\(kind.rawValue)\(dark)"
        if let known = made[key] { return done(known) }
        queue.async { [weak self] in
            guard let image = Self.picture(kind, dark: dark) else { return }
            DispatchQueue.main.async { if (self?.made.count ?? 0) > 3 { self?.made = [:] }; self?.made[key] = image; done(image) }
        }
    }

    static func picture(_ kind: PaperKind, dark: Bool, side: Int = PaperMill.side) -> CGImage? {
        guard let data = CGDataProvider(data: Data(PaperMill.sheet(kind, dark: dark, side: side)) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private func sheetFor(_ screen: NSScreen) -> Sheet {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        (panel.isOpaque, panel.backgroundColor, panel.hasShadow, panel.ignoresMouseEvents, panel.isReleasedWhenClosed, panel.hidesOnDeactivate, panel.alphaValue) = (false, .clear, false, true, false, false, 0)
        // Over menus too: a menu on bare glass in the middle of a sheet of paper would jump out.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.popUpMenuWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size)), sheet = Sheet(panel)
        view.wantsLayer = true
        panel.contentView = view
        sheet.warmth.backgroundColor = CGColor(red: 1, green: 0.62, blue: 0.22, alpha: 1)
        sheet.veil.backgroundColor = CGColor(gray: 0.55, alpha: 1)
        for part in [sheet.veil, sheet.warmth, sheet.paper] { view.layer?.addSublayer(part) }
        return sheet
    }
}
