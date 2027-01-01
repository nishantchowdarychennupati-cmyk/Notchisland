import AppKit
import CoreImage
import SwiftUI

/// A small darkroom: adjust, crop, turn and resize a photo or draw on it, then save it as a new one beside the original.
final class PhotoEditor: ObservableObject {
    enum Side: String, CaseIterable { case tone = "Adjust", crop = "Crop", size = "Size", marks = "Mark Up" }
    private static var open: [URL: (window: NSWindow, editor: PhotoEditor)] = [:]

    /// A picture from the clipboard has no place of its own yet. What becomes of it goes to Downloads.
    static func markUp(copied url: URL) { open(url, .marks, place: DropAction.clipboardPlace) }

    /// `place`: where it would be if it were an ordinary file. Otherwise that's where it is.
    static func open(_ url: URL, _ side: Side = .tone, place: URL? = nil) {
        if let known = open[url] { known.editor.side = side; return Front.show(known.window) }
        let editor = PhotoEditor(url, place: place ?? url), window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 680), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = editor.place.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.09, alpha: 1)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 600)
        editor.side = side
        window.contentView = NSHostingView(rootView: PhotoEditorView(editor: editor))
        window.onClose = { [weak editor] in editor?.mayClose() ?? true }
        window.onEnd = { open[url] = nil }
        window.onKey = { [weak editor, weak window] event in
            guard let editor, let window else { return false }
            let isWriting = window.firstResponder is NSText
            if !isWriting, editor.side == .marks, editor.marking.key(event) { return true }
            // ⎋ leaves what you're in: a text, then the picture.
            guard event.keyCode == 53, editor.marking.typing == nil else { return false }
            if isWriting { window.makeFirstResponder(nil) } else { window.performClose(nil) }
            return true
        }
        open[url] = (window, editor)
        window.present()
    }

    let url: URL
    private let place: URL
    @Published var side = Side.tone { didSet { if side != oldValue { marking.rest() } } }
    private(set) lazy var marking = Marking(self)
    /// What's on screen: the photo, small enough to change sixty times a second.
    @Published private(set) var picture: CGImage?
    /// What had been done to it when that was drawn. (Turning takes a moment: what's drawn on it turns when the picture does.)
    private var drawn = PhotoEdits()
    @Published private(set) var looks: [String: CGImage] = [:]
    @Published private(set) var isBroken = false
    @Published var edits = PhotoEdits() { didSet { if !edits.looksLike(oldValue) { draw() } } }
    @Published var isComparing = false { didSet { if isComparing != oldValue { draw() } } }
    @Published private(set) var saved: URL?
    @Published private(set) var isSaving = false
    @Published private(set) var past: [PhotoEdits] = []
    @Published private(set) var future: [PhotoEdits] = []
    private(set) var size = CGSize(width: 1, height: 1)
    private var small: CGImage?
    private var kept = PhotoEdits()
    private var lastSaved = PhotoEdits()
    private var lastCopied = PhotoEdits()
    private let queue = DispatchQueue(label: "notchisland.editor", qos: .userInteractive)
    private var wanted = 0
    /// Colours as they're stored, without any conversion: that's what the sliders are made for.
    private static let paints = PaintBox([.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    init(_ url: URL, place: URL) {
        (self.url, self.place) = (url, place)
        queue.async { [weak self] in
            let full = PictureTools.size(of: url), image = try? PictureTools.load(url, longSide: 1800)
            // (In sRGB, like the one that's saved.)
            let plain = image.flatMap { image in PictureTools.draw(width: image.width, height: image.height, alpha: PictureTools.hasAlpha(image)) { $0.draw(image, in: $1) } }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let plain else { self.isBroken = true; return }
                self.small = plain
                self.size = full ?? CGSize(width: plain.width, height: plain.height)
                self.draw()
                self.preview(plain)
            }
        }
    }

    // MARK: Drawing

    /// Turned, mirrored and toned. (Cropping is only shown while you're at it, and done when saving.)
    static func render(_ image: CGImage, _ edits: PhotoEdits, tone: Bool = true) -> CGImage? {
        var result = CIImage(cgImage: image, options: [.colorSpace: NSNull()])
        if edits.turns != 0 { result = result.oriented([.up, .right, .down, .left][edits.turns]) }
        if edits.flipsAcross { result = result.oriented(.upMirrored) }
        if edits.flipsDown { result = result.oriented(.downMirrored) }
        if tone, !edits.tone.isPlain {
            let m = edits.matrix
            func vector(_ v: [Double]) -> CIVector { CIVector(x: v[0], y: v[1], z: v[2], w: 0) }
            // (With see-through parts, only the colours themselves change, not their edges.)
            let hasAlpha = PictureTools.hasAlpha(image)
            if hasAlpha { result = result.unpremultiplyingAlpha() }
            result = result.applyingFilter("CIColorMatrix", parameters: ["inputRVector": vector(m.red), "inputGVector": vector(m.green), "inputBVector": vector(m.blue), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1), "inputBiasVector": CIVector(x: m.plus[0], y: m.plus[1], z: m.plus[2], w: 0)]).applyingFilter("CIColorClamp")
            if hasAlpha { result = result.premultiplyingAlpha() }
        }
        guard let made = paints.brush.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: nil) else { return nil }
        return made.copy(colorSpace: PictureTools.sRGB) ?? made
    }

    /// The edits that go with the picture on the screen.
    var shown: PhotoEdits { edits.isTurned(like: drawn) ? edits : drawn }

    /// Its pixels, for what depends on them: hidden places, and the marker.
    var pixels: PixelSource? {
        guard let picture else { return nil }
        if source?.of !== picture { source = PixelSource(picture).map { (picture, $0) } }
        return source?.pixels
    }
    private var source: (of: CGImage, pixels: PixelSource)?

    private func draw() {
        guard let small else { return }
        wanted += 1
        let this = wanted, edits = edits, compares = isComparing
        queue.async { [weak self] in
            // Only the newest is worth drawing while a slider moves.
            guard let self, DispatchQueue.main.sync(execute: { self.wanted == this }), let image = Self.render(small, edits, tone: !compares) else { return }
            DispatchQueue.main.async { if this >= self.wanted - 1 { (self.drawn, self.picture) = (edits, image) } }
        }
    }

    private func preview(_ image: CGImage) {
        queue.async { [weak self] in
            let tiny = PictureTools.fitted(image, longSide: 150)
            var made: [String: CGImage] = [:]
            for look in PhotoEdits.looks { made[look.name] = Self.render(tiny, PhotoEdits(tone: look.tone)) }
            DispatchQueue.main.async { self?.looks = made }
        }
    }

    // MARK: Steps back and forth

    /// Remembers how it was before the change that's now complete.
    func commit() {
        guard edits != kept else { return }
        past.append(kept)
        if past.count > 100 { past.removeFirst() }
        (future, kept) = ([], edits)
    }

    func change(_ work: (inout PhotoEdits) -> Void) { var new = edits; work(&new); edits = new; commit() }
    func undo() { marking.rest(); guard let last = past.popLast() else { return }; future.append(kept); (edits, kept) = (last, last) }
    func redo() { marking.rest(); guard let next = future.popLast() else { return }; past.append(kept); (edits, kept) = (next, next) }
    var isChanged: Bool { edits != lastSaved }

    // MARK: Saving

    func save(then: (() -> Void)? = nil) {
        marking.finishTyping()
        guard !isSaving, edits != PhotoEdits() else { return }
        isSaving = true
        let edits = edits, url = url, place = place
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let made = Result { try Self.write(url, edits, to: place) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isSaving = false
                guard case .success(let made) = made else { if case .failure(let error) = made { Ask.sorry("The photo couldn’t be saved", error) }; return }
                self.lastSaved = edits
                self.saved = made
                then?()
            }
        }
    }

    /// On the clipboard, as it is now: for a chat or a mail there's no need for another file.
    func copy() {
        marking.finishTyping()
        guard !isCopying else { return }
        isCopying = true
        // (Only a big one takes long enough to say so.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in if self?.isCopying == true { self?.copyWord = "Copying…" } }
        let edits = edits, url = url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // (How big it's meant to be goes along, where it was taken doesn't.)
            let about = PictureTools.details(of: url).filter { [kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight].contains($0.key) }
            let made = Result { try PictureTools.data(Self.picture(url, edits), as: "png", quality: 1, details: about) }, tiff = (try? made.get()).flatMap { NSBitmapImageRep(data: $0)?.tiffRepresentation }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isCopying = false
                self.copyWord = "Copy"
                guard case .success(let png) = made else { if case .failure(let error) = made { Ask.sorry("The picture couldn’t be copied", error) }; return }
                let item = NSPasteboardItem()
                item.setData(png, forType: .png)
                if let tiff { item.setData(tiff, forType: .tiff) }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([item])
                self.lastCopied = edits
                withAnimation(Motion.quick) { self.copyWord = "Copied" }
                self.copied?.cancel()
                let over = DispatchWorkItem { [weak self] in if self?.isCopying == false { withAnimation(Motion.quick) { self?.copyWord = "Copy" } } }
                self.copied = over
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: over)
            }
        }
    }
    @Published private(set) var copyWord = "Copy"
    private var isCopying = false
    private var copied: DispatchWorkItem?

    /// The whole photo, at its full size, with everything that's been done to it.
    static func picture(_ url: URL, _ edits: PhotoEdits) throws -> CGImage {
        let raw = try PictureTools.load(url), isSeeThrough = PictureTools.hasAlpha(raw)
        guard let plain = PictureTools.draw(width: raw.width, height: raw.height, alpha: isSeeThrough, { $0.draw(raw, in: $1) }), var image = render(plain, edits) else { throw ConvertTrouble("The photo is too big") }
        if !edits.marks.isEmpty {
            let bare = image
            guard let marked = PictureTools.draw(width: bare.width, height: bare.height, alpha: isSeeThrough, { $0.draw(bare, in: $1); MarkPainter.paint(edits.marks, on: bare, in: $0, $1) }) else { throw ConvertTrouble("The photo is too big") }
            image = marked
        }
        if let crop = edits.crop {
            let p = PhotoEdits.pixels(crop, image.width, image.height)
            image = image.cropping(to: CGRect(x: p.x, y: p.y, width: p.width, height: p.height)) ?? image
        }
        return edits.scale < 1 ? PictureTools.scaled(image, by: max(edits.scale, 0.01)) : image
    }

    /// In its own format, where that can be written.
    static func write(_ url: URL, _ edits: PhotoEdits, to home: URL) throws -> URL {
        let image = try picture(url, edits)
        let own = ["jpeg": "jpg", "heif": "heic", "tif": "tiff"][url.pathExtension.lowercased()] ?? url.pathExtension.lowercased(), keeps = ["jpg", "png", "heic", "webp", "tiff", "avif"].contains(own) && PictureTools.canWrite(own)
        let ending = keeps ? own : PictureTools.isSeeThrough(image) ? "png" : "jpg", place = Work().place(for: home, name: home.deletingPathExtension().lastPathComponent + (home == url ? " (edited)" : ""), ending: ending)
        return try Cook.finished(place) { try PictureTools.data(image, as: ending, quality: 0.94, details: PictureTools.details(of: url)).write(to: $0) }
    }

    fileprivate func mayClose() -> Bool {
        marking.finishTyping()
        guard isChanged, edits != lastCopied, edits != PhotoEdits() else { return true }
        let alert = NSAlert()
        alert.messageText = "Save your changes?"
        alert.informativeText = place == url ? "They go into a new photo beside “\(url.lastPathComponent)”. The original stays as it is." : "It becomes a new picture in Downloads. What’s in the clipboard history stays as it is."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don’t Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do {
                NSWorkspace.shared.activateFileViewerSelecting([try Self.write(url, edits, to: place)])
                return true
            } catch { Ask.sorry("The photo couldn’t be saved", error); return false }
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }
}

