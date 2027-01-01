import SwiftUI

struct ClipboardView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var prefs: Preferences
    let accent: Color
    var model: IslandModel? = nil
    @Environment(\.inModuleWindow) private var inWindow
    @Environment(\.stageWidth) private var stageWidth
    @State private var showSnippets = false
    @State private var query = ""
    @State private var filter: Filter = .all
    /// Shown as a QR code to scan with a phone.
    @State private var code: String?
    /// Choosing several, in the order they were clicked.
    @State private var isPicking = false
    @State private var picked: [UUID] = []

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
        VStack(alignment: .leading, spacing: 8) {
            if inWindow && !showSnippets { searchField }
            HStack(spacing: 6) {
                if isPicking { pickBar } else {
                if let model { PasteStatus(queue: model.pasteQueue) }
                filterBar
                if prefs.incognito {
                    Image(systemName: "eye.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.purple)
                        .help("Incognito is on: nothing you copy is saved")
                }
                if !inWindow, let model {
                    Button { model.openModuleWindow(.clipboard) } label: { Image(systemName: "magnifyingglass") }
                        .hint("Search everything you've copied")
                }
                if !showSnippets && !store.items.isEmpty {
                    if model != nil, store.items.count > 1 {
                        Button { withAnimation(islandSpring) { isPicking = true } } label: { Image(systemName: "checklist") }
                            .hint("Choose several: paste them one after the other, or join them")
                    }
                    Button { withAnimation(islandSpring) { store.clear() } } label: { Image(systemName: "trash") }
                        .hint("Clear history (favourites and pins stay)")
                }
                }
            }
            .buttonStyle(IconButtonStyle(size: 22))
            .frame(height: 24)
            if inWindow && !showSnippets { grid } else { strip.frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(code == nil ? 1 : 0)
        .blur(radius: code == nil ? 0 : 8)
        .allowsHitTesting(code == nil)
        .overlay {
            if let code {
                QRCard(text: code) { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { self.code = nil } }
                    .islandCard()
                    .transition(.blurReplace.combined(with: .scale(0.94)))
            }
        }
    }

    // MARK: Several at once

    private var chosen: [ClipItem] { picked.compactMap { id in store.items.first { $0.id == id } } }

    private var pickBar: some View {
        HStack(spacing: 6) {
            Text(picked.isEmpty ? "Click what you want, in order" : "\(picked.count) chosen")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
            Spacer(minLength: 4)
            Button("Paste in Order") {
                if PermissionCenter.shared.isAllowed(.accessibility), model?.pasteQueue.start(chosen) == true { endPicking() } else { PermissionCenter.shared.ask(.accessibility) }
            }
            .buttonStyle(PillButtonStyle(tint: .white, prominent: true))
            .disabled(picked.count < 2)
            .help("Every ⌘V pastes the next one")
            Button("Join") { store.copyText(chosen.filter { $0.kind != .image }.map(\.text).joined(separator: "\n")); endPicking() }
                .buttonStyle(PillButtonStyle())
                .disabled(chosen.filter { $0.kind != .image }.count < 2)
                .help("Copies them as one text, a line each")
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { chosen.forEach(store.remove) }; endPicking() } label: { Image(systemName: "trash") }
                .disabled(picked.isEmpty)
                .hint("Delete the chosen ones")
            Button { endPicking() } label: { Image(systemName: "xmark") }.hint("Stop choosing")
        }
    }

    private func endPicking() { withAnimation(islandSpring) { isPicking = false; picked = [] } }

    private func pick(_ item: ClipItem) {
        withAnimation(Motion.quick) {
            isPicking = true
            if let index = picked.firstIndex(of: item.id) { picked.remove(at: index) } else { picked.append(item.id) }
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
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5)).hint("Clear")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(0.08)))
    }

    private var filterBar: some View {
        SideScroller(spacing: 5, hasArrows: false) {
            Group {
                chip(.all)
                if store.items.contains(where: { $0.isFlagged || $0.pinned }) { chip(.favourites, symbol: "star.fill") }
                ForEach(ClipItem.Kind.allCases, id: \.self) { kind in
                    if store.items.contains(where: { $0.kind == kind }) { chip(.kind(kind)) }
                }
                let apps = store.sourceApps
                if !apps.isEmpty {
                    MenuButton {
                        apps.map { app in .item(app, isOn: filter == .app(app)) { withAnimation(islandSpring) { showSnippets = false; filter = .app(app) } } }
                    } label: {
                        chipLabel(isAppFilter ? filter.title : "App", symbol: "app.dashed", selected: isAppFilter)
                    }
                    .buttonStyle(.plain).fixedSize().hint("Only from one app")
                }
                ForEach(prefs.clipboardTags, id: \.self) { tag in
                    if store.items.contains(where: { $0.tags.contains(tag) }) { chip(.tag(tag)) }
                }
                Button { withAnimation(islandSpring) { showSnippets.toggle() } } label: {
                    chipLabel("Snippets", symbol: "text.quote", selected: showSnippets)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(height: 24)
    }

    private var isAppFilter: Bool { if case .app = filter { return true } else { return false } }

    private func chip(_ f: Filter, symbol: String? = nil) -> some View {
        Button { withAnimation(islandSpring) { showSnippets = false; filter = (filter == f && f != .all) ? .all : f } } label: {
            chipLabel(f.title, symbol: symbol, selected: !showSnippets && filter == f)
        }
        .buttonStyle(.plain)
    }

    private func chipLabel(_ title: String, symbol: String?, selected: Bool) -> some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol).font(.system(size: 9, weight: .bold)) }
            Text(title).lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(.white.opacity(selected ? 0.92 : 0.1)))
        .foregroundStyle(selected ? Color.black : Color.white.opacity(0.75))
    }

    // MARK: Lists

    private var strip: some View {
        let nothing = showSnippets ? prefs.snippets.isEmpty : visible.isEmpty
        return SideScroller(spacing: 8, isLong: (showSnippets ? prefs.snippets.count : visible.count) > 20) {
            Group {
                if showSnippets {
                    ForEach(Array(prefs.snippets.enumerated()), id: \.offset) { _, snippet in
                        ClipCard(item: ClipItem(text: snippet, kind: .text), accent: accent, copied: false,
                                 tags: [], onCopy: { store.copyText(snippet) }, width: cardWidth(prefs.snippets.count))
                    }
                } else {
                    let width = cardWidth(visible.count)
                    ForEach(visible) { item in card(item, width: width) }
                }
            }
            .padding(.vertical, 2)
        }
        .movesAlong(with: store.items.map(\.id))
        .overlay {
            if nothing {
                if showSnippets, let model {
                    EmptyHint(symbol: "text.quote", text: "Texts you use again and again", button: "Add Snippets…") { model.openSettings(at: .clipboard) }
                } else { emptyState(store.items.isEmpty ? "Copy something and it shows up here" : "Nothing matches") }
            }
        }
    }

    private var grid: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 156), spacing: 8)], spacing: 8) {
                ForEach(visible) { item in card(item, height: 112, width: nil) }
            }
            .padding(.vertical, 2)
            .movesAlong(with: store.items.map(\.id))
            if visible.isEmpty {
                emptyState(store.items.isEmpty ? "Copy something and it shows up here" : "Nothing matches")
            }
        }
    }

    /// A few cards share the whole row; many keep their usual width and scroll.
    private func cardWidth(_ count: Int) -> CGFloat { min(max((stageWidth - 8 * CGFloat(count - 1)) / CGFloat(max(count, 1)), 156), 260) }

    private func card(_ item: ClipItem, height: CGFloat? = nil, width: CGFloat?) -> some View {
        ClipCard(item: item, accent: accent, copied: store.justCopied == item.id, tags: prefs.clipboardTags,
                 onCopy: { if isPicking || model != nil && NSEvent.modifierFlags.contains(.command) { pick(item) } else { store.copy(item) } },
                 onCopyAs: { store.copy(item, as: $0) },
                 onPin: { withAnimation(islandSpring) { store.togglePin(item) } },
                 onFlag: { withAnimation(islandSpring) { store.toggleFlag(item) } },
                 onTag: { tag, on in store.setTag(tag, on: item, enabled: on) },
                 onDelete: { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { store.remove(item) } },
                 onThink: item.kind == .text && model != nil && Intelligence.isReady ? { action in model?.assistant.work(action, on: item.text) } : nil,
                 onCode: item.text.utf8.count < 900 && (item.kind == .link || item.kind == .text) ? {
                     withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) { code = item.text }
                 } : nil,
                 height: height, width: width)
            .overlay(alignment: .topTrailing) {
                if let number = picked.firstIndex(of: item.id) {
                    Text("\(number + 1)").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.black)
                        .frame(width: 20, height: 20).background(Circle().fill(.white)).padding(6)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white, lineWidth: 2).opacity(picked.contains(item.id) ? 1 : 0).allowsHitTesting(false) }
            .transition(.asymmetric(insertion: .dropIn, removal: .poof))
    }

    private func emptyState(_ text: String) -> some View {
        EmptyHint(symbol: showSnippets ? "text.quote" : "doc.on.clipboard", text: text)
            .frame(maxHeight: .infinity)
    }
}

