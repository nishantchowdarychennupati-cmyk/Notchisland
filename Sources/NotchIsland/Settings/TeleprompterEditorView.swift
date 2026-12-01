import AppKit
import SwiftUI

/// The app's Teleprompter editor window: write or paste your speech here, then play it in the notch.
/// The island itself only displays the script.
struct TeleprompterEditorView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences
    @ObservedObject var tp: Teleprompter
    @State private var selection: Int?
    @State private var confirmDelete = false
    @FocusState private var editorFocused: Bool

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        self.prefs = prefs
        tp = model.teleprompter
    }

    private var text: Binding<String> {
        Binding(
            get: { prefs.currentScript },
            set: { newValue in
                let index = prefs.currentScriptIndex
                if prefs.teleprompterScripts.indices.contains(index) {
                    prefs.teleprompterScripts[index] = newValue
                } else {
                    prefs.teleprompterScripts = [newValue]
                    prefs.teleprompterIndex = 0
                }
            }
        )
    }

    private var words: Int { prefs.currentScript.split { $0.isWhitespace || $0.isNewline }.count }
    private var isEmpty: Bool { prefs.currentScript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(Array(prefs.teleprompterScripts.enumerated()), id: \.offset) { index, script in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Preferences.scriptTitle(script))
                            .lineLimit(1)
                        Text("\(script.split { $0.isWhitespace || $0.isNewline }.count) words")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(index)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 280)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { newScript() } label: { Image(systemName: "plus") }
                        .help("New script")
                    Button { confirmDelete = true } label: { Image(systemName: "minus") }
                        .help("Delete script")
                        .disabled(prefs.teleprompterScripts.count <= 1)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
        } detail: {
            VStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: text)
                        .font(.system(size: 16))
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                        .focused($editorFocused)
                        .padding(16)
                    if prefs.currentScript.isEmpty {
                        Text("Type or paste your speech here…")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 21)
                            .padding(.vertical, 16)
                            .allowsHitTesting(false)
                    }
                }
                .background(Color(nsColor: .textBackgroundColor))

                Divider()
                playbackBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .navigationTitle(Preferences.scriptTitle(prefs.currentScript))
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { paste(replace: false) } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .help("Add the clipboard to the end of this script")
                    Button { paste(replace: true); model.playTeleprompterInNotch() } label: {
                        Label("Paste & Play", systemImage: "text.badge.plus")
                    }
                    .help("Replace this script with the clipboard and start reading in the notch")
                    Button { model.playTeleprompterInNotch() } label: {
                        Label("Play in Notch", systemImage: "play.fill")
                    }
                    .help("Start reading this script in the notch")
                    .disabled(isEmpty)
                }
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .onAppear {
            selection = prefs.currentScriptIndex
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { editorFocused = true }
        }
        .onChange(of: selection) { _, new in
            if let new, new != prefs.teleprompterIndex { prefs.teleprompterIndex = new }
        }
        .onChange(of: prefs.teleprompterIndex) { _, new in
            if selection != new { selection = new }
        }
        .confirmationDialog("Delete \"\(Preferences.scriptTitle(prefs.currentScript))\"?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { deleteCurrent() }
        }
    }

    /// Speed, size and play controls along the bottom of the editor.
    private var playbackBar: some View {
        HStack(spacing: 18) {
            Button {
                if tp.isActive { tp.pause() } else { model.playTeleprompterInNotch() }
            } label: {
                Label(tp.isActive ? "Pause" : "Play in Notch", systemImage: tp.isActive ? "pause.fill" : "play.fill")
                    .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isEmpty && !tp.isActive)

            HStack(spacing: 6) {
                Image(systemName: "tortoise.fill").foregroundStyle(.secondary)
                Slider(value: $prefs.tpSpeed, in: 10...200)
                    .frame(width: 120)
                    .onChange(of: prefs.tpSpeed) { _, speed in tp.setSpeed(speed) }
                Image(systemName: "hare.fill").foregroundStyle(.secondary)
            }
            .help("Scroll speed: \(Int(prefs.tpSpeed)) points per second")

            HStack(spacing: 6) {
                Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                Slider(value: $prefs.tpFontSize, in: 14...44)
                    .frame(width: 90)
                Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
            }
            .help("Text size in the notch")

            Spacer()

            Text("\(words) words · about \(max(1, Int((Double(words) / 140).rounded()))) min")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func paste(replace: Bool) {
        guard let value = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return }
        let current = prefs.currentScript
        text.wrappedValue = replace || current.isEmpty ? value : current + "\n\n" + value
    }

    private func newScript() {
        prefs.teleprompterScripts.append("")
        prefs.teleprompterIndex = prefs.teleprompterScripts.count - 1
        editorFocused = true
    }

    private func deleteCurrent() {
        let index = prefs.currentScriptIndex
        guard prefs.teleprompterScripts.count > 1, prefs.teleprompterScripts.indices.contains(index) else { return }
        prefs.teleprompterScripts.remove(at: index)
        prefs.teleprompterIndex = max(0, index - 1)
    }
}
