import AppKit
import SwiftUI

/// Teleprompter: your script scrolls just below the camera so you can read while looking at the lens.
struct TeleprompterView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var tp: Teleprompter
    @ObservedObject var prefs: Preferences
    let accent: Color

    init(model: IslandModel, prefs: Preferences, accent: Color) {
        self.model = model
        tp = model.teleprompter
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
        .onAppear { tp.loop = prefs.tpLoop }
        .onChange(of: prefs.tpLoop) { _, loop in tp.loop = loop }
        .onChange(of: prefs.teleprompterIndex) { _, _ in tp.reset() }
        .onChange(of: script) { _, _ in if !tp.isActive { tp.reset() } }
    }

    // MARK: Scrolling text

    private var viewport: some View {
        GeometryReader { geo in
            let readingY = geo.size.height * 0.24
            ZStack(alignment: .topLeading) {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !tp.isPlaying)) { context in
                    let offset = tp.offset(at: context.date)
                    Text(script)
                        .font(.system(size: prefs.tpFontSize, weight: .semibold, design: .rounded))
                        .lineSpacing(prefs.tpFontSize * 0.3)
                        .multilineTextAlignment(prefs.tpCenter ? .center : .leading)
                        .foregroundStyle(script.isEmpty ? Color.white.opacity(0.4) : Color.white)
                        .frame(width: max(geo.size.width - 32, 50), alignment: prefs.tpCenter ? .center : .leading)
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
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: count)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
            .onPreferenceChange(ScriptHeightKey.self) { tp.setContentHeight($0) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Controls

    private var controls: some View {
        ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 7) {
            HStack(spacing: 10) {
                Button { tp.restart() } label: { Image(systemName: "backward.end.fill") }
                    .buttonStyle(IconButtonStyle(size: 24))
                    .help("Back to the start")
                Button {
                    tp.toggle(speed: prefs.tpSpeed, countdown: prefs.tpCountdown)
                } label: {
                    Image(systemName: tp.isActive ? "pause.fill" : "play.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(accent))
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(PressableStyle())
                Button { prefs.tpMirror.toggle() } label: {
                    Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right.fill")
                        .foregroundStyle(prefs.tpMirror ? accent : Color.white)
                }
                .buttonStyle(IconButtonStyle(size: 24))
                .help("Mirror text (for teleprompter glass)")
            }

            HStack(spacing: 4) {
                Button { changeSpeed(-5) } label: { Image(systemName: "tortoise.fill") }
                Text("\(Int(prefs.tpSpeed))")
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .frame(width: 30)
                    .help("Scroll speed (points per second)")
                Button { changeSpeed(5) } label: { Image(systemName: "hare.fill") }
            }
            .buttonStyle(IconButtonStyle(size: 22))

            HStack(spacing: 2) {
                Button { prefs.tpFontSize = max(14, prefs.tpFontSize - 2) } label: { Image(systemName: "textformat.size.smaller") }
                Button { prefs.tpFontSize = min(44, prefs.tpFontSize + 2) } label: { Image(systemName: "textformat.size.larger") }
                Button { model.openTeleprompterEditor() } label: { Image(systemName: "square.and.pencil") }
                    .help("Open the Teleprompter editor to write or paste your speech")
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

private struct ScriptHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
