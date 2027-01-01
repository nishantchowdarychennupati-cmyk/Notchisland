import AppKit
import SwiftUI

/// Pinned Siri Shortcuts, and speech that becomes text.
struct ActionsView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var shortcuts: ShortcutsService
    @ObservedObject var dictation: DictationService
    @ObservedObject var prefs: Preferences
    let accent: Color

    init(model: IslandModel, prefs: Preferences, accent: Color) {
        self.model = model
        shortcuts = model.shortcuts
        dictation = model.dictation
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
                .frame(width: 290)
                .frame(maxHeight: .infinity)
                .padding(12)
                .islandCard()
                .staggerIn(1)
        }
    }

    private var shortcutsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                CardTitle("Shortcuts", symbol: "square.2.layers.3d.fill", color: .pink)
                Spacer()
                Button { shortcuts.openApp() } label: { Image(systemName: "plus") }
                    .buttonStyle(IconButtonStyle(size: 18))
                    .hint("Open the Shortcuts app")
            }
            if shortcuts.isLoading && shortcuts.all.isEmpty {
                ProgressView().controlSize(.small)
            } else if shortcuts.all.isEmpty {
                EmptyHint(symbol: "square.stack.3d.up", text: "What you make in Apple’s Shortcuts, one click away", button: "Open Shortcuts") {
                    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Shortcuts.app"), configuration: .init())
                }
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                CardTitle(dictation.isRecording ? "Listening…" : "Dictation", symbol: "waveform", color: dictation.isRecording ? .red : accent)
                Spacer(minLength: 0)
                if !dictation.transcript.isEmpty, !dictation.isRecording, dictation.errorMessage == nil {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(dictation.transcript, forType: .string)
                    } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(IconButtonStyle(size: 20)).hint("Copy the text")
                    Button { dictation.clear() } label: { Image(systemName: "trash") }
                        .buttonStyle(IconButtonStyle(size: 20)).hint("Clear it")
                }
            }
            HStack(spacing: 10) {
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

                words.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder private var words: some View {
        if let error = dictation.errorMessage {
            VStack(alignment: .leading, spacing: 6) {
                Text(error).font(.system(size: 12)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                if dictation.canBePutRight {
                    Button("Open Settings") { dictation.putRight() }.buttonStyle(PillButtonStyle(tint: .orange))
                }
            }
        } else if dictation.transcript.isEmpty {
            Text(dictation.isRecording ? "Say something." : prefs.dictationAutoCopy ? "Speak, and the text is copied." : "Speak, and it becomes text.")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        } else {
            // (A few words stand beside the button; more than fit follow you as you speak.)
            ViewThatFits(in: .vertical) {
                said
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            said
                            Color.clear.frame(height: 1).id("end")
                        }
                    }
                    .onAppear { proxy.scrollTo("end", anchor: .bottom) }
                    .onChange(of: dictation.transcript) { _, _ in
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }
            }
        }
    }

    private var said: some View {
        Text(dictation.transcript)
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }
}
