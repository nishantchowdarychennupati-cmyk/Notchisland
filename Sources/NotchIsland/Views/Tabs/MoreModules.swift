import AppKit
import NaturalLanguage
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// MARK: - Screen Time

struct ScreenTimeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var tracker: ScreenTimeTracker

    var body: some View {
        let today = tracker.today()
        let total = tracker.todayTotal
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Today", systemImage: "hourglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(.cyan)
                Text(formatDuration(total)).font(.system(size: 26, weight: .semibold)).monospacedDigit()
                let week = tracker.week()
                let peak = max(week.map(\.seconds).max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(week, id: \.day) { entry in
                        VStack(spacing: 2) {
                            Capsule()
                                .fill(Calendar.current.isDateInToday(entry.day) ? Color.cyan : Color.white.opacity(0.3))
                                .frame(width: 10, height: max(3, 40 * entry.seconds / peak))
                            Text(entry.day, format: .dateTime.weekday(.narrow))
                                .font(.system(size: 8)).foregroundStyle(.white.opacity(0.5))
                        }
                    }
                }
                .frame(height: 52, alignment: .bottom)
                .help("Last 7 days")
            }
            .padding(10)
            .frame(width: 150)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .islandCard()

            VStack(alignment: .leading, spacing: 4) {
                Text("MOST USED").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                if today.isEmpty {
                    Text(model.prefs.screenTimeEnabled ? "Counting starts now." : "Screen Time is off in Settings.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(today.prefix(8)) { usage in
                            HStack(spacing: 6) {
                                Group {
                                    if let icon = tracker.icon(for: usage.bundleID) {
                                        Image(nsImage: icon).resizable()
                                    } else {
                                        Image(systemName: "app.fill")
                                    }
                                }
                                .frame(width: 16, height: 16)
                                Text(usage.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                                    .frame(width: 110, alignment: .leading)
                                LevelBar(value: total > 0 ? usage.seconds / (today.first?.seconds ?? 1) : 0, color: .cyan)
                                Text(formatDuration(usage.seconds)).font(.system(size: 10)).monospacedDigit()
                                    .frame(width: 52, alignment: .trailing)
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
        }
    }
}

// MARK: - Bluetooth

struct BluetoothView: View {
    @ObservedObject var bluetooth: BluetoothService
    let accent: Color
    @State private var first = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Bluetooth", systemImage: "dot.radiowaves.left.and.right")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.blue)
                Spacer()
                Button { bluetooth.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(IconButtonStyle(size: 20))
                Button { SystemSettingsLink.openPane("com.apple.BluetoothSettings") } label: { Image(systemName: "gearshape") }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .help("Bluetooth settings")
            }
            if bluetooth.devices.isEmpty {
                Text("No paired devices yet (or NotchIsland needs Bluetooth permission).")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            ScrollViewReader { proxy in
            HStack(spacing: 4) {
                if bluetooth.devices.count > 4 {
                    pageButton("chevron.left", disabled: first == 0) {
                        first = max(first - 3, 0)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            proxy.scrollTo(bluetooth.devices[first].id, anchor: .leading)
                        }
                    }
                }
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 8) {
                    ForEach(bluetooth.devices) { device in
                        Button { bluetooth.toggle(device) } label: {
                            VStack(spacing: 4) {
                                ZStack {
                                    Circle().fill(device.connected ? accent : Color.white.opacity(0.12)).frame(width: 40, height: 40)
                                    if bluetooth.busy.contains(device.id) {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: device.symbol).font(.system(size: 17))
                                            .foregroundStyle(device.connected ? Color.black : Color.white)
                                    }
                                }
                                Text(device.name).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                                Text(device.battery ?? (device.connected ? "Connected" : "Not connected"))
                                    .font(.system(size: 9)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                            }
                            .frame(width: 92)
                        }
                        .buttonStyle(PressableStyle())
                        .help(device.connected ? "Disconnect \(device.name)" : "Connect \(device.name)")
                        .id(device.id)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 6)
            }
            // Soft fade at the edges hints that there's more to scroll.
            .mask(
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                       .init(color: .black, location: 0.96), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            )
                if bluetooth.devices.count > 4 {
                    pageButton("chevron.right", disabled: first >= bluetooth.devices.count - 1) {
                        first = min(first + 3, bluetooth.devices.count - 1)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            proxy.scrollTo(bluetooth.devices[first].id, anchor: .leading)
                        }
                    }
                }
            }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .islandCard()
        .onChange(of: bluetooth.devices.count) { _, _ in first = 0 }
    }

    private func pageButton(_ symbol: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(IconButtonStyle(size: 22))
            .disabled(disabled)
            .opacity(disabled ? 0.3 : 1)
    }
}

