import AppKit
import SwiftUI

/// A large floating preview that appears when you rest the pointer on a file in the shelf or a basket:
/// a big thumbnail with the name and size, or the first items inside a folder.
final class HoverPeek {
    static let shared = HoverPeek()

    private var panel: NSPanel?
    private var pending: DispatchWorkItem?
    private var currentURL: URL?

    private init() {
        // A menu is what you want to see now, not the preview behind it.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in self?.hide() }
    }

    /// Files that come to lie under a pointer that hasn't moved since you let something go aren't what you're looking at.
    func rest() {
        pending?.cancel()
        restingPlace = NSEvent.mouseLocation
    }
    private var restingPlace: NSPoint?

    /// Shows the preview for `url` after a short rest (so moving across items doesn't flash previews).
    func hovering(_ url: URL?) {
        pending?.cancel()
        guard let url, Preferences.shared.hoverPeek else { return hide() }
        if let place = restingPlace {
            let now = NSEvent.mouseLocation
            guard hypot(now.x - place.x, now.y - place.y) > 12 else { return }
            restingPlace = nil
        }
        guard url != currentURL || !(panel?.isVisible ?? false) else { return }
        let work = DispatchWorkItem { [weak self] in self?.show(url) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    func hide() {
        pending?.cancel()
        currentURL = nil
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak panel] in panel?.orderOut(nil) })
    }

    private func show(_ url: URL) {
        currentURL = url
        guard ShelfStore.isFolder(url) else { return show(url, holding: nil) }
        // (A folder can hold thousands of files, or be on another computer: it's read first, and shown then.)
        DispatchQueue.global(qos: .userInitiated).async {
            let all = ShelfStore.contents(of: url)
            DispatchQueue.main.async { [weak self] in
                guard let self, currentURL == url else { return }
                show(url, holding: all)
            }
        }
    }

    private func show(_ url: URL, holding: [URL]?) {
        let panel = self.panel ?? makePanel()
        let host = NSHostingView(rootView: HoverPeekView(url: url, holding: holding))
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        // Below and right of the pointer, kept on screen.
        let mouse = NSEvent.mouseLocation
        var origin = NSPoint(x: mouse.x + 14, y: mouse.y - size.height - 14)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 6), f.maxX - size.width - 6)
            origin.y = min(max(origin.y, f.minY + 6), f.maxY - size.height - 6)
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 1
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 4)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        self.panel = panel
        return panel
    }
}

private struct HoverPeekView: View {
    let url: URL
    /// What's in it, if it's a folder.
    let holding: [URL]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let holding {
                folder(holding.prefix(12))
            } else {
                FileThumbnail(url: url, size: 220)
                    .frame(width: 220, height: 220)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                Text(details)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .frame(width: 220, alignment: .leading)
        }
        .padding(12)
        .foregroundStyle(.white)
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
        .fixedSize()
    }

    private func folder(_ items: ArraySlice<URL>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if items.isEmpty {
                Text("Empty folder — drop files onto it")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    .frame(width: 220, height: 60)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(50), spacing: 6), count: 4), spacing: 6) {
                ForEach(items, id: \.self) { item in
                    VStack(spacing: 2) {
                        FileThumbnail(url: item, size: 36)
                        Text(item.lastPathComponent).font(.system(size: 8)).lineLimit(1).frame(width: 50)
                    }
                }
            }
            .frame(width: 220, alignment: .leading)
        }
    }

    private var details: String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey])
        var parts: [String] = []
        if holding == nil, let type = values?.localizedTypeDescription { parts.append(type) }
        if let holding {
            parts.append(holding.count == 1 ? "1 item" : "\(holding.count.formatted()) items")
        } else if let size = values?.fileSize {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
        }
        if let date = values?.contentModificationDate {
            parts.append(date.formatted(date: .abbreviated, time: .shortened))
        }
        return parts.joined(separator: " · ")
    }
}
