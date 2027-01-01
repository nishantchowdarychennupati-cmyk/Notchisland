import AppKit
import SwiftUI

/// Teleprompter: your script scrolls just below the camera so you can read while looking at the lens.
struct TeleprompterView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var tp: Teleprompter
    @ObservedObject var pacer: VoicePacer
    @ObservedObject var prefs: Preferences
    let accent: Color
    /// Where each word sits, for following your voice.
    @State private var layout: ScriptLayout?
    @State private var pieces = TextPieces()
    @State private var textWidth: CGFloat = 0

    init(model: IslandModel, prefs: Preferences, accent: Color) {
        self.model = model
        tp = model.teleprompter
        pacer = model.pacer
        self.prefs = prefs
        self.accent = accent
    }

    private var script: String { prefs.currentScript }

    var body: some View {
        HStack(spacing: 12) {
            viewport
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .islandCard()
                .overlay {
                    if script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button { model.openTeleprompterEditor() } label: {
                            Label("Write or paste your speech", systemImage: "square.and.pencil")
                        }
                        .buttonStyle(PillButtonStyle(tint: accent, prominent: true))
                    }
                }
            controls
                .frame(width: 124)
        }
        .onAppear {
            tp.loop = prefs.tpLoop
            pieces = TextPieces(script)
        }
        .onChange(of: prefs.tpLoop) { _, loop in tp.loop = loop }
        .onChange(of: prefs.teleprompterIndex) { _, _ in
            pacer.stop()
            tp.reset()
        }
        .onChange(of: script) { _, script in
            pieces = TextPieces(script)
            pacer.stop()
            if !tp.isActive { tp.reset() }
        }
        // Scrolled by hand: carry on listening from there.
        .onChange(of: tp.revision) { _, _ in
            if pacer.isListening, let layout { pacer.jump(to: layout.location(at: tp.offset(at: Date()))) }
        }
        .onChange(of: prefs.tpFontSize) { _, _ in if pacer.isListening { measure() } }
        .onDisappear { pacer.stop() }
    }

    private func measure() {
        layout = ScriptLayout(script: script, fontSize: prefs.tpFontSize, lineSpacing: prefs.tpFontSize * 0.3, width: textWidth)
    }

    /// Play either scrolls at a steady speed or listens and keeps your pace.
    private func playOrPause() {
        guard prefs.tpFollowVoice else { return tp.toggle(speed: prefs.tpSpeed, countdown: prefs.tpCountdown) }
        if pacer.isListening { return pacer.stop() }
        if tp.isActive { tp.pause() }
        measure()
        pacer.onProgress = { location in
            guard let layout else { return }
            tp.follow(to: layout.top(of: location))
        }
        pacer.start(script: script, from: layout?.location(at: tp.offset(at: Date())) ?? 0)
    }

    // MARK: Scrolling text

    private var viewport: some View {
        GeometryReader { geo in
            let readingY = geo.size.height * 0.24
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !tp.isPlaying && !tp.isGliding)) { context in
                    let offset = tp.offset(at: context.date)
                    ScriptText(pieces: pieces, fontSize: prefs.tpFontSize, isCentred: prefs.tpCenter, width: max(geo.size.width - 32, 50), top: offset - readingY, viewHeight: geo.size.height)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(GeometryReader { text in
                            Color.clear.preference(key: ScriptHeightKey.self, value: text.size.height)
                        })
                        .offset(x: 16, y: readingY - offset)
                }
                // The script is much taller than the window: pin it to the top-left of a window-sized
                // frame (instead of centring it), so the first line starts at the reading line.
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipped()
                .scaleEffect(x: prefs.tpMirror ? -1 : 1, y: 1)
                .mask(
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.78),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                )

                if prefs.tpReadingLine {
                    HStack(spacing: 4) {
                        Image(systemName: "arrowtriangle.right.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(accent)
                        Rectangle()
                            .fill(accent.opacity(0.25))
                            .frame(height: 1)
                    }
                    .padding(.leading, 4)
                    .frame(width: geo.size.width, alignment: .leading)
                    .offset(y: readingY + prefs.tpFontSize * 0.55)
                    .allowsHitTesting(false)
                }

                if let count = tp.countdown {
                    Text("\(count)")
                        .font(.system(size: 54, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.55))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(Motion.quick, value: count)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
            .onPreferenceChange(ScriptHeightKey.self) { tp.setContentHeight($0) }
            .onAppear { textWidth = max(geo.size.width - 32, 50) }
            .onChange(of: geo.size.width) { _, width in textWidth = max(width - 32, 50) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(alignment: .bottom) {
            if let problem = pacer.problem {
                Text(problem).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                    .background(ToastSurface()).padding(8)
            }
        }
    }

    // MARK: Controls

    private var controls: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Button { tp.restart() } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(IconButtonStyle(size: 24))
                    .hint("Back to the start")
                Button(action: playOrPause) {
                    Image(systemName: tp.isActive || pacer.isListening ? "pause.fill" : (prefs.tpFollowVoice ? "mic.fill" : "play.fill"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent.ink)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(accent))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                .hint(tp.isActive || pacer.isListening ? "Pause" : "Start")
                Button { prefs.tpMirror.toggle() } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                        .foregroundStyle(prefs.tpMirror ? accent : Color.white)
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .hint("Mirror text (for teleprompter glass)")
            }

            // Scroll by itself, or keep pace with your voice.
            Button {
                pacer.stop()
                tp.pause()
                withAnimation(.easeOut(duration: 0.2)) { prefs.tpFollowVoice.toggle() }
            } label: {
                Label(pacer.isListening ? "Listening" : "Follow Voice", systemImage: "waveform")
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: pacer.isListening)
                    .foregroundStyle(prefs.tpFollowVoice ? Color.black : Color.white.opacity(0.85))
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(prefs.tpFollowVoice ? accent : Color.white.opacity(0.14)))
                    .contentShape(Capsule())
            }
            .buttonStyle(PressableStyle())
            .help("Scrolls as you speak: slows down, pauses and catches up with you")

            HStack(spacing: 4) {
                Button { changeSpeed(-5) } label: { Image(systemName: "tortoise.fill") }.hint("Slower")
                Text("\(Int(prefs.tpSpeed))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 30)
                    .help("Scroll speed (points per second)")
                Button { changeSpeed(5) } label: { Image(systemName: "hare.fill") }.hint("Faster")
            }
            .buttonStyle(IconButtonStyle(size: 22))
            .disabled(prefs.tpFollowVoice)
            .opacity(prefs.tpFollowVoice ? 0.35 : 1)

            HStack(spacing: 2) {
                Button { prefs.tpFontSize = max(14, prefs.tpFontSize - 2) } label: { Image(systemName: "textformat.size.smaller") }.hint("Smaller letters")
                Button { prefs.tpFontSize = min(44, prefs.tpFontSize + 2) } label: { Image(systemName: "textformat.size.larger") }.hint("Bigger letters")
                Button { model.openTeleprompterEditor() } label: { Image(systemName: "square.and.pencil") }
                    .hint("Open the Teleprompter editor to write or paste your speech")
            }
            .buttonStyle(IconButtonStyle(size: 22))

            if prefs.teleprompterScripts.count > 1 {
                HStack(spacing: 2) {
                    Button { switchScript(-1) } label: { Image(systemName: "chevron.left") }
                    Text("\(prefs.currentScriptIndex + 1)/\(prefs.teleprompterScripts.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 34)
                    Button { switchScript(1) } label: { Image(systemName: "chevron.right") }
                }
                .buttonStyle(IconButtonStyle(size: 20))
                .help(Preferences.scriptTitle(script))
            }
            Spacer(minLength: 0)
        }
        }
        .foregroundStyle(.white)
    }


    private func changeSpeed(_ delta: Double) {
        prefs.tpSpeed = min(200, max(10, prefs.tpSpeed + delta))
        tp.setSpeed(prefs.tpSpeed)
    }

    private func switchScript(_ delta: Int) {
        let count = prefs.teleprompterScripts.count
        guard count > 0 else { return }
        prefs.teleprompterIndex = (prefs.currentScriptIndex + delta + count) % count
    }

}

