import SwiftUI

struct ClipboardView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var prefs: Preferences
    let accent: Color
    var model: IslandModel? = nil
    @Environment(\.inModuleWindow) private var inWindow
    @State private var showSnippets = false
    @State private var query = ""
    @State private var filter: Filter = .all

    enum Filter: Hashable {
        case all, favourites
        case kind(ClipItem.Kind)
        case app(String)
        case tag(String)

        var title: String {
            switch self {
            case .all: return "All"
            case .favourites: return "Favourites"
            case .kind(let k): return ClipItem(text: "", kind: k).kindTitle
            case .app(let a): return a
            case .tag(let t): return "#" + t
            }
        }
    }

    private var visible: [ClipItem] {
        store.items.filter { item in
            guard item.matches(query) else { return false }
            switch filter {
            case .all: return true
            case .favourites: return item.isFlagged || item.pinned
            case .kind(let k): return item.kind == k
            case .app(let a): return item.sourceApp == a
            case .tag(let t): return item.tags.contains(t)
            }
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(spacing: 6) {
                modeButton("History", symbol: "clock.arrow.circlepath", selected: !showSnippets) { showSnippets = false }
                modeButton("Snippets", symbol: "text.quote", selected: showSnippets) { showSnippets = true }
                if !inWindow, let model {
                    modeButton("Search", symbol: "magnifyingglass", selected: false) { model.openModuleWindow(.clipboard) }
                }
                Spacer(minLength: 0)
                if prefs.incognito {
                    Label("Incognito", systemImage: "eye.slash.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.purple)
                        .help("Incognito is on: nothing you copy is saved")
                }
                if !showSnippets && !store.items.isEmpty {
                    Button { withAnimation(islandSpring) { store.clear() } } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .buttonStyle(PillButtonStyle())
                    .help("Clears everything except favourites and pins")
                }
            }
            .frame(width: 88)

            VStack(alignment: .leading, spacing: 6) {
                if !showSnippets {
                    if inWindow { searchField }
                    filterBar
                }
                if inWindow && !showSnippets { grid } else { strip }
            }
        }
    }

    // MARK: Search & filters

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.5))
            TextField("Search text, apps and tags", text: $query)
                .textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5))
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.08)))
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                chip(.all)
                chip(.favourites, symbol: "star.fill")
                ForEach(ClipItem.Kind.allCases, id: \.self) { kind in
                    if store.items.contains(where: { $0.kind == kind }) { chip(.kind(kind)) }
                }
                let apps = store.sourceApps
                if !apps.isEmpty {
                    Menu {
                        ForEach(apps, id: \.self) { app in Button(app) { withAnimation(islandSpring) { filter = .app(app) } } }
                    } label: {
                        chipLabel(isAppFilter ? filter.title : "App", symbol: "app.dashed", selected: isAppFilter)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                }
                ForEach(prefs.clipboardTags, id: \.self) { tag in
                    if store.items.contains(where: { $0.tags.contains(tag) }) { chip(.tag(tag)) }
                }
            }
        }
        .frame(height: 22)
    }

    private var isAppFilter: Bool { if case .app = filter { return true } else { return false } }

    private func chip(_ f: Filter, symbol: String? = nil) -> some View {
        Button { withAnimation(islandSpring) { filter = (filter == f && f != .all) ? .all : f } } label: {
            chipLabel(f.title, symbol: symbol, selected: filter == f)
        }
        .buttonStyle(.plain)
    }

    private func chipLabel(_ title: String, symbol: String?, selected: Bool) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: 8, weight: .bold)) }
            Text(title).lineLimit(1)
        }
        .font(.system(size: 10, weight: .semibold))
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(selected ? accent.opacity(0.85) : .white.opacity(0.09)))
        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.75))
    }

    // MARK: Lists

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if showSnippets {
                    if prefs.snippets.isEmpty { emptyState("Add snippets in Settings → Clipboard.") }
                    ForEach(Array(prefs.snippets.enumerated()), id: \.offset) { _, snippet in
                        ClipCard(item: ClipItem(text: snippet, kind: .text), accent: accent, copied: false,
                                 tags: [], onCopy: { store.copyText(snippet) })
                    }
                } else {
                    if visible.isEmpty {
                        emptyState(store.items.isEmpty ? "Copy something and it will show up here." : "Nothing matches.")
                    }
                    ForEach(visible) { item in card(item) }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], spacing: 8) {
                ForEach(visible) { item in card(item) }
            }
            .padding(.vertical, 2)
            if visible.isEmpty {
                emptyState(store.items.isEmpty ? "Copy something and it will show up here." : "Nothing matches.")
            }
        }
    }

    private func card(_ item: ClipItem) -> some View {
        ClipCard(item: item, accent: accent, copied: store.justCopied == item.id, tags: prefs.clipboardTags,
                 onCopy: { store.copy(item) },
                 onPin: { withAnimation(islandSpring) { store.togglePin(item) } },
                 onFlag: { withAnimation(islandSpring) { store.toggleFlag(item) } },
                 onTag: { tag, on in store.setTag(tag, on: item, enabled: on) },
                 onDelete: { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { store.remove(item) } })
            .transition(.asymmetric(insertion: .dropIn, removal: .poof))
    }

    private func modeButton(_ title: String, symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(islandSpring, action) }) {
            Label(title, systemImage: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(selected ? 0.15 : 0)))
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.55))
            .frame(width: 260, height: 84)
            .islandCard()
    }
}

