import AppKit
import SwiftUI

/// What a document says, in a few lines, by the model on this Mac.
enum Summary {
    /// A long text is read part by part, then the notes are put together.
    static func write(_ text: String) async throws -> String {
        let clean = text.replacingOccurrences(of: "\n\n\n", with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 40 else { throw ConvertTrouble("There’s too little text in it") }
        var parts: [String] = [], rest = Substring(clean)
        while !rest.isEmpty, parts.count < 8 {
            var piece = rest.prefix(7500)
            // (Cut between paragraphs, not in the middle of one.)
            if piece.count < rest.count, let gap = piece.range(of: "\n", options: .backwards), piece.distance(from: piece.startIndex, to: gap.lowerBound) > 4000 { piece = piece[..<gap.lowerBound] }
            parts.append(String(piece))
            rest = rest.dropFirst(piece.count)
        }
        let how = "You summarise documents for a busy reader, in the language the document is written in. Use only what it says. Write Markdown: first one sentence with the most important thing, then up to six short bullet points starting with \"- \" with the key facts, amounts, dates and what somebody has to do. No introduction."
        if parts.count == 1 { return try await Intelligence.answer(parts[0], instructions: how) }
        var notes: [String] = []
        for part in parts { notes.append(try await Intelligence.answer(part, instructions: "List the most important facts, amounts, dates and tasks in this part of a longer document as short notes, in the language it's written in. Notes only.")) }
        return try await Intelligence.answer(notes.joined(separator: "\n"), instructions: how)
    }
}

final class SummaryWindow {
    private static var open: [NSWindow] = []

    static func show(_ summary: String, of file: URL) {
        let window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 460), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = file.lastPathComponent
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SummaryView(summary: summary, file: file))
        window.onEnd = { [weak window] in open.removeAll { $0 === window } }
        window.center()
        open.append(window)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

private struct SummaryView: View {
    let summary: String
    let file: URL
    @State private var saved: URL?
    @State private var isCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                FileThumbnail(url: file, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.deletingPathExtension().lastPathComponent).font(.system(size: 16, weight: .bold)).lineLimit(1)
                    Label("Summary by Apple Intelligence, on this Mac", systemImage: "sparkles").font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 44)
            .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(Prose(markdown: summary).blocks.enumerated()), id: \.offset) { _, block in SummaryBlock(block: block) }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 26)
                .padding(.bottom, 20)
            }
            Divider()
            HStack {
                Text("It can get things wrong. Check what matters.").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button(isCopied ? "Copied" : "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(summary, forType: .string); isCopied = true }
                Button(saved == nil ? "Save" : "Show in Finder") {
                    if let saved { return NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                    let place = Work().place(for: file, name: file.deletingPathExtension().lastPathComponent + " (summary)", ending: "md")
                    if (try? ("# \(file.deletingPathExtension().lastPathComponent)\n\n" + summary + "\n").write(to: place, atomically: true, encoding: .utf8)) != nil { saved = place }
                }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .padding(16)
        }
    }
}

private struct SummaryBlock: View {
    let block: Prose.Block

    var body: some View {
        switch block {
        case .heading(_, let spans): Text(Self.words(spans)).font(.system(size: 15, weight: .bold)).padding(.top, 4)
        case .paragraph(let spans): Text(Self.words(spans)).font(.system(size: 14)).lineSpacing(3)
        case .list(_, _, let items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(.tint).frame(width: 5, height: 5).offset(y: -3)
                        VStack(alignment: .leading, spacing: 6) { ForEach(Array(item.enumerated()), id: \.offset) { _, inner in SummaryBlock(block: inner) } }
                    }
                }
            }
        case .quote(let inner): VStack(alignment: .leading) { ForEach(Array(inner.enumerated()), id: \.offset) { _, inner in SummaryBlock(block: inner) } }.padding(.leading, 12).foregroundStyle(.secondary)
        case .code(let code, _): Text(code).font(.system(size: 12, design: .monospaced))
        default: EmptyView()
        }
    }

    private static func words(_ spans: [Prose.Span]) -> AttributedString {
        spans.reduce(into: AttributedString()) { all, span in
            var part = AttributedString(span.text)
            if span.style.contains(.bold) { part.inlinePresentationIntent = .stronglyEmphasized }
            if span.style.contains(.italic) { part.inlinePresentationIntent = .emphasized }
            all += part
        }
    }
}
