import AppKit
import NaturalLanguage
import SwiftUI

/// A window of its own for a tool that needs more room than the island has, or the keyboard.
enum ToolWindow {
    private static var open: [String: EditorWindow] = [:]

    static func show<Content: View>(_ id: String, _ title: String, _ size: NSSize, min: NSSize? = nil, onEnd: @escaping () -> Void = {}, @ViewBuilder _ content: () -> Content) {
        // (The island would hang over its upper edge.)
        if Toolbox.shared.model?.isPinned == false { Toolbox.shared.model?.close() }
        if let window = open[id] { return Front.show(window) }
        let window = EditorWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: content())
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = min ?? NSSize(width: size.width * 0.7, height: size.height * 0.7)
        window.setContentSize(size)
        window.onEnd = { open[id] = nil; onEnd() }
        open[id] = window
        window.present()
    }
    static func close(_ id: String) { open[id]?.close() }
    /// (Never pasted as well, whatever the settings say: nobody is writing in another app right now.)
    static func copy(_ text: String) { if let clipboard = Toolbox.shared.model?.clipboard { clipboard.withoutPasting { clipboard.copyText(text) } } }
}

// MARK: - Writing tools for what's selected

/// Select text anywhere and press ⌃⌥W: it's rewritten, corrected or answered on this Mac, and put back in its place.
final class WritingDesk: ObservableObject {
    static let shared = WritingDesk()
    @Published var text = ""
    @Published var answer = ""
    @Published var isBusy = false
    @Published var problem: String?
    private weak var app: NSRunningApplication?
    private var task: Task<Void, Never>?

    static let styles: [(String, String, String)] = [
        ("Fix", "checkmark.circle", "Correct spelling, grammar and punctuation. Change nothing else."),
        ("Friendly", "face.smiling", "Rewrite it so that it sounds warm and friendly, with the same meaning and about the same length."),
        ("Formal", "briefcase", "Rewrite it in a professional, polite tone, with the same meaning."),
        ("Shorter", "arrow.down.right.and.arrow.up.left", "Make it clearly shorter and keep everything that matters."),
        ("Longer", "arrow.up.left.and.arrow.down.right", "Say the same in more detail, without making up facts."),
        ("Simpler", "textformat.abc", "Rewrite it in plain words and short sentences that anyone understands."),
        ("Bullets", "list.bullet", "Turn it into short bullet points, each starting with \"- \".")
    ]

    func begin() {
        guard Toolbox.shared.mayReachApps() else { return }
        app = NSWorkspace.shared.frontmostApplication
        OtherText.selection { [self] found in
            guard let found, !found.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return Toolbox.shared.say("text.cursor", "Select some text first") }
            (text, answer, problem, isBusy) = (String(found.prefix(8000)), "", Intelligence.problem, false)
            ToolWindow.show("writing", "Writing Tools", NSSize(width: 520, height: 400), onEnd: { self.task?.cancel() }) { WritingView(desk: self) }
        }
    }

    func rewrite(_ how: String) {
        task?.cancel()
        isBusy = true
        problem = nil
        let text = text
        task = Task { @MainActor in
            do {
                let new = try await Intelligence.answer(text, instructions: how + " Keep the language it's written in. Reply with the new text only, without an introduction or quotation marks.")
                guard !Task.isCancelled else { return }
                answer = new.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            isBusy = false
        }
    }

    func putBack() {
        let new = answer, app = app
        ToolWindow.close("writing")
        app?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { OtherText.put(new) }
    }
}

