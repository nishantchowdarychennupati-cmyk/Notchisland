import AppKit
import SwiftUI

/// Builds everything once, out of sight, a little after launch: the open island first, then Search, then each module.
///
/// The first time SwiftUI meets a view it has a lot to set up: symbols, fonts, icons, its own type information.
/// Left until you open it, that shows as a hitch in the middle of the animation.
final class TabWarmer {
    private let model: IslandModel
    private var steps: [(name: String, work: () -> Void)] = []
    private var stage: NSWindow?
    private var waited = 0
    /// (For tests: defaults write local.notchisland.app tellTimes -bool YES)
    private let tellsTimes = UserDefaults.standard.bool(forKey: "tellTimes")

    init(model: IslandModel) { self.model = model }

    func start(after delay: TimeInterval = 1.2) {
        // Those that would do something just by being there (the camera, a translation) are left alone.
        let safe: Set<IslandTab> = [.home, .controls, .shelf, .clipboard, .agenda, .timer, .system, .dashboard, .notes, .world, .capture, .teleprompter, .screenTime, .code, .actions, .convert, .terminal, .bluetooth, .apps]
        let model = self.model, prefs = model.prefs
        steps = [("island", { model.rehearse() }), ("search", { model.search.warmUp() })]
        for tab in prefs.enabledTabs where safe.contains(tab) { add(tab.rawValue) { ModuleContent(model: model, prefs: prefs, tab: tab) } }
        // Things that only show up later: files on the shelf, cards, the voice screen, the page of lyrics.
        add("song") { AlertCardView(model: model, prefs: prefs, peek: .track(title: "Title", artist: "Artist")) }
        add("notification") { AlertCardView(model: model, prefs: prefs, peek: .notification(title: "Title", body: "Text")) }
        add("assistant") { AssistantView(model: model) }
        add("files") { ShelfView(shelf: ShelfStore(sample: [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/etc/hosts")]), accent: .pink, isTargeted: false, model: model) }
        add("clip") { ClipCard(item: ClipItem(text: "Text", kind: .text), accent: .pink, copied: false, onCopy: {}) }
        add("lyrics") { FullLyrics(media: model.media, lines: [LyricLine(time: 0, text: "Words"), LyricLine(time: 9, text: "Words")], sweep: true) }
        next(in: delay)
    }

    private func add<V: View>(_ name: String, _ view: @escaping () -> V) {
        steps.append((name, { [weak self] in self?.build(AnyView(view())) }))
    }

    private func next(in delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.step() }
    }

    /// No key and no movement for a moment. (What's moving could be on its way to the notch.)
    private var isQuiet: Bool { CGEventType(rawValue: ~0).map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > 0.4 } ?? true }

    private func step() {
        guard !steps.isEmpty else {
            stage = nil
            return
        }
        // Never while there's something to see.
        guard !model.isOpen, !model.isHovering, !model.isNear, !model.search.state.isShown, model.peek == nil, !model.power.isScreenAsleep else { return next(in: 1.5) }
        // (Somebody who never stops typing gets it anyway, one step every ten seconds.)
        if !isQuiet, waited < 40 {
            waited += 1
            return next(in: 0.25)
        }
        waited = 0
        let step = steps.removeFirst(), began = ProcessInfo.processInfo.systemUptime
        autoreleasepool { step.work() }
        if tellsTimes { print("warmed \(step.name) in \(Int((ProcessInfo.processInfo.systemUptime - began) * 1000)) ms"); fflush(stdout) }
        next(in: 0.3)
    }

    private func build(_ content: AnyView) {
        let size = model.stage(for: .controls).size
        let view = content
            .frame(width: size.width, height: size.height)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .environment(\.isRehearsal, true)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        let window = stage ?? NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        stage = window
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        if let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) { host.cacheDisplay(in: host.bounds, to: picture) }
        window.contentView = nil
    }
}

private struct IsRehearsalKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// The view is being built out of sight to warm it up, so it shouldn't start any work of its own.
    var isRehearsal: Bool {
        get { self[IsRehearsalKey.self] }
        set { self[IsRehearsalKey.self] = newValue }
    }
}