// MARK: - Translate

/// Translates the last text you copied, on this Mac (Apple's Translation, macOS 15 or later).
struct TranslateView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
        ("pt", "Portuguese"), ("hi", "Hindi"), ("zh", "Chinese"), ("ja", "Japanese"), ("ko", "Korean"),
        ("ar", "Arabic"), ("ru", "Russian"), ("nl", "Dutch"), ("tr", "Turkish"), ("pl", "Polish"),
        ("id", "Indonesian"), ("th", "Thai"), ("vi", "Vietnamese"), ("uk", "Ukrainian")
    ]

    var body: some View {
        if #available(macOS 15.0, *) {
            #if canImport(Translation)
            TranslatePanel(model: model, prefs: prefs)
            #else
            unavailable
            #endif
        } else {
            unavailable
        }
    }

    private var unavailable: some View {
        PermissionPrompt(symbol: "character.bubble", title: "Translation needs macOS 15",
                         message: "Apple's on-device translation arrived in macOS 15 Sequoia.",
                         buttonTitle: "OK") {}
    }
}

#if canImport(Translation)
@available(macOS 15.0, *)
struct TranslatePanel: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @Environment(\.inModuleWindow) private var inWindow
    @State private var source = ""
    @State private var result = ""
    @State private var error: String?
    @State private var configuration: TranslationSession.Configuration?
    /// A language that has to be downloaded once before translating (source → target).
    @State private var missing: (source: Locale.Language, target: Locale.Language)?
    @State private var downloading = false
    @State private var working = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("COPIED TEXT").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Button { loadClipboard() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(IconButtonStyle(size: 18))
                        .help("Use what's on the clipboard now")
                }
                ScrollView { Text(source.isEmpty ? "Copy some text, then open this tab." : source)
                    .font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(source.isEmpty ? Color.white.opacity(0.4) : Color.white.opacity(0.8)) }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Picker("", selection: $prefs.translateTarget) {
                        ForEach(TranslateView.languages, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(width: 120)
                    if working || downloading { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button { model.clipboard.copyText(result) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(IconButtonStyle(size: 18))
                        .disabled(result.isEmpty)
                        .help("Copy the translation")
                }
                if let missing {
                    downloadPrompt(missing)
                } else {
                    ScrollView {
                        Text(error ?? (result.isEmpty ? "…" : result))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(error == nil ? Color.white : Color.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
        }
        .onAppear { loadClipboard() }
        .onChange(of: prefs.translateTarget) { _, _ in translate() }
        .translationTask(configuration) { session in
            do {
                if missing != nil {
                    // Shows macOS's download prompt (only ever from the Translate window, which stays open).
                    downloading = true
                    try await session.prepareTranslation()
                    downloading = false
                    missing = nil
                }
                let response = try await session.translate(source)
                result = response.targetText
                error = nil
            } catch {
                downloading = false
                self.error = missing != nil
                    ? "The download didn't finish. Try again, or add the language in System Settings → General → Language & Region → Translation Languages."
                    : "Couldn't translate this text."
            }
            working = false
        }
    }

    @ViewBuilder private func downloadPrompt(_ pair: (source: Locale.Language, target: Locale.Language)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Self.name(pair.source)) → \(Self.name(pair.target)) needs a one-time download (it then works offline).")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            if downloading {
                Text("Downloading…").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            } else {
                Button {
                    if inWindow {
                        start(source: pair.source, target: pair.target)
                    } else {
                        // The download prompt needs a window that stays put while you click it —
                        // the island would close as soon as the pointer left it.
                        model.openModuleWindow(.translate)
                    }
                } label: {
                    Label(inWindow ? "Download" : "Download…", systemImage: "arrow.down.circle.fill")
                }
                .buttonStyle(PillButtonStyle(tint: .white, prominent: true))
                .help(inWindow ? "Download the language" : "Opens Translate in its own window to download the language")
            }
        }
    }

    private static func name(_ language: Locale.Language) -> String {
        let code = language.languageCode?.identifier ?? ""
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    private func loadClipboard() {
        let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !text.isEmpty else { return }
        source = String(text.prefix(2000))
        translate()
    }

    /// Checks the language first: if it isn't downloaded yet, offer the download instead of
    /// starting a translation that would pop up a prompt inside the island.
    private func translate() {
        guard !source.isEmpty else { return }
        result = ""
        error = nil
        let target = Locale.Language(identifier: prefs.translateTarget)
        let text = source
        working = true
        Task { @MainActor in
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            let detected = recognizer.dominantLanguage.map { Locale.Language(identifier: $0.rawValue) }
            guard let detected else {
                missing = nil
                start(source: nil, target: target)
                return
            }
            if detected.languageCode == target.languageCode {
                missing = nil
                result = text
                working = false
                return
            }
            switch await LanguageAvailability().status(from: detected, to: target) {
            case .installed:
                missing = nil
                start(source: detected, target: target)
            case .supported:
                missing = (detected, target)
                working = false
                // In the Translate window the download can start straight away.
                if inWindow { start(source: detected, target: target) }
            case .unsupported:
                missing = nil
                working = false
                error = "Translating \(Self.name(detected)) to \(Self.name(target)) isn't supported."
            @unknown default:
                missing = nil
                start(source: detected, target: target)
            }
        }
    }

    private func start(source: Locale.Language?, target: Locale.Language) {
        working = true
        if let configuration, configuration.source == source, configuration.target == target {
            self.configuration?.invalidate()
        } else {
            configuration = TranslationSession.Configuration(source: source, target: target)
        }
    }
}
#endif

// MARK: - Code & AI

struct CodeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var agents: AgentMonitor
    @ObservedObject var code: CodeHostingService

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        agents = model.agents
        code = model.codeHosting
    }

    private let claudeColor = Color(red: 0.85, green: 0.47, blue: 0.34)

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label("Claude Code", systemImage: "sparkles").font(.system(size: 11, weight: .semibold)).foregroundStyle(claudeColor)
                    Spacer()
                    Button { agents.openTerminal() } label: { Image(systemName: "terminal") }
                        .buttonStyle(IconButtonStyle(size: 18)).help("Open your terminal")
                }
                if !AgentMonitor.isInstalled {
                    Text("Connect Claude Code in Settings → Code & AI to see your sessions here.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                } else if agents.sessions.isEmpty {
                    Text("No sessions yet. Start `claude` in a terminal.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(agents.sessions) { session in
                            HStack(spacing: 6) {
                                Group {
                                    switch session.state {
                                    case .working: ProgressView().controlSize(.mini)
                                    case .needsInput: Image(systemName: "exclamationmark.bubble.fill").foregroundStyle(.orange)
                                    case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                    }
                                }
                                .frame(width: 14)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(session.project).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                    Text(session.message).font(.system(size: 9)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Text(session.updated, style: .relative).font(.system(size: 8)).foregroundStyle(.white.opacity(0.4))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { agents.openTerminal() }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label("Pull Requests", systemImage: "arrow.triangle.pull").font(.system(size: 11, weight: .semibold)).foregroundStyle(.purple)
                    Spacer()
                    Button { code.refresh() } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(IconButtonStyle(size: 18))
                }
                if !prefs.codeHostingEnabled {
                    Text("Turn on GitHub in Settings → Code & AI.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                } else if !code.status.isEmpty {
                    Text(code.status).font(.system(size: 11)).foregroundStyle(.orange)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !code.reviewRequests.isEmpty {
                            Text("REVIEW REQUESTED").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                            ForEach(code.reviewRequests) { pr in row(pr) }
                        }
                        if !code.myPullRequests.isEmpty {
                            Text("YOURS").font(.system(size: 8, weight: .bold)).foregroundStyle(.white.opacity(0.45))
                            ForEach(code.myPullRequests) { pr in row(pr) }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
        }
    }

    private func row(_ pr: CodeHostingService.PullRequest) -> some View {
        Button { NSWorkspace.shared.open(pr.url) } label: {
            HStack(spacing: 5) {
                Circle().fill(color(pr.checks)).frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 0) {
                    Text(pr.title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
                    Text("\(pr.repo) #\(pr.number)").font(.system(size: 8)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
            }
        }
        .buttonStyle(RowButtonStyle())
    }

    private func color(_ checks: String?) -> Color {
        switch checks {
        case "success": return .green
        case "failure": return .red
        case "pending": return .yellow
        default: return .white.opacity(0.3)
        }
    }
}