private struct WritingView: View {
    @ObservedObject var desk: WritingDesk
    @State private var own = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 106), spacing: 8)], spacing: 8) {
                ForEach(WritingDesk.styles, id: \.0) { style in
                    Button { desk.rewrite(style.2) } label: { Label(style.0, systemImage: style.1).frame(maxWidth: .infinity) }.controlSize(.large)
                }
            }
            .disabled(desk.isBusy)
            TextField("Or say what to change: “as a tweet”, “in Spanish”…", text: $own).textFieldStyle(.roundedBorder).onSubmit { if !own.isEmpty { desk.rewrite(own) } }
            ScrollView {
                Text(desk.answer.isEmpty ? desk.text : desk.answer).textSelection(.enabled).foregroundStyle(desk.answer.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5)))
            .overlay { if desk.isBusy { ProgressView() } }
            if let problem = desk.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange) }
            HStack {
                Text("By Apple Intelligence, on this Mac").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") { ToolWindow.copy(desk.answer) }.disabled(desk.answer.isEmpty)
                Button("Replace") { desk.putBack() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(desk.answer.isEmpty)
            }
            .controlSize(.large)
        }
        .padding(18)
    }
}

// MARK: - Small things with text

enum TextDesk {
    static func stats() {
        guard Toolbox.shared.mayReachApps() else { return }
        OtherText.selection { text in
            let whole = text ?? "", board = whole.isEmpty ? NSPasteboard.general.string(forType: .string) ?? "" : whole
            guard !board.isEmpty else { return Toolbox.shared.say("text.cursor", "Select some text first") }
            let stats = TextSense.stats(board)
            var more = [stats.sentences == 1 ? "1 sentence" : "\(stats.sentences) sentences", stats.lines == 1 ? "1 line" : "\(stats.lines) lines"]
            // (Short enough for the card. What a grade means is in the window for synonyms.)
            if let verdict = stats.verdict { more.append("\(verdict) to read") }
            if whole.isEmpty { more.append("copied text") }
            Toolbox.shared.card("stats", "textformat.123", .teal, stats.short, more.joined(separator: " · "), for: 9)
        }
    }

    /// The text on the clipboard with its formatting, as Markdown.
    static func markdownFromClipboard() {
        let board = NSPasteboard.general
        var html = board.string(forType: .html)
        if html == nil, let data = board.data(forType: .rtf), let rich = NSAttributedString(rtf: data, documentAttributes: nil),
           let made = try? rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.html]) { html = String(data: made, encoding: .utf8) }
        guard let html else { return Toolbox.shared.say("doc.richtext", "No formatted text on the clipboard") }
        ToolWindow.copy(Prose(html: html).markdown().trimmingCharacters(in: .whitespacesAndNewlines))
        Toolbox.shared.say("doc.richtext", "Markdown copied")
    }

    /// Markdown on the clipboard, as formatted text for Mail, Pages or Word.
    static func richFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return Toolbox.shared.say("doc.richtext", "No text on the clipboard") }
        let html = "<meta charset=\"utf-8\"><div style=\"font-family:-apple-system,Helvetica,sans-serif;font-size:13px\">" + Prose(markdown: text).htmlBody() + "</div>"
        guard let rich = NSAttributedString(html: Data(html.utf8), documentAttributes: nil) else { return }
        let item = NSPasteboardItem()
        item.setString(html, forType: .html)
        if let rtf = rich.rtf(from: NSRange(location: 0, length: rich.length)) { item.setData(rtf, forType: .rtf) }
        item.setString(text, forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
        Toolbox.shared.say("doc.richtext", "Formatted text copied")
    }

    /// The last two texts you copied, with what changed between them.
    static func compareCopies() {
        let texts = (Toolbox.shared.model?.clipboard.items ?? []).filter { $0.kind != .image && $0.kind != .file }.map(\.text)
        guard texts.count > 1 else { return Toolbox.shared.say("arrow.left.arrow.right", "Copy two texts first") }
        compare(texts[1], texts[0])
    }
    static func compare(_ old: String, _ new: String) {
        ToolWindow.close("diff")
        ToolWindow.show("diff", "What Changed", NSSize(width: 720, height: 500)) { DifferenceView(old: old, new: new) }
    }
}

private struct DifferenceView: View {
    @State var old: String
    @State var new: String
    @State private var pieces: [TextSense.Piece] = []
    @State private var edits = false

