import SwiftUI

/// The converter without dragging: choose or paste files, pick a slice of the ring, and see what you've made lately.
struct ConvertView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var ring: RingModel
    @ObservedObject private var converter = Converter.shared
    @ObservedObject var prefs: Preferences

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        ring = model.ring
        self.prefs = prefs
    }

    var body: some View {
        ZStack {
            if ring.isPicking { picking.transition(.opacity) } else { desk.transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.18), value: ring.isPicking)
    }

    // MARK: The ring, to click

    private var picking: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Button { ring.letGo() } label: { Label("Back", systemImage: "chevron.left") }.buttonStyle(PillButtonStyle())
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            ConvertRing(ring: ring) { recipe in model.convert(recipe, ring.files, size: ring.size) }
                .onContinuousHover { phase in
                    if case .active(let point) = phase { ring.point(at: RingSpace.place(point, width: RingSpace.outer * 2 + 24)) } else { ring.point(at: nil) }
                }
                .background(OptionKey { ring.hold(option: $0) })
            VStack(alignment: .trailing, spacing: 6) {
                if ring.kind == .photo || ring.kind == .pdf || ring.kind == .slides {
                    PictureChoices(prefs: prefs)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .topTrailing)
        }
    }

    // MARK: Files in, and what came out

    private var desk: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                if let progress = converter.progress {
                    ConvertProgress(progress: progress)
                } else {
                    Text("Turn it into anything").font(.system(size: 17, weight: .bold))
                    Text("Drag files onto the notch, or start here.").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.6)).padding(.top, 2)
                    Spacer(minLength: 8)
                    HStack(spacing: 8) {
                        Button { model.chooseFiles() } label: { Label("Choose…", systemImage: "folder.fill") }.buttonStyle(PillButtonStyle(tint: .white, prominent: true, large: true))
                        Button { model.pasteFiles() } label: { Label("Paste", systemImage: "doc.on.clipboard.fill") }.buttonStyle(PillButtonStyle(large: true))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    CardTitle("Made Lately", symbol: "clock.arrow.circlepath", color: .white.opacity(0.7))
                    Spacer()
                    if !converter.recent.isEmpty { Button { withAnimation(islandSpring) { converter.clearRecent() } } label: { Image(systemName: "xmark") }.buttonStyle(IconButtonStyle(size: 20)).hint("Forget this list. The files stay.") }
                }
                if converter.recent.isEmpty { EmptyHint(symbol: "square.stack.3d.up", text: "What you make shows up here") } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 2) { ForEach(converter.recent.prefix(10)) { RecentConversion(record: $0) } }
                    }
                }
            }
            .movesAlong(with: converter.recent.map(\.id))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
    }
}

/// How big and how good pictures become.
struct PictureChoices: View {
    @ObservedObject var prefs: Preferences
    static let sides: [(Int, String)] = [(0, "Original size"), (3840, "3840 px (4K)"), (2560, "2560 px"), (1920, "1920 px (Full HD)"), (1280, "1280 px (HD)"), (800, "800 px")]
    static let qualities: [(Double, String)] = [(0.95, "Best"), (0.9, "High"), (0.8, "Balanced"), (0.65, "Small file")]

    var body: some View {
        ChoiceButton(value: $prefs.convertLongSide, options: Self.sides.contains { $0.0 == prefs.convertLongSide } ? Self.sides : Self.sides + [(prefs.convertLongSide, "\(prefs.convertLongSide) px")])
            .help("The longest side a picture may have")
        ChoiceButton(value: Binding(get: { Self.qualities.min { abs($0.0 - prefs.convertQuality) < abs($1.0 - prefs.convertQuality) }?.0 ?? 0.9 }, set: { prefs.convertQuality = $0 }), options: Self.qualities.map { ($0.0, $0.0 > 0.85 ? "\($0.1) quality" : $0.1) })
            .help("For JPG, HEIC, AVIF and WebP")
    }
}

private struct ConvertProgress: View {
    let progress: Converter.Progress

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: Symbol.first(progress.symbol, "arrow.2.squarepath")).font(.system(size: 18, weight: .semibold)).symbolEffect(.pulse)
                Text(progress.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Spacer(minLength: 4)
                Text("\(Int(progress.fraction * 100))%").font(.system(size: 14, weight: .semibold)).monospacedDigit().contentTransition(.numericText()).animation(.easeOut(duration: 0.2), value: progress.fraction)
            }
            LevelBar(value: progress.fraction, color: .white)
            Button("Cancel") { Converter.shared.cancel() }.buttonStyle(PillButtonStyle())
        }
    }
}

private struct RecentConversion: View {
    let record: Converter.Record
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            if let first = record.urls.first { FileThumbnail(url: first, size: 26).overlay(DragAllHandle(urls: record.urls)) }
            VStack(alignment: .leading, spacing: 0) {
                Text(record.urls.count == 1 ? record.urls[0].lastPathComponent : record.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text(record.sizes ?? record.date.formatted(.relative(presentation: .named))).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if hovering {
                Button { withAnimation(islandSpring) { Converter.shared.undo(record) } } label: { Image(systemName: "arrow.uturn.backward") }.buttonStyle(IconButtonStyle(size: 24)).hint("Take it back: the result goes to the Trash")
            } else if let saved = record.saved, saved >= 5 { Text("−\(saved)%").font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(.green) }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(hovering ? 0.09 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in withAnimation(.easeOut(duration: 0.14)) { hovering = inside } }
        .onTapGesture { NSWorkspace.shared.activateFileViewerSelecting(record.urls) }
        .help("Show in Finder. Drag the icon to use it straight away")
    }
}

/// Tells when ⌥ is pressed and let go, while it's on screen.
struct OptionKey: NSViewRepresentable {
    let changed: (Bool) -> Void

    final class Coordinator { var monitors: [Any] = []; var changed: (Bool) -> Void = { _ in }; deinit { monitors.forEach(NSEvent.removeMonitor) } }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let keeper = context.coordinator
        keeper.changed = changed
        let tell: (NSEvent) -> Void = { [weak keeper] in keeper?.changed($0.modifierFlags.contains(.option)) }
        keeper.monitors = [NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: tell), NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { tell($0); return $0 }].compactMap { $0 }
        return NSView()
    }
    func updateNSView(_ view: NSView, context: Context) { context.coordinator.changed = changed }
}
