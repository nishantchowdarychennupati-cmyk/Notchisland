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
            VStack(alignment: .leading, spacing: 3) {
                CardTitle("Today", symbol: "hourglass", color: .cyan)
                Text(formatDuration(total)).font(.system(size: 26, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                let week = tracker.week()
                let peak = max(week.map(\.seconds).max() ?? 1, 1)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(week.enumerated()), id: \.element.day) { index, entry in
                        let today = Calendar.current.isDateInToday(entry.day)
                        VStack(spacing: 3) {
                            GrowingBar(height: max(4, 40 * entry.seconds / peak), delay: Double(index) * 0.035,
                                       color: today ? .cyan : .white.opacity(0.3))
                            Text(entry.day, format: .dateTime.weekday(.narrow))
                                .font(.system(size: 10, weight: today ? .bold : .medium))
                                .foregroundStyle(.white.opacity(today ? 0.95 : 0.55))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .help("Last 7 days")
            }
            .padding(12)
            .frame(width: 172)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 7) {
                CardTitle("Most Used", symbol: "square.stack.3d.up.fill", color: .cyan)
                if today.isEmpty {
                    Text(model.prefs.screenTimeEnabled ? "Counting starts now." : "Screen Time is off in Settings.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(today.prefix(8)) { usage in
                            let limit = model.prefs.appLimits[usage.bundleID].map { Double($0 * 60) }
                            HStack(spacing: 8) {
                                AppIcon(bundleID: usage.bundleID).frame(width: 20, height: 20)
                                Text(usage.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    .frame(width: 120, alignment: .leading)
                                // With a limit, the bar shows how much of it is used up.
                                LevelBar(value: limit.map { usage.seconds / $0 } ?? (total > 0 ? usage.seconds / max(today.first?.seconds ?? 1, 1) : 0),
                                         color: limit.map { usage.seconds >= $0 ? .red : (usage.seconds >= $0 * 0.8 ? .orange : .green) } ?? .cyan)
                                Text(formatDuration(usage.seconds) + (limit.map { " / " + formatDuration($0) } ?? "")).font(.system(size: 11, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1)
                                    .frame(width: limit == nil ? 58 : 100, alignment: .trailing)
                            }
                            .contentShape(Rectangle())
                            .contextMenu {
                                Picker("Daily Limit", selection: Binding(get: { model.prefs.appLimits[usage.bundleID] ?? 0 },
                                                                         set: { model.prefs.appLimits[usage.bundleID] = $0 == 0 ? nil : $0 })) {
                                    Text("No Limit").tag(0)
                                    ForEach(ScreenTimeTracker.limits(with: model.prefs.appLimits[usage.bundleID]), id: \.self) { Text(ScreenTimeTracker.words($0) + " a Day").tag($0) }
                                }
                                .pickerStyle(.menu)
                            }
                            .help(limit == nil ? "Right-click to give it a daily limit" : "Right-click to change its limit")
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
    }
}

/// A chart bar that rises into place.
private struct GrowingBar: View {
    let height: CGFloat
    let delay: Double
    let color: Color
    @State private var shown = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color)
            .frame(width: 13, height: shown ? height : 4)
            .onAppear {
                if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    shown = true
                } else {
                    withAnimation(Motion.page.delay(0.08 + delay)) { shown = true }
                }
            }
    }
}

// MARK: - Bluetooth

struct BluetoothView: View {
    @ObservedObject var bluetooth: BluetoothService
    @ObservedObject private var permissions = PermissionCenter.shared
    let accent: Color

    /// Connected devices first, then the rest alphabetically.
    private var sorted: [BluetoothService.Device] {
        bluetooth.devices.sorted {
            if $0.connected != $1.connected { return $0.connected }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardTitle("Bluetooth", symbol: "dot.radiowaves.left.and.right", color: .blue)
                let connected = bluetooth.devices.filter(\.connected).count
                if !bluetooth.devices.isEmpty {
                    Text("\(connected) connected · \(bluetooth.devices.count) paired")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                }
                Spacer()
                RefreshButton(help: "Look for devices again") { bluetooth.refresh() }
                Button { SystemSettingsLink.openPane("com.apple.BluetoothSettings") } label: { Image(systemName: "gearshape") }
                    .buttonStyle(IconButtonStyle(size: 20))
                    .hint("Bluetooth settings")
            }
            if !permissions.isAllowed(.bluetooth) {
                HStack(spacing: 10) {
                    Text("Connect your headphones, mouse and speakers with one click.").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    Button("Allow Access") { permissions.ask(.bluetooth) }.buttonStyle(PillButtonStyle())
                }
            } else if bluetooth.devices.isEmpty {
                EmptyHint(symbol: "headphones", text: "Headphones, mice and speakers you’ve paired show up here", button: "Pair a Device…") { SystemSettingsLink.openPane("com.apple.BluetoothSettings") }
            }
            // Scrolls up and down — with a mouse wheel, trackpad or the scroll bar.
            ScrollView(.vertical, showsIndicators: true) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 6)], spacing: 6) {
                    ForEach(sorted) { device in
                        row(device)
                    }
                }
                .padding(.trailing, 6)
                .padding(.bottom, 4)
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: sorted.map(\.id))
            }
            .frame(maxHeight: bluetooth.devices.isEmpty ? 0 : .infinity)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .islandCard()
    }

    private func row(_ device: BluetoothService.Device) -> some View {
        Button { bluetooth.toggle(device) } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(device.connected ? accent : Color.white.opacity(0.12))
                        .frame(width: 30, height: 30)
                    if bluetooth.busy.contains(device.id) {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: device.symbol)
                            .font(.system(size: 13))
                            .foregroundStyle(device.connected ? Color.black : Color.white)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(device.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text(device.battery ?? (device.connected ? "Connected" : "Not connected"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(device.connected ? Color.green.opacity(0.9) : Color.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: device.connected ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(device.connected ? Color.green : Color.white.opacity(0.4))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.white.opacity(device.connected ? 0.09 : 0.04))
            )
        }
        .buttonStyle(RowButtonStyle())
        .help(device.connected ? "Disconnect \(device.name)" : "Connect \(device.name)")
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

    static var isAvailable: Bool {
        #if canImport(Translation)
        if #available(macOS 15.0, *) { return true }
        #endif
        return false
    }

    /// What each language is called, in English and in yours.
    static let names: [(code: String, names: [String])] = languages.map { ($0.code, [$0.name, name($0.code)]) }
    static func name(_ code: String) -> String { Locale.current.localizedString(forLanguageCode: code) ?? languages.first { $0.code == code }?.name ?? code }

    private var unavailable: some View {
        PermissionPrompt(symbol: "character.bubble", title: "Translation needs macOS 15",
                         message: "Apple's on-device translation arrived in macOS 15 Sequoia.",
                         buttonTitle: "Software Update…") { SystemSettingsLink.openPane("com.apple.Software-Update-Settings.extension") }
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
    @State private var isTyped = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if isTyped { CardTitle("Your Text", symbol: "text.quote", color: .white.opacity(0.8)) } else { CardTitle("Copied Text", symbol: "doc.on.clipboard", color: .white.opacity(0.8)) }
                    Spacer()
                    if !source.isEmpty {
                        Button { model.search.show(for: .translation) } label: { Image(systemName: "square.and.pencil") }.buttonStyle(IconButtonStyle(size: 20)).hint("Type something to translate")
                    }
                    RefreshButton(help: "Use what's on the clipboard now") { loadClipboard() }
                }
                if source.isEmpty {
                    EmptyHint(symbol: "character.bubble", text: "Copy some text, or type it", button: "Type Something…") { model.search.show(for: .translation) }
                } else {
                    ScrollView { Text(source).font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading).foregroundStyle(.white.opacity(0.85)) }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    ChoiceButton(value: $prefs.translateTarget, options: TranslateView.languages.map { ($0.code, $0.name) })
                        .help("The language it becomes")
                    if working || downloading { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button { model.clipboard.copyText(result) } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(IconButtonStyle(size: 20))
                        .disabled(result.isEmpty)
                        .hint("Copy the translation")
                }
                if let missing {
                    downloadPrompt(missing)
                } else {
                    ScrollView {
                        Text(error ?? (!result.isEmpty ? result : working ? "…" : "Appears here in the language you choose"))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(error != nil ? Color.orange : .white.opacity(result.isEmpty ? 0.5 : 1))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
        .onAppear { if model.toTranslate.isEmpty { loadClipboard() } else { loadTyped() } }
        .onChange(of: model.toTranslate) { _, typed in if !typed.isEmpty { loadTyped() } }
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

    private func loadTyped() {
        source = String(model.toTranslate.prefix(2000))
        model.toTranslate = ""
        isTyped = true
        translate()
    }

    private func loadClipboard() {
        let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // (A colour, a number or a web address has no language.)
        guard !text.isEmpty, Wording.isIn(text) else { return }
        source = String(text.prefix(2000))
        isTyped = false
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

/// Today's tokens and what they'd cost at API prices. Click for the split by model.
private struct UsageLine: View {
    @ObservedObject var usage: CodeUsageReader
    let color: Color
    @State private var showModels = false

    var body: some View {
        if usage.replies > 0 {
            Button { withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { showModels.toggle() } } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(CodeCost.money(usage.dollars))
                            .font(.system(size: 17, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                        Text("today · \(CodeCost.short(usage.tokens)) tokens")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.4))
                            .rotationEffect(.degrees(showModels ? 180 : 0))
                    }
                    .monospacedDigit()
                    if showModels {
                        ForEach(usage.models) { model in
                            HStack(spacing: 6) {
                                Text(model.name)
                                GeometryReader { geo in
                                    Capsule().fill(color)
                                        .frame(width: max(geo.size.width * CGFloat(model.dollars / max(usage.dollars, 0.0001)), 4))
                                }
                                .frame(height: 5)
                                Text(CodeCost.money(model.dollars)).monospacedDigit()
                            }
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("What today’s Claude Code use would cost at API prices. On a Claude plan you don’t pay this; it shows what the plan is worth."
                  + (usage.incomplete ? " Some of it came from a model NotchIsland has no price for." : ""))
        }
    }
}

struct CodeView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var agents: AgentMonitor
    @ObservedObject var questions: AgentQuestions
    @ObservedObject var code: CodeHostingService

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        agents = model.agents
        questions = model.questions
        code = model.codeHosting
    }

    private let claudeColor = Color(red: 0.85, green: 0.47, blue: 0.34)

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    CardTitle("Claude Code", symbol: "sparkles", color: claudeColor)
                    Spacer()
                    Button { agents.openTerminal() } label: { Image(systemName: "terminal") }
                        .buttonStyle(IconButtonStyle(size: 20)).hint("Open your terminal")
                }
                UsageLine(usage: model.codeUsage, color: claudeColor)
                if !AgentMonitor.isInstalled {
                    EmptyHint(symbol: "sparkles", text: "See your sessions, and answer them from here", button: "Connect Claude Code…") { model.openSettings(at: .code) }
                } else if agents.sessions.isEmpty {
                    Text("No sessions yet. Start `claude` in a terminal.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(questions.open) { question in
                            HStack(spacing: 6) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("\(question.title) in \(question.project)?").font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                    Text(question.what).font(.system(size: 11, design: question.isCode ? .monospaced : .default)).foregroundStyle(.white.opacity(0.8))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 2)
                                Button("Deny") { model.answer(question, .deny) }.buttonStyle(PillButtonStyle())
                                if question.isShownInFull {
                                    Button("Allow") { model.answer(question, .allow) }.buttonStyle(PillButtonStyle(tint: claudeColor, prominent: true))
                                } else {
                                    Button("Read It") { model.answer(question, .leave) }.buttonStyle(PillButtonStyle(tint: claudeColor, prominent: true))
                                }
                            }
                            .padding(7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(claudeColor.opacity(0.16)))
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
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
                                    Text(session.project).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                    Text(session.message).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                                }
                                Spacer(minLength: 2)
                                Text(session.updated, style: .relative).font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.5))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { agents.openTerminal() }
                        }
                    }
                }
            }
            .movesAlong(with: questions.open.map(\.id) + agents.sessions.map(\.id))
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(0)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    CardTitle("Pull Requests", symbol: "arrow.triangle.pull", color: .purple)
                    Spacer()
                    if prefs.codeHostingEnabled { RefreshButton(help: "Look for news on GitHub") { code.refresh() } }
                }
                if !prefs.codeHostingEnabled {
                    EmptyHint(symbol: "arrow.triangle.pull", text: "Reviews that wait for you, and your own", button: "Connect GitHub…") { model.openSettings(at: .code) }
                } else if !code.status.isEmpty {
                    Text(code.status).font(.system(size: 11)).foregroundStyle(.orange)
                }
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !code.reviewRequests.isEmpty {
                            Text("Review requested").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                            ForEach(code.reviewRequests) { pr in row(pr) }
                        }
                        if !code.myPullRequests.isEmpty {
                            Text("Yours").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                            ForEach(code.myPullRequests) { pr in row(pr) }
                        }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .islandCard()
            .staggerIn(1)
        }
    }

    private func row(_ pr: CodeHostingService.PullRequest) -> some View {
        Button { NSWorkspace.shared.open(pr.url) } label: {
            HStack(spacing: 5) {
                Circle().fill(color(pr.checks)).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(pr.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text("\(pr.repo) #\(pr.number)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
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