/// A window that asks before it goes, and tells when it's gone.
final class EditorWindow: NSWindow, NSWindowDelegate {
    var onClose: () -> Bool = { true }
    var onEnd: () -> Void = {}
    /// Sees every key first. True: that was for it.
    var onKey: (NSEvent) -> Bool = { _ in false }
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }
    override init(contentRect: NSRect, styleMask: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: styleMask, backing: backing, defer: flag)
        delegate = self
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { onClose() }
    func windowWillClose(_ notification: Notification) {
        onEnd()
        contentView = nil
        Front.rest()
    }

    /// An app without a Dock icon loses its windows behind those of others. While one of these is open, it has one.
    func present() {
        center()
        Front.show(self)
    }
    /// Settings, Notes and the like.
    static var othersOpen: () -> Bool = { false }
    static var isAnyOpen: Bool { othersOpen() || NSApp.windows.contains { $0 is EditorWindow && ($0.isVisible || $0.isMiniaturized) } }
}

private struct PhotoEditorView: View {
    @ObservedObject var editor: PhotoEditor
    @ObservedObject var marking: Marking
    @State private var ratio: Double?
    @State private var shape = "Free"
    @Namespace private var pill
    private var side: PhotoEditor.Side { editor.side }

    init(editor: PhotoEditor) { (self.editor, marking) = (editor, editor.marking) }

