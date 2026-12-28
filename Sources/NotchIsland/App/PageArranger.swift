import AppKit
import PDFKit
import SwiftUI

/// The pages of a PDF on a table: move them, turn them, leave some out, and save them as a new PDF.
final class PageArranger: ObservableObject {
    private static var open: [URL: NSWindow] = [:]

    static func open(_ url: URL) {
        if let window = open[url] { NSApp.activate(ignoringOtherApps: true); return window.makeKeyAndOrderFront(nil) }
        guard let arranger = PageArranger(url) else { return Ask.sorry("The PDF can’t be opened", ConvertTrouble("It’s damaged, or it needs a password.")) }
        let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = url.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(white: 0.09, alpha: 1)
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 560, height: 420)
        window.contentView = NSHostingView(rootView: PageArrangerView(arranger: arranger))
        window.onEnd = { open[url] = nil }
        open[url] = window
        window.present()
    }

    struct Page: Identifiable, Equatable { let id: Int; var turn = 0 }

    let url: URL
    let pdf: PDFDocument
    @Published private(set) var pages: [Page]
    @Published var chosen: Set<Int> = []
    @Published private(set) var past: [[Page]] = []
    @Published private(set) var saved: URL?
    let pictures = NSCache<NSNumber, NSImage>()
    private let queue = DispatchQueue(label: "notchisland.pages", qos: .userInitiated)

    init?(_ url: URL) {
        guard let pdf = try? PDFTools.open(url) else { return nil }
        (self.url, self.pdf, pages) = (url, pdf, (0..<pdf.pageCount).map { Page(id: $0) })
    }

    func picture(_ index: Int, _ done: @escaping (NSImage) -> Void) {
        if let known = pictures.object(forKey: index as NSNumber) { return done(known) }
        queue.async { [weak self] in
            guard let self, let page = self.pdf.page(at: index), let image = PDFTools.picture(of: page, longSide: 420) else { return }
            let made = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            self.pictures.setObject(made, forKey: index as NSNumber)
            DispatchQueue.main.async { done(made) }
        }
    }

    private func change(_ work: () -> Void) { past.append(pages); saved = nil; withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { work() } }

    func move(_ id: Int, before other: Int) {
        guard id != other, let from = pages.firstIndex(where: { $0.id == id }), let to = pages.firstIndex(where: { $0.id == other }) else { return }
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { pages.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to) }
    }
    /// Called as a page is picked up, so that the whole journey is one step to undo.
    func begin() { if past.last != pages { past.append(pages) }; saved = nil }
    func turn() { change { for i in pages.indices where chosen.contains(pages[i].id) || chosen.isEmpty { pages[i].turn = (pages[i].turn + 90) % 360 } } }
    func remove() { guard chosen.count < pages.count else { NSSound.beep(); return }; change { pages.removeAll { chosen.contains($0.id) }; chosen = [] } }
    func undo() { guard let last = past.popLast() else { return }; withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) { pages = last } }
    var isChanged: Bool { pages != (0..<pdf.pageCount).map { Page(id: $0) } }

    func save() {
        let result = PDFDocument()
        for page in pages {
            guard let copy = pdf.page(at: page.id)?.copy() as? PDFPage else { continue }
            copy.rotation = (copy.rotation + page.turn) % 360
            result.insert(copy, at: result.pageCount)
        }
        let place = Work().place(for: url, name: url.deletingPathExtension().lastPathComponent + " (arranged)", ending: "pdf")
        do {
            let made = try Cook.finished(place) { if !result.write(to: $0) { throw ConvertTrouble("The PDF can't be written") } }
            withAnimation { saved = made }
        } catch { Ask.sorry("The PDF couldn’t be saved", error) }
    }
}

private struct PageArrangerView: View {
    @ObservedObject var arranger: PageArranger
    @State private var held: Int?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(arranger.url.deletingPathExtension().lastPathComponent).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Text(arranger.chosen.isEmpty ? "\(arranger.pages.count) pages · drag them where you want them" : "\(arranger.chosen.count) chosen").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                Button { arranger.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(arranger.past.isEmpty).keyboardShortcut("z", modifiers: .command).hint("Undo (⌘Z)")
                Button { arranger.turn() } label: { Image(systemName: "rotate.right") }.hint(arranger.chosen.isEmpty ? "Turn every page" : "Turn the chosen pages")
                Button { arranger.remove() } label: { Image(systemName: "trash") }.disabled(arranger.chosen.isEmpty).keyboardShortcut(.delete, modifiers: []).hint("Leave the chosen pages out")
            }
            .buttonStyle(IconButtonStyle(size: 32))
            .padding(.leading, 84)
            .padding(.trailing, 18)
            .frame(height: 58)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 170), spacing: 18)], spacing: 22) {
                    ForEach(Array(arranger.pages.enumerated()), id: \.element.id) { place, page in
                        PageCard(arranger: arranger, page: page, place: place + 1, isHeld: held == page.id)
                            .onDrag { held = page.id; arranger.begin(); return NSItemProvider(object: "\(page.id)" as NSString) }
                            .onDrop(of: [.text], delegate: PageDrop(page: page.id, held: $held, arranger: arranger))
                    }
                }
                .padding(24)
            }
            HStack(spacing: 12) {
                if let saved = arranger.saved { Button { NSWorkspace.shared.activateFileViewerSelecting([saved]) } label: { Label("Saved. Show in Finder", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.green) }.buttonStyle(.plain).transition(.opacity) }
                Spacer()
                Button("Close") { NSApp.keyWindow?.performClose(nil) }.buttonStyle(EditorButton(isMain: false)).frame(width: 110).keyboardShortcut(.cancelAction)
                Button("Save as New PDF") { arranger.save() }.buttonStyle(EditorButton(isMain: true)).frame(width: 170).disabled(!arranger.isChanged).keyboardShortcut("s", modifiers: .command)
            }
            .padding(16)
            .background(Color(white: 0.125))
        }
        .foregroundStyle(.white)
        .background(Color(white: 0.09).ignoresSafeArea())
        .ignoresSafeArea()
    }
}

private struct PageCard: View {
    @ObservedObject var arranger: PageArranger
    let page: PageArranger.Page
    let place: Int
    let isHeld: Bool
    @State private var image: NSImage?

    var body: some View {
        let isChosen = arranger.chosen.contains(page.id)
        VStack(spacing: 8) {
            ZStack {
                if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).rotationEffect(.degrees(Double(page.turn))).scaleEffect(page.turn % 180 == 0 ? 1 : 0.76) } else { RoundedRectangle(cornerRadius: 4).fill(.white.opacity(0.08)).aspectRatio(0.72, contentMode: .fit) }
            }
            .frame(height: 172)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(isChosen ? Color.accentColor.opacity(0.35) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isChosen ? Color.accentColor : .clear, lineWidth: 2))
            Text("\(place)").font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(.white.opacity(0.65)).contentTransition(.numericText())
        }
        .opacity(isHeld ? 0.35 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if isChosen { arranger.chosen.remove(page.id) } else { if !NSEvent.modifierFlags.contains(.command), !NSEvent.modifierFlags.contains(.shift) { arranger.chosen = [] }; arranger.chosen.insert(page.id) } }
        .onAppear { arranger.picture(page.id) { image = $0 } }
        .accessibilityLabel("Page \(page.id + 1), now \(place)")
    }
}

private struct PageDrop: DropDelegate {
    let page: Int
    @Binding var held: Int?
    let arranger: PageArranger

    /// The others make room while you're still holding it.
    func dropEntered(info: DropInfo) { if let held { arranger.move(held, before: page) } }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { held = nil; return true }
}
