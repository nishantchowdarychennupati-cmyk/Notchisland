import AppKit
import SwiftUI

/// Floating drop baskets, summoned by shaking the pointer while dragging files.
///
/// Drag files out of any app, give the mouse a quick left-right shake and a basket appears right under
/// the pointer. Shake again while your baskets are full and a new one in another colour appears, so
/// you can sort files for different jobs. Idle baskets shrink to a small pill and spring back open
/// when you hover them or drag something over them.
final class BasketManager {
    private(set) var baskets: [FloatingBasket] = []
    private weak var model: IslandModel?

    // Shake detection: direction reversals of the horizontal movement within a short window.
    private var lastPoint: NSPoint?
    private var lastDirection: CGFloat = 0
    private var travel: CGFloat = 0
    private var reversals: [Date] = []
    private var shownThisDrag = false

    static let palette: [NSColor] = [.systemBlue, .systemPink, .systemOrange, .systemGreen, .systemPurple, .systemTeal]

    init(model: IslandModel) {
        self.model = model
    }

    var isShowing: Bool { baskets.contains { $0.isShowing } }

    // MARK: Drag tracking (fed by the island's global mouse monitor)

    func dragMoved(to point: NSPoint) {
        defer { lastPoint = point }
        // Dragging over a collapsed basket opens it so you can drop in.
        baskets.forEach { $0.dragHover(at: point) }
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
                summon(at: point)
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
        baskets.forEach { $0.dragEnded() }
    }

    private var sensitivityDistance: CGFloat {
        switch Preferences.shared.basketSensitivity {
        case 0: return 60   // firm shake
        case 2: return 18   // light shake
        default: return 32
        }
    }

    // MARK: Baskets

    /// An empty basket if there is one, otherwise a new one in the next colour.
    private func summon(at point: NSPoint) {
        let basket = baskets.first { $0.items.isEmpty } ?? makeBasket()
        basket.show(at: point)
    }

    @discardableResult
    func newBasket(at point: NSPoint? = nil) -> FloatingBasket {
        let basket = makeBasket()
        basket.show(at: point ?? offsetPoint())
        return basket
    }

    private func makeBasket() -> FloatingBasket {
        let used = Set(baskets.map(\.colorIndex))
        let index = (0..<Self.palette.count).first { !used.contains($0) } ?? baskets.count % Self.palette.count
        let basket = FloatingBasket(manager: self, model: model, colorIndex: index)
        baskets.append(basket)
        return basket
    }

    /// New baskets opened from a button step down from the last one so they don't stack exactly.
    private func offsetPoint() -> NSPoint {
        if let last = baskets.last(where: { $0.isShowing }), let frame = last.frame {
            return NSPoint(x: frame.midX + 30, y: frame.midY - 30)
        }
        return NSEvent.mouseLocation
    }

    /// Adds files to the most recent basket (Finder service, "Move to Basket").
    func add(_ urls: [URL]) {
        let basket = baskets.last { $0.isShowing } ?? baskets.first ?? makeBasket()
        basket.add(urls)
        basket.show()
    }

    func show() { (baskets.last { $0.isShowing } ?? baskets.first ?? makeBasket()).show() }

    /// ⌃⌥B: show every basket that has something in it, or hide them all if they're up.
    func toggleAll() {
        let full = baskets.filter { !$0.items.isEmpty }
        if full.contains(where: { $0.isShowing && !$0.isCollapsed }) {
            full.forEach { $0.hide() }
        } else if full.isEmpty {
            newBasket(at: NSEvent.mouseLocation)
        } else {
            full.forEach { $0.show(); $0.expand() }
        }
    }

    func close(_ basket: FloatingBasket) {
        basket.hide()
        if baskets.count > 1 { baskets.removeAll { $0 === basket } }
    }
}

final class FloatingBasket: ObservableObject {
    @Published private(set) var items: [URL] = []
    @Published var isTargeted = false
    @Published private(set) var isCollapsed = false

    let colorIndex: Int
    var color: Color { Color(nsColor: BasketManager.palette[colorIndex % BasketManager.palette.count]) }
    var name: String { ["Blue", "Pink", "Orange", "Green", "Purple", "Teal"][colorIndex % 6] }

    private weak var manager: BasketManager?
    private weak var model: IslandModel?
    private var panel: NSPanel?
    private var collapseWork: DispatchWorkItem?
    private var isHovered = false
    /// On its way out; it may still be called back.
    private var isLeaving = false

    static let fullSize = NSSize(width: 280, height: 220)
    static let pillSize = NSSize(width: 70, height: 70)

    init(manager: BasketManager, model: IslandModel?, colorIndex: Int) {
        self.manager = manager
        self.model = model
        self.colorIndex = colorIndex
    }

    var isShowing: Bool { !isLeaving && (panel?.isVisible ?? false) }
    var frame: NSRect? { panel?.frame }

    // MARK: Items