/// How far you are with pasting several things in order.
private struct PasteStatus: View {
    @ObservedObject var queue: PasteQueue

    var body: some View {
        if queue.isActive {
            HStack(spacing: 6) {
                Image(systemName: "square.stack.3d.up.fill").font(.system(size: 10, weight: .semibold))
                Text("⌘V pastes \(queue.index + 1) of \(queue.items.count)").font(.system(size: 11, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                Button { withAnimation(islandSpring) { queue.stop() } } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.plain).hint("Stop pasting in order")
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.92)))
            .fixedSize()
            .transition(.scale(scale: 0.8).combined(with: .opacity))
        }
    }
}

/// A QR code big enough to scan from the screen. Made on this Mac.
struct QRCard: View {
    let text: String
    let onClose: () -> Void
    @State private var image: NSImage?

    var body: some View {
        HStack(spacing: 18) {
            // The white card is there from the start; the code fades in on it.
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(nsImage: image).interpolation(.none).resizable().aspectRatio(1, contentMode: .fit).padding(9).transition(.opacity)
                    }
                }
                .padding(.vertical, 4)
                .animation(.easeOut(duration: 0.2), value: image == nil)
            VStack(alignment: .leading, spacing: 6) {
                Text("Scan with your phone").font(.system(size: 17, weight: .semibold))
                Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(3)
                Spacer(minLength: 0)
                Button("Done", action: onClose).buttonStyle(PillButtonStyle(tint: .white, prominent: true))
            }
            .padding(.vertical, 10)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let text = self.text
            image = await Task.detached(priority: .userInitiated) { Self.image(text) }.value
        }
    }

    private nonisolated static func image(_ text: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage, let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cg, size: output.extent.size)
    }
}

