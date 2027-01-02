import AppKit
import ApplicationServices
import SwiftUI

/// A way of working: which apps are open, where their windows are, and what the sound goes to.
struct Workspace: Codable, Equatable, Identifiable {
    struct Place: Codable, Equatable {
        var app: String
        var title: String
        var frame: CGRect
        /// The screen it was on, to find the same spot on another.
        var screen: CGRect
    }
    var id = UUID()
    var name: String
    var symbol = "macwindow.on.rectangle"
    var places: [Place] = []
    /// Apps that are opened without a window being put anywhere.
    var apps: [String] = []
    /// Of Shortcuts: for a Focus, or anything else.
    var shortcut = ""
    var output = ""
    var input = ""
    var hidesOthers = true

    static let symbols = ["macwindow.on.rectangle", "hammer.fill", "paintbrush.fill", "book.fill", "video.fill", "gamecontroller.fill", "music.note", "house.fill", "briefcase.fill", "graduationcap.fill"]
    var all: [String] { var seen = Set<String>(); return (places.map(\.app) + apps).filter { seen.insert($0).inserted } }
}

/// Where a window goes when the screens aren't the same any more.
enum Spot {
    static func fit(_ frame: CGRect, from old: CGRect, to screens: [CGRect]) -> CGRect {
        guard let main = screens.first, old.width > 0, old.height > 0 else { return frame }
        if screens.contains(where: { $0 == old }) { return frame }
        // The same part of whichever screen is most like it.
        let new = screens.min { abs($0.width - old.width) + abs($0.minX - old.minX) < abs($1.width - old.width) + abs($1.minX - old.minX) } ?? main
        let w = min(frame.width, new.width), h = min(frame.height, new.height - 30)
        let x = new.minX + (frame.minX - old.minX) / max(old.width - frame.width, 1) * (new.width - w), y = new.minY + (frame.minY - old.minY) / max(old.height - frame.height, 1) * (new.height - h)
        return CGRect(x: min(max(x, new.minX), new.maxX - w), y: min(max(y, new.minY + 30), new.maxY - h), width: w, height: h).integral
    }
}

enum WorkspaceKeeper {
    private static let queue = DispatchQueue(label: "notchisland.workspaces", qos: .userInitiated)
    /// Counted from the top left, as windows are.
    static func screens() -> [CGRect] { NSScreen.screens.map { CGDisplayBounds($0.number) } }

    private static func windows(_ app: NSRunningApplication) -> [(window: AXUIElement, title: String, frame: CGRect)] {
        AX.list(AX.app(app.processIdentifier), kAXWindowsAttribute).compactMap { window in
            guard AX.text(window, kAXSubroleAttribute) == kAXStandardWindowSubrole as String, AX.value(window, kAXMinimizedAttribute) as? Bool != true, let frame = AX.frame(window) else { return nil }
            return (window, AX.text(window, kAXTitleAttribute) ?? "", frame)
        }
    }

    /// Writes down what's open now.
    static func capture(_ name: String, over old: Workspace? = nil, then: @escaping (Workspace) -> Void) {
        guard Toolbox.shared.mayReachApps() else { return }
        let screens = screens(), apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden && $0 != .current && $0.bundleIdentifier != nil }
        queue.async {
            var made = old ?? Workspace(name: name)
            made.places = apps.flatMap { app in
                windows(app).prefix(12).map { item in
                    let middle = CGPoint(x: item.frame.midX, y: item.frame.midY)
                    return Workspace.Place(app: app.bundleIdentifier!, title: item.title, frame: item.frame, screen: screens.first { $0.contains(middle) } ?? screens.first ?? .zero)
                }
            }
            made.output = InputLock.current(input: false)
            made.input = InputLock.current(input: true)
            DispatchQueue.main.async { then(made) }
        }
    }

    static func open(_ space: Workspace) {
        guard Toolbox.shared.mayReachApps() else { return }
        Toolbox.shared.say(space.symbol, space.name)
        let wanted = space.all, screens = screens()
        for id in wanted {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            let setup = NSWorkspace.OpenConfiguration()
            setup.activates = id == wanted.first
            NSWorkspace.shared.openApplication(at: url, configuration: setup)
        }
        if space.hidesOthers {
            for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app != .current && !wanted.contains(app.bundleIdentifier ?? "") { app.hide() }
        }
        if !space.shortcut.isEmpty { Toolbox.shared.model?.shortcuts.run(space.shortcut) }
        queue.async {
            if !space.output.isEmpty { InputLock.makeDefault(space.output, input: false) }
            if !space.input.isEmpty { InputLock.makeDefault(space.input, input: true) }
            // Apps take their time to open, so each gets its windows put in place as soon as it has them.
            var left = Dictionary(grouping: space.places, by: \.app)
            let latest = Date().addingTimeInterval(20)
            while !left.isEmpty, Date() < latest {
                for (id, places) in left {
                    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first, app.isFinishedLaunching else { continue }
                    var open = windows(app)
                    guard open.count >= places.count || Date() > latest.addingTimeInterval(-14) && !open.isEmpty else { continue }
                    for place in places {
                        // The window of the same name, or else the next one.
                        guard let i = open.firstIndex(where: { $0.title == place.title }) ?? open.indices.first else { break }
                        AX.place(open.remove(at: i).window, Spot.fit(place.frame, from: place.screen, to: screens))
                    }
                    left[id] = nil
                }
                Thread.sleep(forTimeInterval: 0.3)
            }
        }
    }
}