    func add(_ urls: [URL]) {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.7)) {
            for url in urls where !items.contains(url) { items.append(url) }
        }
        scheduleCollapse()
    }

    func remove(_ url: URL) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { items.removeAll { $0 == url } }
    }

    func replace(_ old: URL, with new: URL) {
        if let i = items.firstIndex(of: old) { items[i] = new }
    }

    func moveAllToShelf() {
        model?.shelf.add(items)
        items.removeAll()
        manager?.close(self)
        model?.showPeek(.info(symbol: "tray.and.arrow.down.fill", text: "Moved to the shelf"), for: 2)
    }

    func clear() {
        items.removeAll()
        manager?.close(self)
    }

    // MARK: Collapse to a pill when idle

    func setHovered(_ hovered: Bool) {
        isHovered = hovered
        if hovered { expand() } else { scheduleCollapse() }
    }

    func expand() {
        collapseWork?.cancel()
        guard isCollapsed else { return }
        resize(collapsed: false)
    }

    private func scheduleCollapse() {
        collapseWork?.cancel()
        guard Preferences.shared.basketAutoCollapse, !items.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isHovered, !self.isTargeted, !self.items.isEmpty else { return }
            self.resize(collapsed: true)
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    /// Files dragged over a collapsed basket pop it open.
    func dragHover(at point: NSPoint) {
        guard isCollapsed, let frame = panel?.frame, frame.insetBy(dx: -12, dy: -12).contains(point) else { return }
        expand()
    }

    func dragEnded() {
        // Summoned but nothing dropped: tidy it away.
        if items.isEmpty && isShowing {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, self.items.isEmpty else { return }
                self.manager?.close(self)
            }
        } else {
            scheduleCollapse()
        }
    }

    private func resize(collapsed: Bool) {
        guard let panel else { return }
        let size = collapsed ? Self.pillSize : Self.fullSize
        let old = panel.frame
        // Grow and shrink around the same top-left corner so it doesn't jump.
        var frame = NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height)
        if let screen = panel.screen ?? NSScreen.main {
            let f = screen.visibleFrame
            frame.origin.x = min(max(frame.origin.x, f.minX + 8), f.maxX - size.width - 8)
            frame.origin.y = min(max(frame.origin.y, f.minY + 8), f.maxY - size.height - 8)
        }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { isCollapsed = collapsed }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.32
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            panel.animator().setFrame(frame, display: true)
        }
    }

    // MARK: Window

    func show(at point: NSPoint? = nil) {
        let panel = self.panel ?? makePanel()
        if isCollapsed { isCollapsed = false; panel.setContentSize(Self.fullSize) }
        let size = Self.fullSize
        let wasLeaving = isLeaving
        isLeaving = false
        if !panel.isVisible || wasLeaving || point != nil {
            let at = point ?? NSEvent.mouseLocation
            var origin = NSPoint(x: at.x - size.width / 2, y: at.y - size.height / 2)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(at) }) ?? NSScreen.main {
                let f = screen.visibleFrame
                origin.x = min(max(origin.x, f.minX + 8), f.maxX - size.width - 8)
                origin.y = min(max(origin.y, f.minY + 8), f.maxY - size.height - 8)
            }
            panel.setFrame(NSRect(origin: origin, size: size), display: true)
        }
        guard !panel.isVisible || wasLeaving else { return }
        // Pop in: grow from slightly smaller with a fade.
        if !wasLeaving { panel.alphaValue = 0 }
        let target = panel.frame
        panel.setFrame(target.insetBy(dx: target.width * 0.08, dy: target.height * 0.08), display: false)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.3, 0.4, 1)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    func hide() {
        collapseWork?.cancel()
        guard let panel, panel.isVisible, !isLeaving else { return }
        isLeaving = true
        HoverPeek.shared.hide()
        let frame = panel.frame
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            panel.animator().alphaValue = 0
            panel.animator().setFrame(frame.insetBy(dx: frame.width * 0.1, dy: frame.height * 0.1), display: true)
        }, completionHandler: { [weak self, weak panel] in
            // Asked for again while it was fading: it stays.
            if let self, !self.isLeaving { return }
            self?.isLeaving = false
            panel?.orderOut(nil)
            panel?.setFrame(frame, display: false)
            // A basket that won't be used again: its window and it hold on to each other otherwise.
            if let self, self.manager?.baskets.contains(where: { $0 === self }) == false {
                panel?.contentView = nil
                self.panel = nil
            }
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.fullSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.worksWhenModal = true
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Not movable by background: that would steal drags meant to pull files out (use the handle).
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        if let model {
            let host = IslandHostingView(rootView: BasketView(basket: self, shelf: model.shelf, model: model, manager: manager))
            // The window decides how big it is. Otherwise SwiftUI argues with it while it shrinks to a pill.
            host.sizingOptions = []
            host.frame = panel.contentView?.bounds ?? .zero
            host.autoresizingMask = [.width, .height]
            panel.contentView = host
        }
        self.panel = panel
        return panel
    }

    /// Moves the window by its grip (screen coordinates).
    func move(dx: CGFloat, dy: CGFloat) {
        guard let panel else { return }
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + dx, y: panel.frame.minY + dy))
    }
}