/// Cards sink a little when clicked.
private struct CardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct ClipCard: View {
    let item: ClipItem
    let accent: Color
    let copied: Bool
    var tags: [String] = []
    let onCopy: () -> Void
    var onCopyAs: ((String) -> Void)? = nil
    var onPin: (() -> Void)? = nil
    var onFlag: (() -> Void)? = nil
    var onTag: ((String, Bool) -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    var onThink: ((VoiceIntent.ClipAction) -> Void)? = nil
    var onCode: (() -> Void)? = nil
    /// Nil fills the height it's given (the strip in the island).
    var height: CGFloat? = nil
    var width: CGFloat? = 156
    @State private var hovering = false

    var body: some View {
        Button(action: onCopy) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    // Whose text it is, at a glance.
                    if let id = item.sourceID {
                        AppIcon(bundleID: id).frame(width: 15, height: 15)
                    } else {
                        Image(systemName: item.symbol).font(.system(size: 11, weight: .semibold))
                    }
                    Text(item.sourceApp ?? item.kindTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if item.isFlagged { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(.yellow) }
                    if item.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(accent) }
                }
                .foregroundStyle(.white.opacity(0.6))

                content
                // (A picture and a colour reach down to the same margin as at their sides.)
                if item.kind != .image && item.kind != .color { Spacer(minLength: 0) }
                if !item.tags.isEmpty {
                    HStack(spacing: 3) {
                        ForEach(item.tags, id: \.self) { tag in
                            Text("#" + tag)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(accent.opacity(0.25)))
                        }
                    }
                    .lineLimit(1)
                }
            }
            .padding(10)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .frame(maxHeight: height == nil ? .infinity : nil)
            .islandCard(cornerRadius: 14)
            .overlay {
                if copied {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(.black.opacity(0.62))
                        .overlay(Label("Copied", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(accent)
                            .transition(.scale(scale: 0.7).combined(with: .opacity)))
                        .transition(.opacity)
                }
            }
        }
        .buttonStyle(CardPress())
        // (Beside the card's own button, not in it: there, VoiceOver couldn't reach them, and the whole card gave way when you pressed one.)
        .overlay(alignment: .bottomTrailing) {
            if hovering && (onPin != nil || onDelete != nil) {
                HStack(spacing: 0) {
                    if let onFlag {
                        Button(action: onFlag) { Image(systemName: item.isFlagged ? "star.slash" : "star") }.hint(item.isFlagged ? "Not a favourite any more" : "Favourite")
                    }
                    if let onPin {
                        Button(action: onPin) { Image(systemName: item.pinned ? "pin.slash" : "pin") }.hint(item.pinned ? "Unpin" : "Pin: stays when the history is cleared")
                    }
                    if let onDelete {
                        Button(action: onDelete) { Image(systemName: "trash") }.hint("Delete")
                    }
                }
                .buttonStyle(IconButtonStyle(size: 20))
                .padding(4)
                .background(Capsule().fill(.black.opacity(0.5)))
                .padding(3)
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottomTrailing)))
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .parallaxTilt()
        .animation(Motion.quick, value: copied)
        .onDrag { dragProvider }
        .contextMenu {
            Button("Copy") { onCopy() }
            if let onCopyAs {
                if item.kind == .link, LinkCleaner.clean(item.text) != item.text {
                    Button("Copy Without Trackers") { onCopyAs(LinkCleaner.clean(item.text)) }
                }
                if item.kind == .text {
                    Menu("Copy As") { ForEach(TextShape.allCases) { shape in Button(shape.name) { onCopyAs(shape.apply(to: item.text)) } } }
                }
            }
            if let onFlag { Button(item.isFlagged ? "Remove from Favourites" : "Add to Favourites", action: onFlag) }
            if let onPin { Button(item.pinned ? "Unpin" : "Pin", action: onPin) }
            if let onTag, !tags.isEmpty {
                Menu("Tags") {
                    ForEach(tags, id: \.self) { tag in
                        Toggle(tag, isOn: Binding(get: { item.tags.contains(tag) }, set: { onTag(tag, $0) }))
                    }
                }
            }
            if let onThink {
                Menu("Apple Intelligence") {
                    ForEach([VoiceIntent.ClipAction.summarise, .rewrite, .fix, .reply], id: \.menuTitle) { action in
                        Button(action.menuTitle) { onThink(action) }
                    }
                }
            }
            if item.kind == .link, let url = URL(string: item.text) {
                Button("Open Link") { Front.open(url) }
            }
            if let onCode { Button("Show QR Code", action: onCode) }
            if item.kind == .image, let url = item.imageURL {
                Button("Mark Up…") { PhotoEditor.markUp(copied: url) }
                Button("Pin to the Screen") { PinBoard.shared.pin(url) }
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
                // As large as the card lets it be, so you can tell at a glance which one it is.
                FileThumbnail(url: url, size: 240, fills: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Picture")
            }
        case .file:
            HStack(spacing: 6) {
                FileThumbnail(url: URL(fileURLWithPath: item.text), size: 34)
                Text((item.text as NSString).lastPathComponent)
                    .font(.system(size: 11)).lineLimit(3)
            }
        case .color:
            // The colour itself, big enough to judge.
            if let color = Color(hex: item.text) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(color.gradient)
                    .overlay(alignment: .bottomLeading) {
                        Text(item.text.uppercased())
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .shadow(color: .black.opacity(0.5), radius: 2)
                            .padding(7)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.2), lineWidth: 0.75))
            } else {
                Text(item.preview).font(.system(size: 12, design: .monospaced))
            }
        case .link:
            let link = URL(string: item.text)
            VStack(alignment: .leading, spacing: 2) {
                Text(link?.host?.replacingOccurrences(of: "www.", with: "") ?? item.preview)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
                Text(item.preview)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        default:
            Text(item.preview)
                .font(.system(size: 12, design: item.kind == .text ? .default : .monospaced))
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