/// Every window goes back to where it was with these screens: unplug the MacBook from its desk and plug it in again.
final class WindowLayouts {
    private struct Seen { var pid: pid_t; var frame: CGRect }
    private var known: [String: [CGWindowID: Seen]] = [:]
    private var tokens: [NSObjectProtocol] = []
    private var isSettling = false
    private var wait: DispatchWorkItem?
    private var last = ""
    private let queue = DispatchQueue(label: "notchisland.layouts", qos: .utility)

    private static let number: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self) }

    /// The screens that are plugged in, and how they stand.
    private static func desk() -> String {
        NSScreen.screens.map { let b = CGDisplayBounds($0.number); return "\(CGDisplayVendorNumber($0.number))-\(CGDisplayModelNumber($0.number))-\(CGDisplaySerialNumber($0.number)):\(Int(b.minX)),\(Int(b.minY)),\(Int(b.width))x\(Int(b.height))" }.sorted().joined(separator: "|")
    }

    func setOn(_ on: Bool) {
        guard on == tokens.isEmpty else { return }
        tokens.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        tokens = []
        guard on, OtherApps.areAllowed else { return }
        last = Self.desk()
        tokens = [NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.noteSoon() },
                  NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.noteSoon() },
                  NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.changed() }]
        noteSoon()
    }

    private func noteSoon() {
        wait?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isSettling else { return }
            let desk = self.last
            self.queue.async {
                let all = Self.read()
                DispatchQueue.main.async { if !self.isSettling, desk == Self.desk() { self.known[desk, default: [:]].merge(all) { $1 } } }
            }
        }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private static func read() -> [CGWindowID: Seen] {
        var all: [CGWindowID: Seen] = [:]
        for window in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard (window[kCGWindowLayer as String] as? Int) == 0, let id = window[kCGWindowNumber as String] as? CGWindowID, let pid = window[kCGWindowOwnerPID as String] as? pid_t,
                  let box = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: box), frame.width > 80 else { continue }
            all[id] = Seen(pid: pid, frame: frame)
        }
        return all
    }

    private func changed() {
        isSettling = true
        wait?.cancel()
        // macOS moves windows about for a while itself.
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let desk = Self.desk()
            defer { self.isSettling = false; self.noteSoon() }
            guard desk != self.last else { return }
            self.last = desk
            guard let places = self.known[desk], !places.isEmpty else { return }
            self.queue.async { Self.restore(places) }
        }
        wait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    private static func restore(_ places: [CGWindowID: Seen]) {
        guard let number else { return }
        let now = read()
        for (pid, windows) in Dictionary(grouping: places, by: { $0.value.pid }) {
            // (Apps whose windows are all where they were aren't bothered.)
            guard windows.contains(where: { now[$0.key].map(\.frame) != $0.value.frame }) else { continue }
            let all = Dictionary(windows.map { ($0.key, $0.value.frame) }) { $1 }
            for window in AX.list(AX.app(pid), kAXWindowsAttribute) {
                var id = CGWindowID(0)
                guard number(window, &id) == .success, let frame = all[id], now[id]?.frame != frame else { continue }
                AX.place(window, frame)
            }
        }
    }
}
