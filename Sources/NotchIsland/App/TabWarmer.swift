import AppKit
import SwiftUI

/// Builds each tab once, out of sight, a little after launch.
///
/// The first time SwiftUI meets a view it has a lot to set up: symbols, fonts, icons, its own type information.
/// Left until you open the tab, that shows as a hitch in the middle of the animation.
final class TabWarmer {
    private let model: IslandModel
    private var waiting: [() -> AnyView] = []
    private var stage: NSWindow?

    init(model: IslandModel) { self.model = model }

    func start(after delay: TimeInterval = 4) {
        // Those that would do something just by being there (the camera, a translation) are left alone.
        let safe: Set<IslandTab> = [.home, .controls, .shelf, .clipboard, .agenda, .timer, .system, .dashboard, .notes, .world, .capture, .teleprompter, .screenTime, .code, .actions, .convert, .terminal, .bluetooth, .apps]
        let model = self.model, prefs = model.prefs
        waiting = prefs.enabledTabs.filter(safe.contains).map { tab in { AnyView(ModuleContent(model: model, prefs: prefs, tab: tab)) } }
        // Things that only show up later: files on the shelf, cards, the voice screen, the page of lyrics.
        waiting += [
            { AnyView(AlertCardView(model: model, prefs: prefs, peek: .track(title: "Title", artist: "Artist"))) },
            { AnyView(AlertCardView(model: model, prefs: prefs, peek: .notification(title: "Title", body: "Text"))) },
            { AnyView(AssistantView(model: model)) },
            { AnyView(ShelfView(shelf: ShelfStore(sample: [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: "/etc/hosts")]),
                                accent: .pink, isTargeted: false, model: model)) },
            { AnyView(ClipCard(item: ClipItem(text: "Text", kind: .text), accent: .pink, copied: false, onCopy: {})) },
            { AnyView(FullLyrics(media: model.media, lines: [LyricLine(time: 0, text: "Words"), LyricLine(time: 9, text: "Words")], sweep: true)) }
        ]
        next(in: delay)
    }

    private func next(in delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.step() }
    }

    private func step() {
        guard !waiting.isEmpty else {
            stage = nil
            return
        }
        // Never while there's something to see.
        guard !model.isOpen, !model.isHovering, !model.isNear, !model.search.state.isShown, model.peek == nil, !model.power.isScreenAsleep else { return next(in: 1.5) }
        let build = waiting.removeFirst()
        autoreleasepool {
            let size = model.stage(for: .controls).size
            let view = build()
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
        next(in: 0.4)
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
