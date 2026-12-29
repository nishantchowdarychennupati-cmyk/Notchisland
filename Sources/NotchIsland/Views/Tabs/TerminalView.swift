import AppKit
import SwiftUI

/// Runs shell commands (zsh, with your login PATH) and keeps their output.
final class QuickTerminal: ObservableObject {
    struct Entry: Identifiable {
        let id = UUID()
        let command: String
        private(set) var output = ""
        /// The same in blocks, for showing it.
        private(set) var pieces = TextPieces()
        var status: Int32?

        init(command: String, output: String = "", status: Int32? = nil) {
            self.command = command
            self.status = status
            add(output)
        }

        mutating func add(_ text: String) {
            output += text
            pieces.append(output.utf8.count == text.utf8.count ? String(text.drop(while: \.isNewline)) : text)
            // Keep memory bounded for chatty commands.
            guard output.utf8.count > 400_000 else { return }
            output = String(output.suffix(300_000))
            pieces.keep(300_000)
        }
        var isRunning: Bool { status == nil }
    }

    static let defaultFavorites = ["uptime", "df -h /", "ipconfig getifaddr en0", "brew update && brew upgrade", "pmset -g batt"]

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var directory = FileManager.default.homeDirectoryForCurrentUser
    private var running: Process?

    var isRunning: Bool { running != nil }
    var directoryLabel: String { (directory.path as NSString).abbreviatingWithTildeInPath }

    func run(_ raw: String) {
        let command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, running == nil else { return }
        if command == "clear" { entries.removeAll(); return }
        // `cd` has to change our own working directory to stick.
        if command == "cd" || command.hasPrefix("cd ") {
            let target = command == "cd" ? "~" : String(command.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            let expanded = (target as NSString).expandingTildeInPath
            let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded) : directory.appendingPathComponent(expanded)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.standardized.path, isDirectory: &isDir), isDir.boolValue {
                directory = url.standardized
                append(Entry(command: command, output: "", status: 0))
            } else {
                append(Entry(command: command, output: "cd: no such directory: \(target)", status: 1))
            }
            return
        }

        append(Entry(command: command))
        let id = entries.last!.id
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-l", "-c", command]
        p.currentDirectoryURL = directory
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "dumb"
        env["NO_COLOR"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        // A letter can arrive in two halves: the end of a piece waits for the rest of it.
        var rest = Data()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            rest.append(data)
            let whole = Self.wholeLetters(in: rest)
            guard whole > 0 else { return }
            let text = String(decoding: rest.prefix(whole), as: UTF8.self)
            rest = Data(rest.dropFirst(whole))
            DispatchQueue.main.async { self?.gather(text, for: id) }
        }
        p.terminationHandler = { [weak self] proc in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                guard let self else { return }
                self.showGathered()
                if let i = self.entries.firstIndex(where: { $0.id == id }) { self.entries[i].status = proc.terminationStatus }
                self.running = nil
            }
        }
        do {
            try p.run()
            running = p
        } catch {
            if let i = entries.firstIndex(where: { $0.id == id }) {
                entries[i].add(error.localizedDescription)
                entries[i].status = -1
            }
        }
    }

    func stop() { running?.interrupt(); running?.terminate() }

    func clear() { entries.removeAll { !$0.isRunning } }

    private func append(_ entry: Entry) {
        entries.append(entry)
        if entries.count > 30 { entries.removeFirst(entries.count - 30) }
    }

    /// How many bytes from the start make up complete letters.
    static func wholeLetters(in data: Data) -> Int {
        let bytes = [UInt8](data.suffix(4))
        for back in 0..<bytes.count {
            let byte = bytes[bytes.count - 1 - back]
            if byte & 0b1100_0000 == 0b1000_0000 { continue }   // the middle of one
            let needs = byte < 0x80 ? 1 : (byte >= 0xF0 ? 4 : (byte >= 0xE0 ? 3 : 2))
            return needs > back + 1 ? data.count - back - 1 : data.count
        }
        return data.count
    }

    private var gathered = "", gatheredFor: UUID?, isWaiting = false

    /// Talkative commands send hundreds of scraps a second; the screen gets them ten times a second.
    private func gather(_ text: String, for id: UUID) {
        if gatheredFor != id { showGathered(); gatheredFor = id }
        gathered += text
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.isWaiting = false
            self?.showGathered()
        }
    }

    private func showGathered() {
        guard !gathered.isEmpty, let id = gatheredFor else { return }
        let text = gathered
        gathered = ""
        appendOutput(text, to: id)
    }

    private func appendOutput(_ text: String, to id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].add(text)
    }
}