    var body: some View {
        HStack(spacing: 0) {
            canvas
            panel.frame(width: 280)
        }
        .foregroundStyle(.white)
        .background(Color(white: 0.09).ignoresSafeArea())
    }

    // MARK: The photo

    private var canvas: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack {
                    if let picture = editor.picture {
                        let whole = CGSize(width: picture.width, height: picture.height), isCropping = side == .crop, edits = editor.shown, crop = isCropping ? PhotoEdits.whole : edits.crop ?? PhotoEdits.whole
                        // While cropping you see all of it; otherwise only what's kept.
                        let shown = CGSize(width: whole.width * crop.width, height: whole.height * crop.height), room = CGSize(width: max(geo.size.width - 64, 10), height: max(geo.size.height - 48, 10)), fit = min(room.width / shown.width, room.height / shown.height) * (side == .size ? max(CGFloat(editor.edits.scale).squareRoot(), 0.3) : 1)
                        let box = CGSize(width: shown.width * fit, height: shown.height * fit)
                        let stage = Marking.Stage(frame: CGSize(width: whole.width * fit, height: whole.height * fit), kept: crop, pixels: PhotoEdits.turned(editor.size, edits.turns))
                        ZStack(alignment: .topLeading) {
                            Image(decorative: picture, scale: 1).resizable().interpolation(.high).frame(width: stage.frame.width, height: stage.frame.height)
                            if !edits.marks.isEmpty || side == .marks {
                                MarkLayer(hand: marking.hand, marks: edits.marks, typing: marking.typing?.mark.id, stage: stage, picture: picture, pixels: editor.pixels).opacity(editor.isComparing ? 0 : 1)
                            }
                        }
                            .compositingGroup()
                            .offset(x: -crop.minX * whole.width * fit, y: -crop.minY * whole.height * fit)
                            .frame(width: box.width, height: box.height, alignment: .topLeading)
                            .background(Checkers())
                            .clipShape(RoundedRectangle(cornerRadius: isCropping ? 0 : 6, style: .continuous))
                            .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
                            .overlay { if isCropping { CropFrame(editor: editor, ratio: ratio.map { $0 * Double(whole.height / whole.width) }) } }
                            .overlay { if side == .marks { MarkPointer(marking: marking, hand: marking.hand, marks: edits.marks, stage: stage).opacity(editor.isComparing ? 0 : 1) } }
                            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: side)
                            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: editor.edits.scale)
                    } else if editor.isBroken { Label("This photo can’t be read", systemImage: "exclamationmark.triangle.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.7)) } else { ProgressView().controlSize(.large) }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            HStack(spacing: 6) {
                Button { editor.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(editor.past.isEmpty).keyboardShortcut(marking.typing != nil ? nil : KeyboardShortcut("z", modifiers: .command)).hint("Undo (⌘Z)")
                Button { editor.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(editor.future.isEmpty).keyboardShortcut(marking.typing != nil ? nil : KeyboardShortcut("z", modifiers: [.command, .shift])).hint("Redo (⇧⌘Z)")
                Spacer()
                let size = editor.edits.size(of: editor.size)
                Text("\(Int(size.width)) × \(Int(size.height))").font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.55)).contentTransition(.numericText())
                Spacer()
                Image(systemName: editor.isComparing ? "circle.lefthalf.filled" : "circle.righthalf.filled").font(.system(size: 14, weight: .semibold)).frame(width: 30, height: 30).contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 60, perform: {}, onPressingChanged: { editor.isComparing = $0 })
                    .opacity(editor.edits.tone.isPlain && editor.edits.marks.isEmpty ? 0.35 : 1)
                    .help("Hold to see it as it was")
            }
            .buttonStyle(IconButtonStyle(size: 30))
            .padding(.horizontal, 20)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.top, 28)
    }

    // MARK: The tools

    private var panel: some View {
        VStack(alignment: .leading, spacing: 18) {
            SameRoom(spacing: 2) {
                ForEach(PhotoEditor.Side.allCases, id: \.self) { item in
                    Button { withAnimation(Motion.move) { editor.side = item } } label: {
                        Text(item.rawValue).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize().foregroundStyle(side == item ? .black : .white.opacity(0.75)).frame(maxWidth: .infinity).frame(height: 28)
                            .background { if side == item { Capsule().fill(.white.opacity(0.95)).matchedGeometryEffect(id: "side", in: pill) } }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(side == item ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Capsule().fill(.white.opacity(0.08)))
            Group {
                switch side {
                case .tone: tone
                case .crop: crop
                case .size: sizes
                case .marks: MarkTools(marking: marking)
                }
            }
            .transition(.opacity)
            Spacer(minLength: 0)
            if let saved = editor.saved, !editor.isChanged {
                Button { NSWorkspace.shared.activateFileViewerSelecting([saved]) } label: { Label("Saved. Show in Finder", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.green) }.buttonStyle(.plain).transition(.opacity)
            }
            HStack(spacing: 10) {
                Button { editor.copy() } label: { Label(editor.copyWord, systemImage: editor.copyWord == "Copied" ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace)) }
                    .buttonStyle(EditorButton(isMain: false)).keyboardShortcut(marking.typing != nil || side == .size ? nil : KeyboardShortcut("c", modifiers: .command)).help("Copies the picture as it is now (⌘C)")
                Button(editor.isSaving ? "Saving…" : "Save a Copy") { editor.save() }.buttonStyle(EditorButton(isMain: true)).keyboardShortcut("s", modifiers: .command).disabled(!editor.isChanged || editor.edits == PhotoEdits() || editor.isSaving)
            }
        }
        .padding(18)
        .padding(.top, 22)
        .frame(maxHeight: .infinity)
        .background(Color(white: 0.125).ignoresSafeArea())
    }

    private var tone: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 10) {
                ForEach(PhotoEdits.looks) { look in
                    let isOn = editor.edits.look == look
                    Button { editor.change { $0.tone = look.tone } } label: {
                        VStack(spacing: 4) {
                            ZStack { if let image = editor.looks[look.name] { Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill) } else { Color.white.opacity(0.06) } }
                                .frame(height: 50).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(isOn ? 0.95 : 0.1), lineWidth: isOn ? 2 : 0.75))
                            Text(look.name).font(.system(size: 10.5, weight: isOn ? .semibold : .medium)).foregroundStyle(.white.opacity(isOn ? 1 : 0.6))
                        }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            VStack(spacing: 13) {
                slider("Brightness", "sun.max", \.brightness, [.black, .white])
                slider("Contrast", "circle.lefthalf.filled", \.contrast, [Color(white: 0.45), .white])
                slider("Saturation", "drop.fill", \.saturation, [.gray, .pink])
                slider("Warmth", "thermometer.medium", \.warmth, [.blue, .orange])
            }
        }
    }

    private func slider(_ name: String, _ symbol: String, _ path: WritableKeyPath<PhotoEdits.Tone, Double>, _ colours: [Color]) -> some View {
        let value = editor.edits.tone[keyPath: path]
        return VStack(spacing: 5) {
            HStack { Label(name, systemImage: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85)); Spacer(); Text(value == 0 ? "0" : String(format: "%+.0f", value)).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(value == 0 ? 0.4 : 0.9)) }
            EditorSlider(value: value, colours: colours) { editor.edits.tone[keyPath: path] = $0 } onEnd: { editor.commit() }
        }
    }

    private static let shapes: [(String, Double?)] = [("Free", nil), ("Original", 0), ("1:1", 1), ("4:5", 4.0 / 5), ("3:4", 3.0 / 4), ("2:3", 2.0 / 3), ("9:16", 9.0 / 16), ("4:3", 4.0 / 3), ("16:9", 16.0 / 9)]

    private var crop: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Self.shapes, id: \.0) { name, value in
                    Button(name) {
                        let frame = PhotoEdits.turned(editor.size, editor.edits.turns)
                        shape = name
                        ratio = value == 0 ? Double(frame.width / frame.height) : value
                        if value != nil { withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { editor.change { $0.crop = PhotoEdits.fitting(ratio, in: frame) } } }
                    }
                    .buttonStyle(EditorChip(isOn: shape == name))
                }
            }
            HStack(spacing: 8) {
                tool("rotate.left", "Turn left") { editor.change { $0.turn(right: false) }; ratio = ratio.map { 1 / $0 } }
                tool("rotate.right", "Turn right") { editor.change { $0.turn(right: true) }; ratio = ratio.map { 1 / $0 } }
                tool("arrow.left.and.right.righttriangle.left.righttriangle.right", "Mirror") { editor.change { $0.flip(across: true) } }
                tool("arrow.up.and.down.righttriangle.up.righttriangle.down", "Mirror top to bottom") { editor.change { $0.flip(across: false) } }
            }
            if editor.edits.crop != nil { Button("Show All of It") { withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { editor.change { $0.crop = nil } }; ratio = nil; shape = "Free" }.buttonStyle(EditorButton(isMain: false)) }
        }
    }

    private func tool(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity).frame(height: 38) }.buttonStyle(EditorChip(isOn: false)).hint(help).accessibilityLabel(help)
    }

    private var sizes: some View {
        let whole = PhotoEdits(turns: editor.edits.turns, crop: editor.edits.crop).size(of: editor.size), long = max(whole.width, whole.height), now = editor.edits.size(of: editor.size)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 8) {
                SizeField(name: "Width", value: Int(now.width)) { v in editor.change { $0.scale = min(max(Double(v) / Double(whole.width), 0.01), 1) } }
                Image(systemName: "link").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.35)).padding(.top, 16)
                SizeField(name: "Height", value: Int(now.height)) { v in editor.change { $0.scale = min(max(Double(v) / Double(whole.height), 0.01), 1) } }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach([100, 75, 50, 25], id: \.self) { percent in Button("\(percent)%") { editor.change { $0.scale = Double(percent) / 100 } }.buttonStyle(EditorChip(isOn: abs(editor.edits.scale - Double(percent) / 100) < 0.001)) }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Longest side").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach([3840, 2560, 1920, 1280, 1080, 640], id: \.self) { side in Button("\(side)") { editor.change { $0.scale = min(Double(side) / Double(long), 1) } }.buttonStyle(EditorChip(isOn: Int(max(now.width, now.height)) == side)).disabled(CGFloat(side) > long) }
                }
            }
        }
    }
}