    private var shown: AttributedString {
        pieces.reduce(into: AttributedString()) { all, piece in
            var part = AttributedString(piece.text)
            if piece.kind == .gone { part.foregroundColor = .red; part.strikethroughStyle = .single; part.backgroundColor = .red.opacity(0.14) }
            if piece.kind == .new { part.foregroundColor = .green; part.backgroundColor = .green.opacity(0.16) }
            all += part
        }
    }
    private func count(_ kind: TextSense.Piece.Kind) -> Int { pieces.filter { $0.kind == kind }.reduce(0) { $0 + TextSense.stats($1.text).words } }

    var body: some View {
        VStack(spacing: 12) {
            if edits {
                HStack(spacing: 12) {
                    TextEditor(text: $old)
                    TextEditor(text: $new)
                }
                .font(.body.monospaced())
            } else {
                ScrollView { Text(shown).font(.body).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.background))
            }
            HStack {
                Text(pieces.allSatisfy { $0.kind == .same } ? "The two are the same" : "Added: \(count(.new)) · Removed: \(count(.gone))").foregroundStyle(.secondary)
                Spacer()
                Button("Swap") { (old, new) = (new, old); look() }
                Button(edits ? "Compare" : "Edit Both") { edits.toggle(); if !edits { look() } }
            }
            .controlSize(.large)
        }
        .padding(16)
        .onAppear(perform: look)
    }
    private func look() {
        let (a, b) = (old, new)
        Task { let found = await Task.detached { TextSense.difference(from: a, to: b) }.value; pieces = found }
    }
}

// MARK: - Words

private struct WordsView: View {
    @State private var word = ""
    @State private var groups: [(String, [String])] = []
    @State private var isBusy = false
    @State private var text = ""
    @State private var task: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("A word", text: $word).textFieldStyle(.roundedBorder).font(.title3).onSubmit(look)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(groups, id: \.0) { name, words in
                        VStack(alignment: .leading, spacing: 7) {
                            Text(name).font(.headline)
                            if words.isEmpty { Text("Nothing found").foregroundStyle(.secondary) }
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], alignment: .leading, spacing: 6) {
                                ForEach(words, id: \.self) { other in
                                    Button { ToolWindow.copy(other) } label: { Text(other).lineLimit(1).frame(maxWidth: .infinity) }.help("Copy “\(other)”").contextMenu { Button("Look Up") { word = other; look() } }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            Text("How hard is a text to read?").font(.headline)
            TextEditor(text: $text).frame(height: 76).clipShape(RoundedRectangle(cornerRadius: 8))
            let stats = TextSense.stats(text)
            Text(stats.words == 0 ? "Paste or type it here" : stats.short + (stats.verdict.map { " · \($0), US grade \(Int((stats.grade ?? 0).rounded()))" } ?? "")).foregroundStyle(.secondary)
            Text("Synonyms and rhymes come from Datamuse, a free word service. Only the word is sent.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
    }

    private func look() {
        let asked = word.trimmingCharacters(in: .whitespaces)
        guard !asked.isEmpty else { return }
        task?.cancel()
        task = Task {
            async let same = Self.ask("rel_syn", asked), like = Self.ask("ml", asked), rhymes = Self.ask("rel_rhy", asked), near = Self.ask("rel_ant", asked)
            var (a, b) = await (same, like)
            if a.isEmpty, b.isEmpty, let model = NLEmbedding.wordEmbedding(for: NLLanguageRecognizer.dominantLanguage(for: asked) ?? .english) { b = model.neighbors(for: asked.lowercased(), maximumCount: 24).map(\.0) }
            b.removeAll { a.contains($0) }
            let found = await [("Synonyms", a), ("Similar", b), ("Opposites", near), ("Rhymes", rhymes)]
            guard !Task.isCancelled else { return }
            groups = found.filter { !$0.1.isEmpty || $0.0 == "Synonyms" }
        }
    }
    private static func ask(_ relation: String, _ word: String) async -> [String] {
        var link = URLComponents(string: "https://api.datamuse.com/words")!
        link.queryItems = [.init(name: relation, value: word), .init(name: "max", value: "28")]
        guard let url = link.url, let (data, _) = try? await URLSession.shared.data(from: url), let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { $0["word"] as? String }
    }
}
extension TextDesk { static func words() { ToolWindow.show("words", "Words", NSSize(width: 480, height: 580)) { WordsView() } } }

// MARK: - Scratchpad with tabs

struct Scratch: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = "Untitled"
    var text = ""
}

/// Pages for code and notes, coloured the way they're written. They're there again the next time.
final class ScratchDesk: ObservableObject {
    static let shared = ScratchDesk()
    let store = Saved("scratch", [Scratch(name: "Scratch")], inFile: true)
    @Published var open: UUID?

