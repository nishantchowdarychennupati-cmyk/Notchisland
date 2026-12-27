import AppKit
import SwiftUI

/// Pinned Siri Shortcuts, voice-to-text dictation, and quick actions (screenshots, screen recording,
/// Focus and microphone mute).
struct ActionsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var shortcuts: ShortcutsService
    @ObservedObject var dictation: DictationService
    @ObservedObject var capture: ScreenCaptureService
    @ObservedObject var focus: FocusMonitor
    @ObservedObject var mic: MicMonitor
    @ObservedObject var prefs: Preferences
    let accent: Color

    init(model: IslandModel, prefs: Preferences, accent: Color) {
        self.model = model
        shortcuts = model.shortcuts
        dictation = model.dictation
        capture = model.screenCapture
        focus = model.focus
        mic = model.mic
        self.prefs = prefs
        self.accent = accent
    }

    private var pinned: [String] {
        let pinned = prefs.pinnedShortcuts.filter { shortcuts.all.isEmpty || shortcuts.all.contains($0) }
        return pinned.isEmpty ? Array(shortcuts.all.prefix(6)) : pinned
    }

    var body: some View {
        HStack(spacing: 10) {
            shortcutsPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(12)
                .islandCard()
                .staggerIn(0)
            dictationPanel
                .frame(width: 200)
                .frame(maxHeight: .infinity)
                .padding(12)
                .islandCard()
                .staggerIn(1)
            quickPanel
                .frame(width: 176)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(12)
                .islandCard()
                .staggerIn(2)
        }
    }

    // MARK: Quick actions

    private var quickPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            CardTitle("Controls", symbol: "switch.2", color: .yellow)
            HStack(spacing: 4) {
                quickButton("rectangle.dashed", help: "Screenshot of a selection") { shoot(.selection) }
                quickButton("macwindow", help: "Screenshot of a window") { shoot(.window) }
                quickButton("display", help: "Screenshot of the whole screen") { shoot(.screen) }
                quickButton(capture.isRecording ? "stop.circle.fill" : "record.circle",
                            tint: capture.isRecording ? .red : .white,
                            help: capture.isRecording ? "Stop screen recording" : "Record the screen") {
                    if capture.isRecording {
                        capture.stopRecording()
                    } else {
                        model.close()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { capture.toggleRecording() }
                    }
                }
                quickButton("text.viewfinder", help: "Copy text from the screen") {
                    model.close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { capture.copyTextFromScreen() }
                }
            }
            HStack(spacing: 4) {
                quickButton("eyedropper", help: "Pick a colour") {
                    model.close()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { capture.pickColor() }
                }
                quickButton(focus.isOn == true ? "moon.fill" : "moon",
                            tint: focus.isOn == true ? .indigo : .white,
                            help: focusHelp) { toggleFocus() }
                quickButton(model.keepAwake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer",
                            tint: model.keepAwake.isOn ? .orange : .white,
                            help: model.keepAwake.isOn ? "Keep Awake is on — click to let the Mac sleep" : "Keep the Mac awake") {
                    model.keepAwake.toggle()
                }
                quickButton(mic.isMuted ? "mic.slash.fill" : "mic.fill",
                            tint: mic.isMuted ? .red : .white,
                            help: mic.isMuted ? "Unmute the microphone (⌃⌥M)" : "Mute the microphone for every app (⌃⌥M)") {
                    mic.toggleMute()
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func quickButton(_ symbol: String, tint: Color = .white, help: String,
                             action: @escaping () -> Void) -> some View {
        // Round switches as in Control Centre: grey when off, filled with their colour when on.
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 32)
                .background(Circle().fill(tint == .white ? Color.white.opacity(0.14) : tint))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .animation(.easeOut(duration: 0.2), value: tint)
        .help(help)
    }

    private func shoot(_ shot: ScreenCaptureService.Shot) {
        model.close()
        // Let the island close before capturing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { capture.screenshot(shot) }
    }

    private var focusHelp: String {
        let state = focus.isOn == true ? "Focus is on (\(focus.modeName ?? "Focus")). " : ""
        if prefs.focusOnShortcut.isEmpty { return state + "Choose Focus shortcuts in Settings → Shortcuts & Dictation; until then this opens Focus settings." }
        return state + "Turn Focus on or off"
    }

    /// Runs the "Focus on/off" shortcuts you picked; without them, opens Focus settings.
    private func toggleFocus() {
        let turningOn = focus.isOn != true
        let name = turningOn ? prefs.focusOnShortcut : prefs.focusOffShortcut
        if name.isEmpty {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        } else {
            shortcuts.run(name)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { focus.read(announce: false) }
        }
    }

    private var shortcutsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardTitle("Shortcuts", symbol: "square.2.layers.3d.fill", color: .pink)
                Spacer()
                Button { shortcuts.openApp() } label: { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle(size: 18))
                    .help("Open the Shortcuts app")
            }
            if shortcuts.isLoading && shortcuts.all.isEmpty {
                ProgressView().controlSize(.small)
            } else if shortcuts.all.isEmpty {
                Text("No shortcuts yet. Make one in the Shortcuts app.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                    ForEach(pinned, id: \.self) { name in
                        Button { shortcuts.run(name) } label: {
                            HStack(spacing: 5) {
                                if shortcuts.running == name {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "play.fill").font(.system(size: 8))
                                }
                                Text(name).lineLimit(1)
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.pink.opacity(0.24)))
                        }
                        .buttonStyle(PressableStyle())
                        .disabled(shortcuts.running != nil)
                    }
                }
                }
            }
        }
    }

    private var dictationPanel: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { dictation.toggle() } label: {
                ZStack {
                    Circle()
                        .fill(dictation.isRecording ? Color.red : accent)
                        .frame(width: 46, height: 46)
                    if dictation.isRecording {
                        Circle()
                            .stroke(Color.red.opacity(0.5), lineWidth: 3)
                            .frame(width: 46 + CGFloat(dictation.level) * 22, height: 46 + CGFloat(dictation.level) * 22)
                            .animation(.easeOut(duration: 0.1), value: dictation.level)
                    }
                    Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 66, height: 66)
            }
            .buttonStyle(PressableStyle())
            .help(dictation.isRecording ? "Stop dictation" : "Start dictation")

            VStack(alignment: .leading, spacing: 4) {
                Text(dictation.isRecording ? "Listening…" : "Dictation")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(dictation.isRecording ? Color.red : Color.white)
                if let error = dictation.errorMessage {
                    Text(error).font(.system(size: 11)).foregroundStyle(.orange)
                    if let missing = dictation.missing {
                        Button("Open Settings") { PermissionCenter.shared.ask(missing) }.buttonStyle(PillButtonStyle(tint: .orange))
                    }
                } else if dictation.transcript.isEmpty {
                    Text(prefs.dictationAutoCopy ? "Speak, then stop. The text is copied for you." : "Speak, then stop.")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(dictation.transcript)
                                    .font(.system(size: 12))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                                Color.clear.frame(height: 1).id("end")
                            }
                        }
                        .onChange(of: dictation.transcript) { _, _ in
                            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("end", anchor: .bottom) }
                        }
                    }
                    .frame(maxHeight: .infinity)
                    if !dictation.isRecording {
                        HStack(spacing: 4) {
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(dictation.transcript, forType: .string)
                            }
                            Button("Clear") { dictation.clear() }
                        }
                        .buttonStyle(PillButtonStyle())
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}