struct ClipCard: View {
    let item: ClipItem
    let accent: Color
    let copied: Bool
    var tags: [String] = []
    let onCopy: () -> Void
    var onPin: (() -> Void)? = nil
    var onFlag: (() -> Void)? = nil
    var onTag: ((String, Bool) -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    @State private var hovering = false

    var body: some View {
        Button(action: onCopy) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if item.kind == .color, let color = Color(hex: item.text) {
                        Circle().fill(color).frame(width: 12, height: 12)
                    } else {
                        Image(systemName: item.symbol).font(.system(size: 10))
                    }
                    Text(item.sourceApp ?? item.kindTitle)
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if item.isFlagged { Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow) }
                    if item.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(accent) }
                }
                .foregroundStyle(.white.opacity(0.55))

                content
                Spacer(minLength: 0)
                if !item.tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(item.tags, id: \.self) { tag in
                            Text("#" + tag)
                                .font(.system(size: 8, weight: .bold))
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Capsule().fill(accent.opacity(0.25)))
                        }
                    }
                    .lineLimit(1)
                }
            }
            .padding(9)
            .frame(width: 148, height: 108)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.white.opacity(hovering ? 0.12 : 0.07))
            )
            .overlay {
                if copied {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(.black.opacity(0.6))
                        .overlay(Label("Copied", systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(accent))
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if hovering && (onPin != nil || onDelete != nil) {
                    HStack(spacing: 0) {
                        if let onFlag {
                            Button(action: onFlag) { Image(systemName: item.isFlagged ? "star.slash" : "star") }
                        }
                        if let onPin {
                            Button(action: onPin) { Image(systemName: item.pinned ? "pin.slash" : "pin") }
                        }
                        if let onDelete {
                            Button(action: onDelete) { Image(systemName: "trash") }
                        }
                    }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .padding(4)
                    .background(Capsule().fill(.black.opacity(0.5)))
                    .padding(3)
                    .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomTrailing)))
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .parallaxTilt()
        .animation(.easeOut(duration: 0.15), value: copied)
        .onDrag { dragProvider }
        .contextMenu {
            Button("Copy") { onCopy() }
            if let onFlag { Button(item.isFlagged ? "Remove from Favourites" : "Add to Favourites", action: onFlag) }
            if let onPin { Button(item.pinned ? "Unpin" : "Pin", action: onPin) }
            if let onTag, !tags.isEmpty {
                Menu("Tags") {
                    ForEach(tags, id: \.self) { tag in
                        Toggle(tag, isOn: Binding(get: { item.tags.contains(tag) }, set: { onTag(tag, $0) }))
                    }
                }
            }
            if item.kind == .link, let url = URL(string: item.text) {
                Button("Open Link") { NSWorkspace.shared.open(url) }
            }
            if item.kind == .file || item.kind == .image {
                Button("Show in Finder") {
                    let url = item.kind == .image ? item.imageURL : URL(fileURLWithPath: item.text)
                    if let url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
            }
            if let onDelete { Divider(); Button("Delete", action: onDelete) }
        }
        .help("Click to copy, or drag into another app")
    }

    @ViewBuilder private var content: some View {
        switch item.kind {
        case .image:
            if let url = item.imageURL {
                FileThumbnail(url: url, size: 56)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        case .file:
            HStack(spacing: 6) {
                FileThumbnail(url: URL(fileURLWithPath: item.text), size: 34)
                Text((item.text as NSString).lastPathComponent)
                    .font(.system(size: 11)).lineLimit(3)
            }
        default:
            Text(item.text)
                .font(.system(size: 11, design: item.kind == .text ? .default : .monospaced))
                .lineLimit(4)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var dragProvider: NSItemProvider {
        switch item.kind {
        case .file: return FileDrag.provider(for: URL(fileURLWithPath: item.text))
        case .image: return item.imageURL.map { FileDrag.provider(for: $0) } ?? NSItemProvider()
        default: return NSItemProvider(object: item.text as NSString)
        }
    }
}