/// The part that's kept, with handles to pull.
private struct CropFrame: View {
    @ObservedObject var editor: PhotoEditor
    /// Width by height, in fractions of the photo.
    let ratio: Double?
    @State private var start: CGRect?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, crop = editor.edits.crop ?? PhotoEdits.whole, box = CGRect(x: crop.minX * w, y: crop.minY * h, width: crop.width * w, height: crop.height * h)
            ZStack(alignment: .topLeading) {
                Path { p in p.addRect(CGRect(x: 0, y: 0, width: w, height: h)); p.addRect(box) }.fill(.black.opacity(0.58), style: FillStyle(eoFill: true))
                Path { p in
                    for i in 1..<3 { let x = box.minX + box.width * CGFloat(i) / 3, y = box.minY + box.height * CGFloat(i) / 3; p.move(to: CGPoint(x: x, y: box.minY)); p.addLine(to: CGPoint(x: x, y: box.maxY)); p.move(to: CGPoint(x: box.minX, y: y)); p.addLine(to: CGPoint(x: box.maxX, y: y)) }
                }
                .stroke(.white.opacity(start == nil ? 0.18 : 0.5), lineWidth: 0.75)
                Rectangle().strokeBorder(.white, lineWidth: 1.25).frame(width: box.width, height: box.height).offset(x: box.minX, y: box.minY)
                Color.clear.contentShape(Rectangle()).frame(width: max(box.width - 24, 1), height: max(box.height - 24, 1)).offset(x: box.minX + 12, y: box.minY + 12)
                    .gesture(pull(.init(x: 0, y: 0), w, h))
                    .pointer(.init(x: 0, y: 0), isHeld: start != nil)
                ForEach(PhotoEdits.handles, id: \.self) { handle in
                    let x = box.midX + box.width / 2 * CGFloat(handle.x), y = box.midY + box.height / 2 * CGFloat(handle.y), isCorner = handle.x != 0 && handle.y != 0
                    Capsule().fill(.white).shadow(color: .black.opacity(0.4), radius: 2)
                        .frame(width: isCorner ? 13 : handle.x == 0 ? 30 : 5, height: isCorner ? 13 : handle.y == 0 ? 30 : 5)
                        .frame(width: 34, height: 34).contentShape(Rectangle())
                        .pointer(handle, isHeld: start != nil)
                        .position(x: x, y: y)
                        .gesture(pull(handle, w, h))
                }
            }
        }
    }

    private func pull(_ handle: PhotoEdits.Handle, _ w: CGFloat, _ h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { move in
                let from = start ?? editor.edits.crop ?? PhotoEdits.whole
                if start == nil { start = from }
                editor.edits.crop = PhotoEdits.pulled(from, handle, dx: Double(move.translation.width / w), dy: Double(move.translation.height / h), ratio: ratio)
            }
            .onEnded { _ in
                start = nil
                if let crop = editor.edits.crop, crop.width > 0.999, crop.height > 0.999 { editor.edits.crop = nil }
                editor.commit()
            }
    }
}

