import AppKit
import SwiftUI

struct ShelfView: View {
    @ObservedObject var shelf: ShelfStore
    let accent: Color
    let isTargeted: Bool
    /// Files are being dragged in from another app: show the drop zones.
    var fileDragActive = false
    var model: IslandModel? = nil
    @StateObject private var recents = RecentFiles()
    @ObservedObject private var prefs = Preferences.shared
    @Environment(\.isRehearsal) private var isRehearsal
    @State private var showRecents = false
    @Environment(\.stageHeight) private var stageHeight

    /// The files themselves.
    private var files: some View {
        ForEach(shelf.items, id: \.self) { url in
            ShelfItemView(url: url, shelf: shelf, model: model) {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shelf.remove(url) }
            }
            .transition(.asymmetric(insertion: .dropIn, removal: .poof))
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            if fileDragActive {
                DropZones(shelf: shelf, accent: accent, prefs: model?.prefs ?? Preferences.shared, model: model)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if shelf.items.isEmpty {
                dropZone
                if prefs.shelfRecents && !recents.files.isEmpty {
                    recentStrip
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
            } else if showRecents {
                recentStrip.frame(maxWidth: .infinity, maxHeight: .infinity).transition(.blurReplace)
                recentsButton.frame(width: 40)
            } else {
                Group {
                    // (One row, or as many as there's height for.)
                    if stageHeight < 250 {
                        SideScroller(spacing: 6, isLong: shelf.items.count > 20) { Group { files }.padding(.horizontal, 4) }
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 6)], spacing: 6) { files }.padding(8)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .islandCard()
                .contextMenu {
                    Button("New Folder") { withAnimation(islandSpring) { _ = shelf.newFolder() } }
                    if shelf.items.filter(DropAction.canBePage).count > 1 {
                        Button("Combine Pictures and PDFs into One PDF") {
                            DropAction.perform(.pdf, urls: shelf.items.filter(DropAction.canBePage), prefs: Preferences.shared, shelf: shelf)
                        }
                    }
                    Button("Clear Unpinned") { withAnimation(islandSpring) { shelf.clear() } }
                }
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(accent, lineWidth: 1.5)
                    }
                }

                tools
            }
        }
        .movesAlong(with: shelf.items)
        .movesAlong(with: recents.files)
        .animation(islandSpring, value: fileDragActive)
        .onAppear { if !isRehearsal && prefs.shelfRecents { recents.start() } }
        .onChange(of: prefs.shelfRecents) { _, on in on ? recents.start() : recents.stop() }
        .onDisappear { recents.stop() }
    }

    private var moreLines: [MenuLine] {
        let pages = shelf.items.filter(DropAction.canBePage)
        return [.item("Copy the Files") { FileDrag.copy(shelf.items) }]
            + (pages.count > 1 ? [.item("Combine Pictures and PDFs into One PDF") { DropAction.perform(.pdf, urls: pages, prefs: Preferences.shared, shelf: shelf) }] : [])
            + [.item("New Folder") { withAnimation(islandSpring) { _ = shelf.newFolder() } },
               .divider,
               .item("Rename…") { RenameDesk.show(shelf.items) },
               .item("Encrypt…") { SafeFiles.lock(shelf.items) },
               .item("Remove Place and Camera from Photos") { SafeFiles.clean(shelf.items) },
               .item("Make a Share Link…") { ShareLinks.make(shelf.items) },
               .item("Put into the Private Vault") { Passwords.shared.store(shelf.items) },
               .item("Send to a Phone…") { PhoneDrop.shared.show() },
               .divider,
               .item("Recent Files") {
                   if !prefs.shelfRecents { prefs.shelfRecents = true }
                   withAnimation(islandSpring) { showRecents = true }
               },
               .divider,
               .item("Clear the Shelf") { withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shelf.clear() } }]
    }

    /// What can happen to everything on the shelf.
    private var tools: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                // Not a button: press and drag from here to drop every file into another app at once.
                ControlFace(symbol: "hand.draw.fill", name: "Drag All", isOn: false, tint: .white)
                    .overlay(DragAllHandle(urls: shelf.items))
                    .help("Drag from here to drop all \(shelf.items.count) files into another app at once")
                if let model {
                    Button { model.pickFormat(for: shelf.items) } label: { ControlFace(symbol: "arrow.2.squarepath", name: "Convert", isOn: false, tint: .white) }
                        .help("Turn them all into something else")
                }
            }
            GridRow {
                Button { shelf.airDropAll() } label: { ControlFace(symbol: "dot.radiowaves.left.and.right", name: "AirDrop", isOn: false, tint: .white) }
                    .help("Send them all to a device nearby")
                MenuButton { moreLines } label: { ControlFace(symbol: "ellipsis", name: "More", isOn: false, tint: .white) }
                    .help("Copy, combine, clear (pinned files stay)")
            }
        }
        .buttonStyle(TileStyle())
        .padding(7)
        .frame(width: 176)
        .frame(maxHeight: .infinity)
        .islandCard()
    }

    private var recentsButton: some View {
        Button {
            if !prefs.shelfRecents { prefs.shelfRecents = true }
            withAnimation(islandSpring) { showRecents.toggle() }
        } label: {
            Image(systemName: showRecents ? "tray.full.fill" : "clock.arrow.circlepath").contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IconButtonStyle(size: 26))
        .hint(showRecents ? "Back to the shelf" : "Your recent files")
    }

    /// Files you've used lately: drag one straight out, or add it to the shelf.
    private var recentStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardTitle("Recent Files", symbol: "clock.arrow.circlepath", color: accent)
                .padding(.horizontal, 12)
            SideScroller(spacing: 2) {
                ForEach(recents.files, id: \.self) { url in
                    RecentFileView(url: url) { withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { shelf.add([url]) } }
                }
            }
            .overlay { if recents.files.isEmpty { EmptyHint(symbol: "clock.arrow.circlepath", text: "Files you open or save show up here") } }
        }
        .padding(.top, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .islandCard()
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 6]))
            .foregroundStyle(isTargeted ? accent : .white.opacity(0.22))
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isTargeted ? accent.opacity(0.12) : .white.opacity(0.03))
            )
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(isTargeted ? accent : .white.opacity(0.6))
                        .symbolEffect(.bounce, value: isTargeted)
                    Text(isTargeted ? "Release to keep it here" : "Drop files here to carry them somewhere else")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.62))
                    if !isTargeted, let model {
                        HStack(spacing: 7) {
                            Button { model.addToShelf() } label: { Label("Choose…", systemImage: "folder.fill") }
                            Button { if !model.pasteToShelf() { NSSound.beep() } } label: { Label("Paste", systemImage: "doc.on.clipboard") }.help("The files you’ve copied in Finder")
                            if !prefs.shelfRecents {
                                Button { prefs.shelfRecents = true } label: { Label("Recent Files", systemImage: "clock.arrow.circlepath") }
                                    .help("macOS may ask whether NotchIsland can look in your folders")
                            }
                        }
                        .buttonStyle(PillButtonStyle())
                        .padding(.top, 4)
                    }
                }
            }
            .animation(.easeOut(duration: 0.2), value: isTargeted)
    }
}