    static func show() { ToolWindow.show("scratch", "Scratchpad", NSSize(width: 760, height: 520), onEnd: { shared.store.save() }) { ScratchView(desk: shared, store: shared.store) } }
}

private struct ScratchView: View {
    @ObservedObject var desk: ScratchDesk
    @ObservedObject var store: Saved<[Scratch]>
    private var index: Int { store.v.firstIndex { $0.id == desk.open } ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.v) { page in
                            let isOpen = page.id == store.v[index].id
                            Button { desk.open = page.id } label: { Text(Self.name(page)).lineLimit(1).frame(maxWidth: 150).padding(.horizontal, 12).frame(height: 26).background(Capsule().fill(isOpen ? Color.accentColor : Color.primary.opacity(0.07))).foregroundStyle(isOpen ? .white : .primary) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button("Rename…") { if let name = Ask.words("Rename this page", "", start: page.name), let i = store.v.firstIndex(where: { $0.id == page.id }) { store.v[i].name = name } }
                                    Button("Delete", role: .destructive) { remove(page) }.disabled(store.v.count < 2)
                                }
                        }
                    }
                }
                Button { let new = Scratch(); store.v.append(new); desk.open = new.id } label: { Image(systemName: "plus") }.help("New page")
                Button { ToolWindow.copy(store.v[index].text) } label: { Image(systemName: "doc.on.doc") }.help("Copy it all")
                Button(action: save) { Image(systemName: "square.and.arrow.down") }.help("Save as a file")
            }
            .padding(10)
            Divider()
            CodeEditor(text: Binding(get: { store.v[index].text }, set: { store.v[index].text = $0 })).id(store.v[index].id)
            Divider()
            let stats = TextSense.stats(store.v[index].text)
            Text("\(stats.lines) lines · \(stats.short)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 6)
        }
    }
    private static func name(_ page: Scratch) -> String {
        guard page.name == "Untitled", let line = page.text.split(separator: "\n").first?.trimmingCharacters(in: .whitespaces), !line.isEmpty else { return page.name }
        return String(line.prefix(24))
    }
    private func remove(_ page: Scratch) {
        if !page.text.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Delete “\(Self.name(page))”?"
            alert.informativeText = "Its text can’t be brought back."
            alert.addButton(withTitle: "Delete"); alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        guard store.v.count > 1 else { return }
        store.v.removeAll { $0.id == page.id }
    }
    private func save() {
        let panel = NSSavePanel(), page = store.v[index]
        panel.nameFieldStringValue = Self.name(page) + ".txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try page.text.write(to: url, atomically: true, encoding: .utf8) } catch { Ask.sorry("It couldn’t be saved", error) }
    }
}

