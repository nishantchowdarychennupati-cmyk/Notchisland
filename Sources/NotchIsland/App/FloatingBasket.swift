import AppKit
import SwiftUI

/// A floating drop basket, summoned by shaking the pointer while dragging files.
///
/// Drag files out of any app, give the mouse a quick left-right shake and a basket appears right under
/// the pointer. Drop into it, carry on working, and later drag everything out again (one by one or all at
/// once). It stays put until you empty it or close it, and can be moved anywhere by its handle.
final class FloatingBasket: ObservableObject {
    @Published private(set) var items: [URL] = []
    @Published var isTargeted = false

    private weak var model: IslandModel?
    private var panel: NSPanel?

    // Shake detection: direction reversals of the horizontal movement within a short window.
    private var lastPoint: NSPoint?
    private var lastDirection: CGFloat = 0
    private var travel: CGFloat = 0
    private var reversals: [Date] = []
    private var shownThisDrag = false

    init(model: IslandModel) {
        self.model = model
    }

    var isShowing: Bool { panel?.isVisible ?? false }

    // MARK: Drag tracking (fed by the island's global mouse monitor)

    func dragMoved(to point: NSPoint) {
        defer { lastPoint = point }
        guard !shownThisDrag, let last = lastPoint else { return }
        let dx = point.x - last.x
        guard abs(dx) > 0.5 else { return }
        let direction: CGFloat = dx > 0 ? 1 : -1
        if direction == lastDirection {
            travel += abs(dx)
            return
        }
        // A reversal only counts after a real stroke (ignores tiny tremors).
        if lastDirection != 0 && travel > sensitivityDistance {
            let now = Date()
            reversals = reversals.filter { now.timeIntervalSince($0) < 0.7 } + [now]
            if reversals.count >= 3 {
                shownThisDrag = true
                reversals.removeAll()
                show(at: point)
            }
        }
        lastDirection = direction
        travel = abs(dx)
    }

    func dragEnded() {
        lastPoint = nil
        lastDirection = 0
        travel = 0
        reversals.removeAll()
        shownThisDrag = false
        // Summoned but nothing dropped: tidy it away.
        if items.isEmpty && isShowing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, self.items.isEmpty else { return }
                self.hide()
            }
        }
    }

    private var sensitivityDistance: CGFloat {
        switch Preferences.shared.basketSensitivity {
        case 0: return 60   // firm shake
        case 2: return 18   // light shake
        default: return 32
        }
    }

    // MARK: Items

    func add(_ urls: [URL]) {
        for url in urls where !items.contains(url) { items.append(url) }
    }

    func remove(_ url: URL) { items.removeAll { $0 == url } }

    func replace(_ old: URL, with new: URL) {
        if let i = items.firstIndex(of: old) { items[i] = new }
    }

    func moveAllToShelf() {
        model?.shelf.add(items)
        items.removeAll()
        hide()
        model?.showPeek(.info(symbol: "tray.and.arrow.down.fill", text: "Moved to the shelf"), for: 2)
    }

    func clear() {
        items.removeAll()
        hide()
    }

    // MARK: Window

    func show(at point: NSPoint? = nil) {
        let panel = self.panel ?? makePanel()
        let size = panel.frame.size
        let at = point ?? NSEvent.mouseLocation
        var origin = NSPoint(x: at.x - size.width / 2, y: at.y - size.height / 2)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(at) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 8), f.maxX - size.width - 8)
            origin.y = min(max(origin.y, f.minY + 8), f.maxY - size.height - 8)
        }
        if !panel.isVisible || point != nil { panel.setFrameOrigin(origin) }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 0
        }, completionHandler: { panel.orderOut(nil) })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 220),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Not movable by background: that would steal drags meant to pull files out.
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        if let model {
            let host = NSHostingView(rootView: BasketView(basket: self, shelf: model.shelf, model: model))
            host.frame = panel.contentView?.bounds ?? .zero
            host.autoresizingMask = [.width, .height]
            panel.contentView = host
        }
        self.panel = panel
        return panel
    }
}

private struct BasketView: View {
    @ObservedObject var basket: FloatingBasket
    let shelf: ShelfStore
    let model: IslandModel

    private let columns = [GridItem(.adaptive(minimum: 70), spacing: 4)]

    var body: some View {
        VStack(spacing: 8) {
            header
            ZStack {
                if basket.items.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "basket.fill")
                            .font(.system(size: 28, weight: .medium))
                            .symbolEffect(.bounce, value: basket.isTargeted)
                        Text("Drop files here").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(basket.isTargeted ? 0.95 : 0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(basket.items, id: \.self) { url in
                                item(url).transition(.scale.combined(with: .opacity))
                            }
                        }
                        .padding(4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.3, dash: basket.items.isEmpty ? [6, 5] : []))
                    .foregroundStyle(basket.isTargeted ? Color.accentColor : .white.opacity(basket.items.isEmpty ? 0.3 : 0.08))
            )
            .onDrop(of: ShelfStore.acceptedTypes, isTargeted: $basket.isTargeted) { providers in
                guard ShelfStore.canLoad(providers) else { return false }
                ShelfStore.loadFiles(from: providers) { urls in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { basket.add(urls) }
                }
                return true
            }
        }
        .padding(10)
        .foregroundStyle(.white)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .scaleEffect(basket.isTargeted ? 1.03 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: basket.isTargeted)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "basket.fill").font(.system(size: 11, weight: .bold))
            Text(basket.items.isEmpty ? "Basket" : "\(basket.items.count) item\(basket.items.count == 1 ? "" : "s")")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            if !basket.items.isEmpty {
                Label("All", systemImage: "hand.draw.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    .overlay(DragAllHandle(urls: basket.items))
                    .help("Drag from here to drop every file at once")
                headerButton("tray.and.arrow.down.fill", help: "Move everything to the shelf") { basket.moveAllToShelf() }
                headerButton("doc.on.doc", help: "Copy all (paste with ⌘V)") { FileDrag.copy(basket.items) }
            }
            headerButton("xmark", help: "Close and empty the basket") { basket.clear() }
        }
        .foregroundStyle(.white.opacity(0.85))
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func item(_ url: URL) -> some View {
        VStack(spacing: 3) {
            FileThumbnail(url: url, size: 42)
            Text(url.lastPathComponent)
                .font(.system(size: 9, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 66)
        }
        .padding(4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { FileDrag.provider(for: url) }
        .contextMenu {
            FileActionsMenu(url: url, shelf: shelf, model: model, onRemove: {
                withAnimation { basket.remove(url) }
            }, removeTitle: "Remove from Basket")
        }
        .help(url.path)
    }
}