private struct RecentFileView: View {
    let url: URL
    let onAdd: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            FileThumbnail(url: url, size: 46)
            Text(url.lastPathComponent)
                .font(.system(size: 11, weight: .medium)).lineLimit(2, reservesSpace: true).truncationMode(.middle).multilineTextAlignment(.center)
                .frame(width: 80)
        }
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: onAdd) { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .hint("Keep it on the shelf")
            }
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .onTapGesture(count: 2) { Front.open(url) }
        .onDrag { FileDrag.provider(for: url) }
        .contextMenu {
            Button("Open") { Front.open(url) }
            Button("Add to Shelf", action: onAdd)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Copy") { FileDrag.copy([url]) }
        }
        .help(url.path)
    }
}

struct ShelfItemView: View {
    let url: URL
    let shelf: ShelfStore
    var model: IslandModel? = nil
    let onRemove: () -> Void
    @State private var hovering = false
    @State private var folderTargeted = false

    private var isFolder: Bool { ShelfStore.isFolder(url) }

    var body: some View {
        VStack(spacing: 4) {
            FileThumbnail(url: url, size: 54)
                .overlay(alignment: .bottomLeading) {
                    if shelf.isPinned(url) {
                        Image(systemName: "pin.circle.fill")
                            .font(.system(size: 13))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, Color.accentColor)
                            .offset(x: -3, y: 3)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .scaleEffect(folderTargeted ? 1.15 : 1)
                .animation(Motion.quick, value: folderTargeted)
            Text(url.lastPathComponent)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2, reservesSpace: true)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(width: 80)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(folderTargeted ? Color.accentColor.opacity(0.3) : .white.opacity(hovering ? 0.1 : 0))
        )
        .overlay(alignment: .topTrailing) {
            if hovering && !shelf.isPinned(url) {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .gray)
                }
                .buttonStyle(.plain)
                .hint("Take it out of the shelf")
                .offset(x: 2, y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovering = h }
            HoverPeek.shared.hovering(h ? url : nil)
        }
        .parallaxTilt(9)
        .onTapGesture(count: 2) { Front.open(url) }
        .onDrag {
            HoverPeek.shared.hide()
            return FileDrag.provider(for: url)
        }
        // Folders on the shelf collect whatever you drop onto them (other files leave drops to the shelf).
        .modifier(FolderDrop(enabled: isFolder, targeted: $folderTargeted, folder: url, shelf: shelf))
        .contextMenu {
            Button(shelf.isPinned(url) ? "Unpin" : "Pin to Shelf") {
                withAnimation(Motion.move) { shelf.togglePin(url) }
            }
            Divider()
            FileActionsMenu(url: url, shelf: shelf, model: model, onRemove: onRemove)
        }
        .onDisappear { HoverPeek.shared.hovering(nil) }
        .help(url.path)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(url.lastPathComponent)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { Front.open(url) }
        .accessibilityAction(named: "Remove from the Shelf") { onRemove() }
    }
}