/// Termi-Notch: saved commands one click away in the island, a full prompt in its window.
struct TerminalView: View {
    @ObservedObject var terminal: QuickTerminal
    @ObservedObject var prefs: Preferences
    let model: IslandModel
    @Environment(\.inModuleWindow) private var inWindow
    @State private var input = ""
    @State private var historyIndex: Int?
    /// Shows what comes in.
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            favourites
            output
            if inWindow { prompt } else { openPrompt }
        }
    }

    private var favourites: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(prefs.terminalFavorites, id: \.self) { command in
                    Button { terminal.run(command) } label: {
                        Text(command)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(.white.opacity(0.1)))
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(terminal.isRunning)
                    .contextMenu {
                        Button("Remove") { prefs.terminalFavorites.removeAll { $0 == command } }
                    }
                }
            }
        }
    }

    private var output: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 8) {
                if terminal.entries.isEmpty {
                    Text("Run a saved command above\(inWindow ? " or type one below" : ""). Right-click a command to remove it.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                }
                ForEach(terminal.entries) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text("❯").foregroundStyle(entry.status.map { $0 == 0 ? Color.green : Color.red } ?? .yellow)
                            Text(entry.command).foregroundStyle(.white)
                            if entry.isRunning { ProgressView().controlSize(.mini) }
                        }
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        if !entry.output.isEmpty {
                            LongText(pieces: entry.pieces)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.75))
                                .textSelection(.enabled)
                        }
                    }
                    .id(entry.id)
                    .contextMenu {
                        Button("Copy Output") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(entry.output, forType: .string)
                        }
                        if !prefs.terminalFavorites.contains(entry.command) {
                            Button("Save as Quick Command") { prefs.terminalFavorites.append(entry.command) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(StaysAtEnd(entries: terminal.entries.count, size: terminal.entries.last?.pieces.size ?? 0))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.45)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.08)))
        .modifier(StartsAtEnd())
    }

    private var prompt: some View {
        HStack(spacing: 6) {
            Text(terminal.directoryLabel)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.cyan.opacity(0.85))
                .lineLimit(1)
            Text("❯").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(.green)
            TextField("command", text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .focused($focused)
                .onSubmit(submit)
                .onKeyPress(.upArrow) { recall(-1); return .handled }
                .onKeyPress(.downArrow) { recall(1); return .handled }
            if terminal.isRunning {
                Button("Stop", action: terminal.stop).controlSize(.small)
            } else {
                Button { terminal.clear() } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).hint("Clear output")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.08)))
        .onAppear { focused = true }
    }

    private var openPrompt: some View {
        HStack {
            Button { model.openModuleWindow(.terminal) } label: {
                Label("Type a command…", systemImage: "keyboard")
            }
            .buttonStyle(PillButtonStyle())
            Spacer()
            if terminal.isRunning {
                Button("Stop", action: terminal.stop).buttonStyle(PillButtonStyle())
            } else if !terminal.entries.isEmpty {
                Button("Clear", action: terminal.clear).buttonStyle(PillButtonStyle())
            }
        }
    }

    private func submit() {
        let command = input
        input = ""
        historyIndex = nil
        terminal.run(command)
        focused = true
    }

    /// ↑/↓ walk back through earlier commands.
    private func recall(_ step: Int) {
        let history = terminal.entries.map(\.command)
        guard !history.isEmpty else { return }
        let next = min(max((historyIndex ?? history.count) + step, 0), history.count)
        historyIndex = next
        input = next < history.count ? history[next] : ""
    }
}

/// Opens at the end of what's there. What doesn't fill the box begins at its top, as in any terminal.
private struct StartsAtEnd: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.defaultScrollAnchor(.bottom, for: .initialOffset).defaultScrollAnchor(.top, for: .alignment)
        } else { content.defaultScrollAnchor(.bottom) }
    }
}

/// Keeps a growing text at its end, unless you've gone up to read something; the next command goes on at the end. (SwiftUI only
/// guesses how tall what it hasn't drawn yet will be, and comes to rest halfway down a very long text.)
private struct StaysAtEnd: NSViewRepresentable {
    let entries: Int, size: Int

    func makeNSView(context: Context) -> Keeper { Keeper() }

    func updateNSView(_ view: Keeper, context: Context) {
        if view.entries != entries { view.goToEnd() } else if view.size != size { view.grew() }
        (view.entries, view.size) = (entries, size)
    }

    final class Keeper: NSView {
        var entries = 0, size = 0
        private var follows = true, isByHand = false, isDue = false, looks = 0
        private var watches: [NSObjectProtocol] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func goToEnd() {
            follows = true
            grew()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watches.forEach(NotificationCenter.default.removeObserver)
            watches = []
            guard window != nil, let scroll = enclosingScrollView, let text = scroll.documentView else { return }
            text.postsFrameChangedNotifications = true
            scroll.contentView.postsFrameChangedNotifications = true
            watch(NSView.frameDidChangeNotification, of: text) { $0.look() }
            watch(NSView.frameDidChangeNotification, of: scroll.contentView) { $0.grew() }
            watch(NSScrollView.willStartLiveScrollNotification, of: scroll) { $0.isByHand = true }
            // (A mouse with a plain wheel only tells about each step.)
            watch(NSScrollView.didLiveScrollNotification, of: scroll) { if !$0.isByHand { $0.follows = $0.distance < 4 } }
            watch(NSScrollView.didEndLiveScrollNotification, of: scroll) {
                $0.isByHand = false
                $0.follows = $0.distance < 30
                $0.grew()
            }
            grew()
        }

        private func watch(_ name: Notification.Name, of object: AnyObject, _ then: @escaping (Keeper) -> Void) {
            watches.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self] _ in if let self { then(self) } })
        }

        /// How far the end is below what you see.
        private var distance: CGFloat {
            guard let scroll = enclosingScrollView, let text = scroll.documentView else { return 0 }
            return max(text.frame.height - scroll.contentView.bounds.height, 0) - scroll.contentView.bounds.origin.y
        }

        func grew() {
            looks = 0
            look()
        }

        /// Once what has changed is laid out. What comes into view then is measured for the first time, so it looks again after
        /// each step, but not for ever: its height stays a guess.
        private func look(after wait: Double = 0) {
            guard follows, !isByHand, !isDue, looks < 12 else { return }
            isDue = true
            looks += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self else { return }
                isDue = false
                guard follows, !isByHand, abs(distance) > 0.5, let scroll = enclosingScrollView else { return }
                let clip = scroll.contentView
                clip.setBoundsOrigin(NSPoint(x: clip.bounds.origin.x, y: clip.bounds.origin.y + distance))
                scroll.reflectScrolledClipView(clip)
                look(after: 0.05)
            }
        }

        deinit { watches.forEach(NotificationCenter.default.removeObserver) }
    }
}