/// The script in blocks. Those far from what you're reading only keep their place: one text as long as a speech would be a
/// picture of hundreds of megabytes, and past a certain height macOS draws it blurred.
private struct ScriptText: View {
    let pieces: TextPieces
    let fontSize: Double
    let isCentred: Bool
    let width: CGFloat
    /// Where the window begins, from the top of the script.
    let top: CGFloat
    let viewHeight: CGFloat
    /// How high each block is, once it has been laid out. Another size of letters or window starts again.
    @State private var heights: [Int: CGFloat] = [:]
    /// Counts those starts, so that blocks that stay as high as they were are measured again, too.
    @State private var round = 0
    private var kind: String { "\(fontSize)|\(width)" }

    var body: some View {
        let gap = fontSize * 0.3, list = pieces.list, near = visible(gap)
        VStack(alignment: .leading, spacing: gap) {
            ForEach(list) { piece in
                if let height = heights[piece.id], !near.contains(piece.id) { Color.clear.frame(width: width, height: height) } else {
                    Text(piece.text)
                        .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                        .lineSpacing(gap)
                        .multilineTextAlignment(isCentred ? .center : .leading)
                        .foregroundStyle(.white)
                        .frame(width: width, alignment: isCentred ? .center : .leading)
                        .background(GeometryReader { block in
                            let height = block.size.height
                            Color.clear.onAppear { if heights[piece.id] != height { heights[piece.id] = height } }.onChange(of: height) { _, new in heights[piece.id] = new }
                                .id(round)
                        })
                }
            }
        }
        .onChange(of: kind) { _, _ in heights = [:]; round += 1 }
        .onChange(of: pieces) { _, _ in heights = [:]; round += 1 }
    }

    /// The blocks in the window, and those within a page of it.
    private func visible(_ gap: CGFloat) -> Set<Int> {
        var y: CGFloat = 0, near = Set<Int>()
        for piece in pieces.list {
            guard let height = heights[piece.id] else { return Set(pieces.list.map(\.id)) }
            if y + height > top - viewHeight, y < top + 2 * viewHeight { near.insert(piece.id) }
            y += height + gap
        }
        return near
    }
}

private struct ScriptHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