/// Shown while you drag something onto the island: the ring of formats around your files, and beside it what else can happen to them.
/// Choose the other places in Settings → Convert.
struct DropZones: View {
    @ObservedObject var shelf: ShelfStore
    let accent: Color
    @ObservedObject var prefs: Preferences
    var model: IslandModel?
    @State private var hovered: DropAction?

    /// With the ring, its middle is the shelf, and the formats are in it.
    private var places: [DropAction] {
        let list = prefs.dropActions.compactMap(DropAction.init(rawValue:))
        return prefs.dropRing ? list.filter { ![.shelf, .jpeg, .png, .pdf].contains($0) } : (list.isEmpty ? [.shelf] : list)
    }

    var body: some View {
        if prefs.dropRing, let model {
            let half = (places.count + 1) / 2
            HStack(alignment: .top, spacing: 0) {
                column(Array(places.prefix(half)), .leading)
                ConvertRing(ring: model.ring, isDrag: true)
                    .onDrop(of: ShelfStore.acceptedTypes, delegate: RingDrop(ring: model.ring) { drop($0, $1, model) })
                column(Array(places.dropFirst(half)), .trailing)
            }
        } else {
            HStack(spacing: 8) { ForEach(places) { place($0) } }
        }
    }

    private func column(_ places: [DropAction], _ side: HorizontalAlignment) -> some View {
        // (As high as the ring: big enough to hit without aiming.)
        VStack(alignment: side, spacing: 8) { ForEach(places) { place($0).frame(maxWidth: 150, maxHeight: .infinity) } }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .leading ? .leading : .trailing)
            .padding(.bottom, 4)
    }

    /// Let go on a slice.
    private func drop(_ providers: [NSItemProvider], _ slice: Ring.Slice?, _ model: IslandModel) -> Bool {
        guard ShelfStore.canLoad(providers) else { return false }
        let size = model.ring.size, entry = model.ring.entry
        HoverPeek.shared.rest()
        // The island folds back into the notch at once: that's where the work goes on, and where the result comes out.
        if case .make? = slice { model.close() }
        ShelfStore.loadFiles(from: providers) { urls in
            guard !urls.isEmpty else { return }
            switch slice {
            case nil, .back?: shelf.add(urls)
            case .make(let id)?: if let recipe = Recipe.named(id) { model.convert(recipe, urls, size: size) }
            case .open?:
                // Let go on a door: it opens, and stays open to be clicked.
                model.pickFormat(for: urls)
                if let slice { model.ring.go(slice, at: entry) }
            }
        }
        return true
    }

    private func place(_ action: DropAction) -> some View {
        zone(title: action.title, symbol: action.symbol, tint: tint(action), active: hovered == action)
            .onDrop(of: ShelfStore.acceptedTypes, isTargeted: Binding(get: { hovered == action }, set: { inside in if inside { hovered = action } else if hovered == action { hovered = nil } })) { providers in
                guard ShelfStore.canLoad(providers) else { return false }
                let prefs = self.prefs, shelf = self.shelf
                ShelfStore.loadFiles(from: providers) { urls in DropAction.perform(action, urls: urls, prefs: prefs, shelf: shelf) }
                return true
            }
    }

    private func tint(_ action: DropAction) -> Color {
        switch action {
        case .shelf: return accent
        case .airdrop: return .cyan
        case .zip: return .orange
        case .pdf: return .red
        case .jpeg, .png: return .pink
        case .move: return .blue
        case .open: return .green
        case .rename: return .blue
        case .lock, .vault: return .indigo
        case .scrub: return .teal
        case .link: return .purple
        }
    }

    private func zone(title: String, symbol: String, tint: Color, active: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return VStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(active ? .white : .white.opacity(0.8)).symbolEffect(.bounce, value: active)
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(tint.opacity(0.9)).opacity(active ? 1 : 0))
        .background(shape.fill(.white.opacity(0.08)))
        .overlay(shape.strokeBorder(.white.opacity(active ? 0.35 : 0.1), lineWidth: 0.75))
        .scaleEffect(active ? 1.04 : 1)
        .animation(Motion.quick, value: active)
    }
}