private struct BasketView: View {
    @ObservedObject var basket: FloatingBasket
    let shelf: ShelfStore
    let model: IslandModel
    let manager: BasketManager?
    @State private var lastMouse: NSPoint?

    private let columns = [GridItem(.adaptive(minimum: 70), spacing: 4)]

    var body: some View {
        ZStack {
            if basket.isCollapsed {
                pill.transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                full.transition(.scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onHover { basket.setHovered($0) }
        .onDrop(of: ShelfStore.acceptedTypes, isTargeted: $basket.isTargeted) { providers in
            guard ShelfStore.canLoad(providers) else { return false }
            ShelfStore.loadFiles(from: providers) { urls in basket.add(urls) }
            return true
        }
    }

    // MARK: Collapsed

    private var pill: some View {
        ZStack {
            GlassSurface(shape: Circle(), tint: basket.color)
            Circle().fill(basket.color.opacity(0.22))
            Circle().strokeBorder(basket.color.opacity(0.9), lineWidth: 2)
            VStack(spacing: 0) {
                Image(systemName: "basket.fill").font(.system(size: 18, weight: .semibold))
                Text("\(basket.items.count)").font(.system(size: 11, weight: .heavy)).monospacedDigit()
            }
            .foregroundStyle(.white)
        }
        .frame(width: 62, height: 62)
        .padding(4)
        .help("\(basket.name) basket — \(basket.items.count) item\(basket.items.count == 1 ? "" : "s"). Hover to open.")
    }

    // MARK: Expanded

    private var full: some View {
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
                                item(url).transition(.asymmetric(insertion: .dropIn, removal: .poof))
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
                    .foregroundStyle(basket.isTargeted ? basket.color : .white.opacity(basket.items.isEmpty ? 0.3 : 0.08))
            )
        }
        .padding(10)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background(GlassSurface(shape: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: basket.color))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(basket.color.opacity(basket.isTargeted ? 1 : 0), lineWidth: 1.5)
                .allowsHitTesting(false)
        )
        .scaleEffect(basket.isTargeted ? 1.03 : 1)
        .animation(.spring(response: 0.28, dampingFraction: 0.7), value: basket.isTargeted)
    }

    private var header: some View {
        HStack(spacing: 6) {
            // Grip: drag here to move the basket.
            Circle().fill(basket.color).frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.5))
            Text(basket.items.isEmpty ? "\(basket.name) Basket" : "\(basket.items.count) item\(basket.items.count == 1 ? "" : "s")")
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            if !basket.items.isEmpty {
                Label("All", systemImage: "hand.draw.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                    .overlay(DragAllHandle(urls: basket.items))
                    .help("Drag from here to drop every file at once")
                MenuButton { [
                    .item("Move All to Shelf") { basket.moveAllToShelf() },
                    .item("Copy All (paste with ⌘V)") { FileDrag.copy(basket.items) },
                    .item("AirDrop All") { shelf.airDrop(basket.items) },
                    .item("Compress All to Zip") { DropAction.perform(.zip, urls: basket.items, prefs: Preferences.shared, shelf: shelf) },
                    .divider,
                    .item("New Basket") { manager?.newBasket() },
                    .item("Clear Basket") { basket.clear() },
                ] } label: {
                    Image(systemName: "ellipsis").font(.system(size: 10, weight: .bold))
                        .frame(width: 22, height: 22).background(Circle().fill(.white.opacity(0.12)))
                }
                .buttonStyle(PressableStyle())
                .hint("What to do with all of them")
            } else {
                headerButton("plus", help: "Another basket in a new colour") { manager?.newBasket() }
            }
            headerButton("xmark", help: "Close and empty this basket") { basket.clear() }
        }
        .foregroundStyle(.white.opacity(0.85))
        .contentShape(Rectangle())
        // Drag the header to move the basket (screen-space deltas, so moving the window doesn't feed back).
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { _ in
                let mouse = NSEvent.mouseLocation
                if let last = lastMouse { basket.move(dx: mouse.x - last.x, dy: mouse.y - last.y) }
                lastMouse = mouse
            }
            .onEnded { _ in lastMouse = nil })
    }

    private func headerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .hint(help)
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
        .onHover { HoverPeek.shared.hovering($0 ? url : nil) }
        .parallaxTilt(9)
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag {
            HoverPeek.shared.hide()
            return FileDrag.provider(for: url)
        }
        .contextMenu {
            Menu("Move to Basket") {
                ForEach(manager?.baskets.filter { $0 !== basket } ?? [], id: \.colorIndex) { other in
                    Button(other.name) { other.add([url]); other.show(); basket.remove(url) }
                }
                Button("New Basket") { let b = manager?.newBasket(); b?.add([url]); basket.remove(url) }
            }
            FileActionsMenu(url: url, shelf: shelf, model: model, onRemove: { basket.remove(url) },
                            removeTitle: "Remove from Basket")
        }
        .help(url.path)
    }
}