private extension View {
    /// The pointer shows which way a handle can be pulled, and a hand where the whole frame moves.
    @ViewBuilder func pointer(_ handle: PhotoEdits.Handle, isHeld: Bool) -> some View {
        if #available(macOS 15, *) { pointerStyle(handle.pointer(isHeld)) } else { onHover { ($0 ? handle.x == 0 && handle.y == 0 ? NSCursor.openHand : .crosshair : .arrow).set() } }
    }
}

@available(macOS 15, *) private extension PhotoEdits.Handle {
    func pointer(_ isHeld: Bool) -> PointerStyle {
        switch (x, y) {
        case (0, 0): return isHeld ? .grabActive : .grabIdle
        case (0, _): return .frameResize(position: y < 0 ? .top : .bottom)
        case (_, 0): return .frameResize(position: x < 0 ? .leading : .trailing)
        case (_, ..<0): return .frameResize(position: x < 0 ? .topLeading : .topTrailing)
        default: return .frameResize(position: x < 0 ? .bottomLeading : .bottomTrailing)
        }
    }
}

/// A track that shows what it does, with a mark in the middle. A double click puts it back.
private struct EditorSlider: View {
    let value: Double
    let colours: [Color]
    let onChange: (Double) -> Void
    let onEnd: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 16, x = 8 + w * CGFloat((value + 100) / 200)
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing)).opacity(0.55).frame(height: 5)
                Rectangle().fill(.white.opacity(0.5)).frame(width: 1, height: 9).offset(x: geo.size.width / 2 - 0.5)
                Circle().fill(.white).shadow(color: .black.opacity(0.45), radius: 2, y: 1).frame(width: 16, height: 16).offset(x: x - 8)
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { move in
                let raw = Double((move.location.x - 8) / max(w, 1)) * 200 - 100
                // (The middle holds on a little, so that 0 is easy to find again.)
                onChange(abs(raw) < 4 ? 0 : min(max(raw.rounded(), -100), 100))
            }.onEnded { _ in onEnd() })
            .simultaneousGesture(TapGesture(count: 2).onEnded { onChange(0); onEnd() })
        }
        .frame(height: 18)
        .accessibilityElement()
        .accessibilityValue("\(Int(value))")
        .accessibilityAdjustableAction { onChange(min(max(value + ($0 == .increment ? 5 : -5), -100), 100)); onEnd() }
    }
}

