import SwiftUI

/// Files on the notch: the ring of formats, how results come out, and the workshop where you make the ring your own.
struct ConvertPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject private var converter = Converter.shared
    @State private var hasHelper = Shell.ffmpeg != nil
    @State private var isCopied = false

    var body: some View {
        Form {
            Section {
                Toggle("Show the ring when files are dragged to the notch", isOn: $prefs.dropRing)
                Toggle("Open the island for dragged files", isOn: $prefs.shelfOpenOnDrag)
                if prefs.dropRing {
                    Picker("What you point at lights up in", selection: $prefs.ringTint) { ForEach(RingTint.allCases) { Text($0.title).tag($0) } }
                    Toggle("Bigger ring", isOn: $prefs.bigRing)
                }
            } footer: {
                Note("Drag files to the notch, point at a format, let go. The middle keeps them on the shelf. Hold ⌥ to see how small they’d get. Results land beside the originals, which are never touched. The ring was inspired by [flipfile](https://github.com/wcksnrdn/flipfile).")
            }

            Section("Results") {
                Picker("Longest side of pictures", selection: $prefs.convertLongSide) { ForEach(PictureChoices.sides, id: \.0) { Text($0.1).tag($0.0) } }
                Picker("Quality", selection: $prefs.convertQuality) { ForEach(PictureChoices.qualities, id: \.0) { Text($0.1).tag($0.0) } }
                Toggle("Put results on the shelf too", isOn: $prefs.convertToShelf)
                TextField("Watermark", text: $prefs.watermark)
                Picker("Translate PDFs into", selection: $prefs.translateTarget) { ForEach(TranslateView.languages, id: \.code) { Text($0.name).tag($0.code) } }
            }

            RingWorkshop(prefs: prefs)

            DropPlaces(prefs: prefs)

            Section {
                LabeledContent {
                    if hasHelper { Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else {
                        Button(isCopied ? "Copied" : "Copy Command") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString("brew install ffmpeg", forType: .string); isCopied = true }
                    }
                } label: {
                    Text("ffmpeg")
                    Text(hasHelper ? "MKV, WebM, AVI, FLV, OGG, Opus and WMA are in the ring." : "Free. Adds MKV, WebM, AVI, FLV, OGG, Opus and WMA. With Homebrew: brew install ffmpeg").font(.caption).foregroundStyle(.secondary)
                }
            } header: { Text("More film and sound formats") }
        }
        .onAppear { hasHelper = Shell.ffmpeg != nil }
    }
}

/// What can happen to files besides converting: tiles beside the ring.
private struct DropPlaces: View {
    @ObservedObject var prefs: Preferences

    var body: some View {
        Section {
            ForEach(DropAction.allCases.filter { !prefs.dropRing || ![.shelf, .jpeg, .png, .pdf].contains($0) }) { action in
                Toggle(isOn: Binding(get: { prefs.dropActions.contains(action.rawValue) }, set: { on in
                    if on { prefs.dropActions.append(action.rawValue) } else if prefs.dropActions.count > 1 { prefs.dropActions.removeAll { $0 == action.rawValue } }
                })) { Label(action.title, systemImage: action.symbol) }
            }
            LabeledContent("Move files to") {
                HStack {
                    Text(prefs.moveFolder.isEmpty ? "Desktop" : (prefs.moveFolder as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.isAnswered(), let url = panel.url { prefs.moveFolder = url.path }
                    }
                }
            }
        } header: { Text(prefs.dropRing ? "Beside the ring" : "Drop zones") }
    }
}

/// Rearranges the first ring for each kind of file.
private struct RingWorkshop: View {
    @ObservedObject var prefs: Preferences
    @StateObject private var ring = RingModel()
    @State private var kind = FileKind.photo