/// A text view that colours words, texts, numbers and remarks, in whatever language it happens to be.
private struct CodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView(), view = scroll.documentView as! NSTextView
        view.delegate = context.coordinator
        view.isRichText = false
        view.allowsUndo = true
        view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.textContainerInset = NSSize(width: 10, height: 12)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.usesFindBar = true
        view.string = text
        context.coordinator.colour(view)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let view = scroll.documentView as? NSTextView, view.string != text else { return }
        view.string = text
        context.coordinator.colour(view)
    }
    func makeCoordinator() -> Coordinator { Coordinator($text) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        private var work: DispatchWorkItem?
        init(_ text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
            work?.cancel()
            let work = DispatchWorkItem { [weak self, weak view] in if let view { self?.colour(view) } }
            self.work = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }

        private static let words = "func|let|var|if|else|for|while|return|import|class|struct|enum|switch|case|default|guard|in|do|try|catch|throw|throws|async|await|public|private|static|final|extension|protocol|def|elif|lambda|None|True|False|from|as|with|pass|yield|const|function|new|this|self|null|nil|undefined|true|false|interface|type|export|void|int|float|double|string|bool|fn|mut|impl|pub|use|mod|match|package|SELECT|FROM|WHERE|JOIN|ON|AND|OR|NOT|INSERT|INTO|VALUES|UPDATE|SET|DELETE|CREATE|TABLE|ORDER|GROUP|BY|LIMIT"
        private static let rules: [(NSRegularExpression, NSColor)] = [
            (#"\b(\#(words))\b"#, .systemPink), (#"\b0x[0-9a-fA-F]+\b|\b\d+(\.\d+)?\b"#, .systemBlue), (#""(\\.|[^"\\\n])*"|'(\\.|[^'\\\n])*'|`[^`\n]*`"#, .systemRed),
            (#"(?m)(?<![:\w])//.*$|(?m)^\s*#(?![0-9a-fA-F]{6}\b).*$|(?m)^\s*--.*$|/\*[\s\S]*?\*/"#, .systemGray)
        ].compactMap { pattern, colour in (try? NSRegularExpression(pattern: pattern)).map { ($0, colour) } }

        /// (Only how it's shown: what's saved and undone is the plain text.)
        func colour(_ view: NSTextView) {
            guard let layout = view.layoutManager else { return }
            let all = NSRange(location: 0, length: (view.string as NSString).length)
            layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
            guard all.length < 120_000 else { return }
            for (rule, colour) in Self.rules {
                rule.enumerateMatches(in: view.string, range: all) { match, _, _ in if let match { layout.addTemporaryAttribute(.foregroundColor, value: colour, forCharacterRange: match.range) } }
            }
        }
    }
}

// MARK: - Colours

enum ColourDesk {
    static func show() { ToolWindow.show("colours", "Colours & Contrast", NSSize(width: 560, height: 520)) { PaletteView(box: Toolbox.shared, prefs: Preferences.shared) } }

    static func nsColor(_ hex: String) -> NSColor { let p = Contrast.parts(hex) ?? (0, 0, 0); return NSColor(srgbRed: p.r, green: p.g, blue: p.b, alpha: 1) }
    static func text(_ hex: String, as kind: String) -> String {
        guard let p = Contrast.parts(hex) else { return hex }
        func n(_ v: Double) -> String { String(format: "%g", (v * 1000).rounded() / 1000) }
        let r = Int((p.r * 255).rounded()), g = Int((p.g * 255).rounded()), b = Int((p.b * 255).rounded()), c = nsColor(hex)
        switch kind {
        case "RGB": return "rgb(\(r), \(g), \(b))"
        case "HSL":
            let light = (max(p.r, p.g, p.b) + min(p.r, p.g, p.b)) / 2, span = max(p.r, p.g, p.b) - min(p.r, p.g, p.b), full = span == 0 ? 0 : span / (1 - abs(2 * light - 1))
            return "hsl(\(Int((c.hueComponent * 360).rounded())), \(Int((full * 100).rounded()))%, \(Int((light * 100).rounded()))%)"
        case "SwiftUI": return "Color(red: \(n(p.r)), green: \(n(p.g)), blue: \(n(p.b)))"
        case "UIColor": return "UIColor(red: \(n(p.r)), green: \(n(p.g)), blue: \(n(p.b)), alpha: 1)"
        default: return hex
        }
    }
}

private struct PaletteView: View {
    @ObservedObject var box: Toolbox
    @ObservedObject var prefs: Preferences
    @State private var front = "#FFFFFF"
    @State private var back = "#1F6FEB"
    @AppStorage("colourForm") private var form = "HEX"

    private func swatch(_ hex: String, _ remove: (() -> Void)?) -> some View {
        Button { ToolWindow.copy(ColourDesk.text(hex, as: form)) } label: {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: ColourDesk.nsColor(hex))).frame(height: 44).overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.12)))
                Text(hex).font(.caption.monospacedDigit())
            }
        }
        .buttonStyle(.plain)
        .help("Copy")
        .contextMenu {
            Button("Use as Text Colour") { front = hex }
            Button("Use as Background") { back = hex }
            ForEach(box.s.palettes) { palette in Button("Add to \(palette.name)") { add(hex, to: palette) } }
            if let remove { Divider(); Button("Remove", role: .destructive, action: remove) }
        }
    }
    private func add(_ hex: String, to palette: Palette) { if let i = box.s.palettes.firstIndex(where: { $0.id == palette.id }), !box.s.palettes[i].colours.contains(hex) { box.s.palettes[i].colours.append(hex) } }
    private let grid = [GridItem(.adaptive(minimum: 74), spacing: 10)]

    private func picked(_ hex: Binding<String>) -> Binding<Color> {
        Binding(get: { Color(nsColor: ColourDesk.nsColor(hex.wrappedValue)) }, set: { new in
            guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
            hex.wrappedValue = String(format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let ratio = Contrast.ratio(front, back) ?? 1
            HStack(spacing: 16) {
                Text("Can you read this?").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color(nsColor: ColourDesk.nsColor(front)))
                    .frame(maxWidth: .infinity, minHeight: 84).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: ColourDesk.nsColor(back))))
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(format: "%.2f : 1", ratio)).font(.title2.weight(.bold).monospacedDigit())
                    Text(Contrast.verdict(ratio)).foregroundStyle(ratio >= 4.5 ? .green : ratio >= 3 ? .orange : .red)
                    HStack { ColorPicker("Text", selection: picked($front), supportsOpacity: false); ColorPicker("Background", selection: picked($back), supportsOpacity: false) }.labelsHidden()
                }
                .frame(width: 150, alignment: .leading)
            }
            .padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Picker("Copy as", selection: $form) { ForEach(["HEX", "RGB", "HSL", "SwiftUI", "UIColor"], id: \.self) { Text($0) } }.fixedSize()
                        Spacer()
                        Button("Pick from the Screen") { Toolbox.shared.model?.screenCapture.pickColor() }
                    }
                    if !prefs.recentColors.isEmpty {
                        Text("Picked lately").font(.headline)
                        LazyVGrid(columns: grid, spacing: 10) { ForEach(prefs.recentColors, id: \.self) { swatch($0, nil) } }
                    }
                    ForEach(box.s.palettes) { palette in
                        HStack {
                            Text(palette.name).font(.headline)
                            Spacer()
                            Menu {
                                Button("Rename…") { if let name = Ask.words("Rename the palette", "", start: palette.name), let i = box.s.palettes.firstIndex(where: { $0.id == palette.id }) { box.s.palettes[i].name = name } }
                                Button("Copy All") { ToolWindow.copy(palette.colours.map { ColourDesk.text($0, as: form) }.joined(separator: "\n")) }
                                Button("Delete", role: .destructive) { box.s.palettes.removeAll { $0.id == palette.id } }
                            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                        }
                        if palette.colours.isEmpty { Text("Right-click a colour to add it here").foregroundStyle(.secondary) }
                        LazyVGrid(columns: grid, spacing: 10) { ForEach(palette.colours, id: \.self) { hex in swatch(hex) { if let i = box.s.palettes.firstIndex(where: { $0.id == palette.id }) { box.s.palettes[i].colours.removeAll { $0 == hex } } } } }
                    }
                    Button("New Palette") { if let name = Ask.words("New palette", "", start: "Project") { box.s.palettes.append(Palette(name: name, colours: [])) } }
                }
                .padding(18)
            }
        }
    }
}