private struct SizeField: View {
    let name: String
    let value: Int
    let onSet: (Int) -> Void
    @State private var words = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6))
            TextField("", text: $words).textFieldStyle(.plain).font(.system(size: 14, weight: .semibold)).monospacedDigit().focused($isEditing)
                .padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(isEditing ? 0.14 : 0.08)))
                .onSubmit { if let v = Int(words.filter(\.isNumber)), v > 0 { onSet(v) }; words = "\(value)" }
                .onAppear { words = "\(value)" }
                .onChange(of: value) { _, new in if !isEditing { words = "\(new)" } }
                .onChange(of: isEditing) { _, on in if !on { if let v = Int(words.filter(\.isNumber)), v > 0, v != value { onSet(v) } else { words = "\(value)" } } }
        }
    }
}

/// A row in which each is as wide as its words, and all have the same room around them. (In parts of the same size, a long word is
/// squeezed while a short one swims.)
private struct SameRoom: Layout {
    var spacing: CGFloat = 0

    private func widths(_ subviews: Subviews) -> [CGFloat] { subviews.map { $0.sizeThatFits(.unspecified).width } }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let own = widths(subviews).reduce(0, +) + spacing * CGFloat(max(subviews.count - 1, 0))
        return CGSize(width: max(proposal.width ?? own, own), height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let own = widths(subviews), count = CGFloat(max(subviews.count, 1)), more = (bounds.width - own.reduce(0, +) - spacing * (count - 1)) / count
        var x = bounds.minX
        for (view, width) in zip(subviews, own) {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(width: width + more, height: bounds.height))
            x += width + more + spacing
        }
    }
}

struct EditorChip: ButtonStyle {
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(isOn ? .black : .white.opacity(isEnabled ? 0.85 : 0.25)).frame(maxWidth: .infinity).frame(minHeight: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(isOn ? 0.95 : configuration.isPressed ? 0.2 : 0.09)))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.95 : 1).animation(Motion.press, value: configuration.isPressed)
    }
}

struct EditorButton: ButtonStyle {
    let isMain: Bool
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(isMain ? .black.opacity(isEnabled ? 1 : 0.5) : .white.opacity(0.9)).frame(maxWidth: .infinity).frame(height: 34)
            .background(Capsule().fill(.white.opacity(isMain ? (isEnabled ? (configuration.isPressed ? 0.8 : 0.95) : 0.3) : configuration.isPressed ? 0.2 : 0.1)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1).animation(Motion.press, value: configuration.isPressed)
    }
}

/// What see-through parts lie on.
private struct Checkers: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.22)))
            for y in 0...Int(size.height / 10) { for x in 0...Int(size.width / 10) where (x + y) % 2 == 0 { context.fill(Path(CGRect(x: x * 10, y: y * 10, width: 10, height: 10)), with: .color(Color(white: 0.28))) } }
        }
    }
}