/// Follows the pointer over the ring while files are being dragged.
private struct RingDrop: DropDelegate {
    let ring: RingModel
    let drop: ([NSItemProvider], Ring.Slice?) -> Bool

    private func follow(_ info: DropInfo) {
        ring.hold(option: NSEvent.modifierFlags.contains(.option))
        ring.point(at: RingSpace.place(info.location, width: RingSpace.outer * 2 + 24))
    }
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: ShelfStore.acceptedTypes) }
    func dropEntered(info: DropInfo) { follow(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { follow(info); return DropProposal(operation: .copy) }
    func dropExited(info: DropInfo) { ring.point(at: nil) }
    func performDrop(info: DropInfo) -> Bool { follow(info); return drop(info.itemProviders(for: ShelfStore.acceptedTypes), ring.pointed) }
}

private struct FolderDrop: ViewModifier {
    let enabled: Bool
    @Binding var targeted: Bool
    let folder: URL
    let shelf: ShelfStore

    func body(content: Content) -> some View {
        if enabled {
            content.onDrop(of: ShelfStore.acceptedTypes, isTargeted: $targeted) { providers in
                guard ShelfStore.canLoad(providers) else { return false }
                ShelfStore.loadFiles(from: providers) { urls in shelf.collect(urls, into: folder) }
                return true
            }
        } else {
            content
        }
    }
}
