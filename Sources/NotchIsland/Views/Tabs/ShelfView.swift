import AppKit
import SwiftUI

struct ShelfView: View {
    @ObservedObject var shelf: ShelfStore
    let accent: Color
    let isTargeted: Bool
    /// Files are being dragged in from another app: show the drop zones.
    var fileDragActive = false
    var model: IslandModel? = nil

    var body: some View {
        HStack(spacing: 12) {
            if fileDragActive {
                DropZones(shelf: shelf, accent: accent, prefs: model?.prefs ?? Preferences.shared)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if shelf.items.isEmpty {
                dropZone
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(shelf.items, id: \.self) { url in
                            ShelfItemView(url: url, shelf: shelf, model: model) {
                                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shelf.remove(url) }
                            }
                            .transition(.asymmetric(insertion: .dropIn, removal: .poof))
                        }
                    }
                    .padding(.horizontal, 4)
                    .animation(.spring(response: 0.42, dampingFraction: 0.72), value: shelf.items)
                }
                .frame(maxWidth: .infinity)
                .islandCard()
                .contextMenu {
                    Button("New Folder") { withAnimation(islandSpring) { _ = shelf.newFolder() } }
                    Button("Clear Unpinned") { withAnimation(islandSpring) { shelf.clear() } }
                }
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(accent, lineWidth: 1.5)
                    }
                }

                VStack(spacing: 5) {
                    Button { shelf.airDropAll() } label: {
                        Label("AirDrop", systemImage: "dot.radiowaves.left.and.right")
                            .frame(maxWidth: .infinity)
                    }
                    Button { FileDrag.copy(shelf.items) } label: {
                        Label("Copy All", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .help("Copies the files so you can paste them with ⌘V (WhatsApp, Mail, Finder…)")
                    // Not a button: press and drag from here to drop every file into another app at once.
                    Label("Drag All", systemImage: "hand.draw.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Capsule().strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
                        .overlay(DragAllHandle(urls: shelf.items))
                        .help("Drag from here to drop all \(shelf.items.count) files into another app at once")
                    HStack(spacing: 4) {
                        Button { withAnimation(islandSpring) { _ = shelf.newFolder() } } label: {
                            Image(systemName: "folder.badge.plus").frame(maxWidth: .infinity)
                        }
                        .help("New folder on the shelf — drop files onto it to collect them")
                        Button { withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shelf.clear() } } label: {
                            Image(systemName: "trash").frame(maxWidth: .infinity)
                        }
                        .help("Clear the shelf (pinned files stay)")
                    }
                }
                .buttonStyle(PillButtonStyle())
                .frame(width: 92)
            }
        }
        .animation(islandSpring, value: fileDragActive)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(isTargeted ? accent : .white.opacity(0.25))
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(isTargeted ? accent.opacity(0.12) : .white.opacity(0.03))
            )
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(isTargeted ? accent : .white.opacity(0.6))
                        .symbolEffect(.bounce, value: isTargeted)
                    Text("Drop files here to keep them handy")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
            .animation(.easeOut(duration: 0.2), value: isTargeted)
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
            FileThumbnail(url: url, size: 46)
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
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: folderTargeted)
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 70)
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
                .offset(x: 2, y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { h in
            withAnimation(.easeOut(duration: 0.15)) { hovering = h }
            HoverPeek.shared.hovering(h ? url : nil)
        }
        .parallaxTilt(9)
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag {
            HoverPeek.shared.hide()
            return FileDrag.provider(for: url)
        }
        // Folders on the shelf collect whatever you drop onto them (other files leave drops to the shelf).
        .modifier(FolderDrop(enabled: isFolder, targeted: $folderTargeted, folder: url, shelf: shelf))
        .contextMenu {
            Button(shelf.isPinned(url) ? "Unpin" : "Pin to Shelf") {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { shelf.togglePin(url) }
            }
            Divider()
            FileActionsMenu(url: url, shelf: shelf, model: model, onRemove: onRemove)
        }
        .onDisappear { HoverPeek.shared.hovering(nil) }
        .help(url.path)
    }
}

/// Shown while you drag something onto the island: one target per Drop Action (Shelf, AirDrop,
/// Compress, Convert, Move…). Choose and order them in Settings → Drop Actions.
struct DropZones: View {
    @ObservedObject var shelf: ShelfStore
    let accent: Color
    @ObservedObject var prefs: Preferences
    @State private var hovered: DropAction?

    private var actions: [DropAction] {
        let list = prefs.dropActions.compactMap(DropAction.init(rawValue:))
        return list.isEmpty ? [.shelf] : list
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(actions) { action in
                zone(title: action.title, symbol: action.symbol, tint: tint(action), active: hovered == action)
                    .onDrop(of: ShelfStore.acceptedTypes, isTargeted: Binding(
                        get: { hovered == action },
                        set: { inside in
                            if inside { hovered = action } else if hovered == action { hovered = nil }
                        }
                    )) { providers in
                        guard ShelfStore.canLoad(providers) else { return false }
                        let prefs = self.prefs
                        let shelf = self.shelf
                        ShelfStore.loadFiles(from: providers) { urls in
                            DropAction.perform(action, urls: urls, prefs: prefs, shelf: shelf)
                        }
                        return true
                    }
            }
        }
    }

    private func tint(_ action: DropAction) -> Color {
        switch action {
        case .shelf: return accent
        case .airdrop: return .cyan
        case .zip: return .orange
        case .jpeg, .png: return .pink
        case .move: return .blue
        case .open: return .green
        }
    }

    private func zone(title: String, symbol: String, tint: Color, active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: active ? 2 : 1.5, dash: active ? [] : [6, 5]))
            .foregroundStyle(active ? tint : Color.white.opacity(0.3))
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(tint.opacity(active ? 0.18 : 0.05)))
            .overlay {
                VStack(spacing: 6) {
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(active ? tint : Color.white.opacity(0.7))
                        .symbolEffect(.bounce, value: active)
                    Text(title).font(.system(size: 12, weight: .semibold))
                }
            }
            .scaleEffect(active ? 1.03 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: active)
    }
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