    /// Ready-made rings for the way you work.
    private static let sets: [(name: String, symbol: String, rings: [String: String])] = [
        ("Usual", "circle.grid.cross", [:]),
        ("Design & Web", "paintpalette", ["photo": "webp avif png svg jpg ico edit cutout bigger.2 >smaller >photo.tools", "video": "webm mp4 gif film.mute film.1080 film.720 >smaller >film.more", "font": "woff2 woff desktop.font zip"]),
        ("Office", "briefcase", ["photo": "pdf docx jpg png text pdf.search edit >smaller >photo.tools", "pdf": "docx pdf.merge pdf.arrange pdf.search pdf.stamp pdf.numbers txt >smaller summary >pdf.tools", "data": "xlsx csv pdf md json >data.more"]),
        ("Developer", "chevron.left.forwardslash.chevron.right", ["photo": "png webp ico svg icns jpg clean >smaller >photo.more >photo.tools", "document": "md html txt pdf docx epub >smaller summary", "data": "json yaml toml csv sql xml jsonl md xlsx >data.more"]),
        ("Creator", "film", ["photo": "jpg png heic edit cutout square loop bigger.2 >smaller >photo.tools", "video": "mp4 mov gif film.1080 film.720 srt m4a mp3 >smaller >words >film.more", "audio": "mp3 wav aiff flac m4a srt >smaller >words >audio.more"])
    ]

    private var layout: [String] { prefs.ringLayout[kind.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? (Ring.first[kind] ?? "").split(separator: " ").map(String.init) }

    /// What could still go in.
    private var others: [Ring.Slice] {
        let now = Set(layout)
        let doors = Ring.all.filter { ring in ring.id != "turn" && ring.slices.contains { if case .make(let id) = $0 { return Recipe.named(id)?.kinds.contains(kind) == true } else { return false } } }.map { Ring.Slice.open($0.id) }
        return (Recipe.all.filter { $0.kinds.contains(kind) }.map { Ring.Slice.make($0.id) } + doors).filter { !now.contains($0.raw) }
    }

    var body: some View {
        Section {
            Picker("For", selection: $kind) { ForEach(FileKind.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(white: 0.07))
                ConvertRing(ring: ring).environment(\.colorScheme, .dark).scaleEffect(0.82, anchor: .top).allowsHitTesting(false).accessibilityHidden(true).padding(.top, 10)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
            List {
                ForEach(layout, id: \.self) { raw in
                    let slice = Ring.Slice(raw)
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        SliceName(slice: slice)
                        Spacer()
                        Button { set(layout.filter { $0 != raw }) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.borderless).disabled(layout.count < 3).hint("Take it out")
                    }
                }
                .onMove { from, to in var new = layout; new.move(fromOffsets: from, toOffset: to); set(new) }
            }
            .frame(height: CGFloat(layout.count) * 28 + 12)
            .scrollDisabled(true)
            HStack {
                Menu("Add…") { ForEach(others, id: \.self) { slice in Button { set(layout + [slice.raw]) } label: { SliceName(slice: slice) } } }.fixedSize().disabled(layout.count >= 12)
                Spacer()
                Menu("Ready-Made Rings") {
                    ForEach(Self.sets, id: \.name) { set in
                        Button { prefs.ringLayout = set.rings.mapValues { $0.split(separator: " ").map(String.init) }; show() } label: { Label(set.name, systemImage: set.symbol) }
                    }
                }
                .fixedSize()
                Button("Back to Usual") { prefs.ringLayout[kind.rawValue] = nil; show() }.disabled(prefs.ringLayout[kind.rawValue] == nil)
            }
        } header: { Text("Ring Workshop") } footer: { Note("Up to twelve slices for each kind of file. Drag them into the order you like. Slices that need several files, or something this Mac doesn’t have, only show when they work.") }
        .onAppear { show() }
        .onChange(of: kind) { _, _ in show() }
    }

    private func set(_ new: [String]) { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { prefs.ringLayout[kind.rawValue] = new }; show() }
    private func show() { ring.preview(kind) }
}

private struct SliceName: View {
    let slice: Ring.Slice
    var body: some View {
        switch slice {
        case .make(let id):
            if let recipe = Recipe.named(id) { Label(recipe.label + (recipe.sub.isEmpty ? "" : " · " + recipe.sub), systemImage: Symbol.first(recipe.symbol, "circle")) }
        case .open(let id): Label((Ring.named(id)?.title ?? "") + " ›", systemImage: Ring.named(id)?.symbol ?? "ellipsis")
        case .back: EmptyView()
        }
    }
}
