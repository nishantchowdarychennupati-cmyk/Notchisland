import SwiftUI

/// The Now Playing tab: music only, with room for large artwork, seeking and volume.
struct NowPlayingView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var audio: SystemAudio
    @ObservedObject var prefs: Preferences

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        media = model.media
        audio = model.audio
        self.prefs = prefs
    }

    private var accent: Color { model.accent }
    private var animate: Bool { model.animateVisualizer }

    var body: some View {
        HStack(spacing: 18) {
            // Click the cover to bring its player to the front.
            Button {
                if let id = media.current?.appID,
                   let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                    model.close()
                    app.activate()
                }
            } label: { artwork }
                .buttonStyle(CoverStyle())
                .disabled(media.current?.appID == nil)
                .help(media.current.map { "Open \($0.sourceLabel)" } ?? "")
            if let track = media.current {
                details(track)
            } else {
                emptyState
            }
        }
        .padding(.horizontal, 4)
    }

    // MARK: Artwork

    private var artwork: some View {
        ZStack {
            // The glow is drawn behind the art and kept inside this box (see the clip below) so it
            // never bleeds into the island's edges or across into the scrub bar.
            if prefs.artworkGlow, let art = media.artwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 102, height: 102)
                    .blur(radius: 8)
                    .opacity(model.artworkInFlight ? 0 : (media.isPlaying ? 0.55 : 0.22))
            }
            ArtworkView(image: media.artwork, cornerRadius: 20, accent: accent,
                        spinning: prefs.artworkSpin && animate, slide: media.skipDirection)
                .frame(width: 118, height: 118)
                .artworkSpot("open", inFlight: model.artworkInFlight)
        }
        // The halo fades out inside a box that fits the tab's height, so no edge of it is ever cut.
        .frame(width: 132, height: 132)
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .shadow(color: .black.opacity(model.artworkInFlight ? 0 : 0.45), radius: 8, y: 4)
        // Its glow and shadow settle in once the cover has landed.
        .animation(.easeOut(duration: 0.3), value: model.artworkInFlight)
        .scaleEffect(media.isPlaying || media.current == nil ? 1 : 0.9)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: media.isPlaying)
    }

    // MARK: Track details and controls

    private func details(_ track: NowPlaying) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                TrackHeading(lyrics: model.lyrics, showLyrics: prefs.showLyrics) {
                    VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                  }
                  .id(track.title + track.artist)
                  .transition(.song(media.skipDirection))
                } panel: {
                    LyricsPanel(lyrics: model.lyrics, media: media, accent: accent,
                                style: prefs.lyricsStyle, glow: prefs.lyricsGlow)
                        .frame(maxWidth: .infinity, maxHeight: 54, alignment: .leading)
                }
                AudioVisualizer(style: prefs.visualizer, playing: track.isPlaying, animate: animate,
                                color: accent, height: 20, tap: model.audioTap)
                    .padding(.top, 4)
            }

            if prefs.showProgress && track.duration > 0 {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    ScrubBar(
                        position: media.position(at: context.date),
                        duration: track.duration,
                        accent: accent,
                        onSeek: { media.seek(to: $0) }
                    )
                }
                .frame(height: 14)
            }

            // Play sits in the middle, with the modes on one side and the sound on the other.
            HStack(spacing: 0) {
                HStack(spacing: 10) {
                    if track.supportsModes {
                        ModeButton(symbol: "shuffle", isOn: track.shuffle, accent: accent, help: "Shuffle",
                                   action: media.toggleShuffle)
                        ModeButton(symbol: track.repeatMode.symbol, isOn: track.repeatMode != .off, accent: accent,
                                   help: repeatHelp(track), action: media.cycleRepeat)
                    }
                    if track.source == .music && prefs.musicLoveButton {
                        ModeButton(symbol: track.loved ? "heart.fill" : "heart", isOn: track.loved, accent: .pink,
                                   help: track.loved ? "Unfavourite" : "Favourite this song", action: media.toggleLove)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 14) {
                    SkipButton(forward: false, action: media.previousTrack)
                    Button(action: media.playPause) {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 31, weight: .semibold))
                            .frame(width: 44, height: 40)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(PressableStyle())
                    SkipButton(forward: true, action: media.nextTrack)
                }
                HStack(spacing: 6) {
                    IslandSlider(
                        value: audio.isMuted ? 0 : Double(audio.volume),
                        symbol: CompactView.volumeSymbol(audio.volume, muted: audio.isMuted),
                        color: .white
                    ) { audio.setVolume(Float($0)) }
                    .frame(maxWidth: 116)
                    OutputPicker(audio: audio, accent: accent)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .animation(islandSpring, value: track.title)
        .task(id: track.title + "|" + track.artist + "|\(prefs.showLyrics)") {
            if prefs.showLyrics {
                model.lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Nothing Playing")
                .font(.system(size: 17, weight: .bold))
            Text("Play something in any app and it appears here.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.55))
            HStack(spacing: 6) {
                if media.isInstalled(.music) {
                    Button { media.launch(.music) } label: { Label("Music", systemImage: "music.note") }
                }
                if media.isInstalled(.spotify) {
                    Button { media.launch(.spotify) } label: { Label("Spotify", systemImage: "music.note.list") }
                }
            }
            .buttonStyle(PillButtonStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func repeatHelp(_ track: NowPlaying) -> String {
        switch track.repeatMode {
        case .off: return "Repeat: Off"
        case .all: return "Repeat: All"
        case .one: return "Repeat: One"
        }
    }

}

/// Next / previous. The arrows nudge in their direction when pressed, as in Apple Music.
private struct SkipButton: View {
    let forward: Bool
    let action: () -> Void
    @State private var nudge: CGFloat = 0

    var body: some View {
        Button {
            action()
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            withAnimation(.easeOut(duration: 0.09)) { nudge = forward ? 6 : -6 }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.5).delay(0.09)) { nudge = 0 }
        } label: {
            Image(systemName: forward ? "forward.fill" : "backward.fill")
                .font(.system(size: 21, weight: .semibold))
                .offset(x: nudge)
                .frame(width: 36, height: 34)
        }
        .buttonStyle(PressableStyle())
        .help(forward ? "Next" : "Previous")
    }
}

extension AnyTransition {
    /// A new song arrives from the side you skipped towards, sharpening as it lands.
    static func song(_ direction: CGFloat) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: SongSlide(amount: 1, dx: 34 * direction), identity: SongSlide(amount: 0, dx: 0)),
            removal: .modifier(active: SongSlide(amount: 1, dx: -34 * direction), identity: SongSlide(amount: 0, dx: 0))
        )
    }
}

private struct SongSlide: ViewModifier {
    let amount: CGFloat
    let dx: CGFloat
    func body(content: Content) -> some View {
        content.offset(x: dx).blur(radius: 6 * amount).opacity(1 - Double(amount))
    }
}

/// A cover that dips slightly when pressed and never greys out.
private struct CoverStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Shuffle / repeat toggle: tinted with a small dot underneath when on, like Apple Music.
struct ModeButton: View {
    let symbol: String
    let isOn: Bool
    let accent: Color
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isOn ? accent : Color.white.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
                Circle()
                    .fill(accent)
                    .frame(width: 3.5, height: 3.5)
                    .opacity(isOn ? 1 : 0)
            }
            .frame(width: 26, height: 30)
        }
        .buttonStyle(PressableStyle())
        .help(help)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isOn)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: symbol)
    }
}

/// Progress bar that can be clicked or dragged to seek.
struct ScrubBar: View {
    let position: Double
    let duration: Double
    let accent: Color
    let onSeek: (Double) -> Void

    @State private var dragFraction: Double?
    @State private var hovering = false

    var body: some View {
        let fraction = dragFraction ?? (duration > 0 ? position / duration : 0)
        let clamped = min(max(fraction, 0), 1)
        let active = hovering || dragFraction != nil

        HStack(spacing: 8) {
            Text(formatTime(clamped * duration))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    Capsule().fill(accent).frame(width: max(0, geo.size.width * clamped))
                        // Two small steps a second already look continuous (the bar moves about a point at a
                        // time); animating between them kept the whole island redrawing at full speed.
                }
                .frame(height: active ? 7 : 4)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragFraction = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                        }
                        .onEnded { value in
                            let f = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            onSeek(f * duration)
                            dragFraction = nil
                        }
                )
                .onHover { hovering = $0 }
                .animation(.spring(response: 0.28, dampingFraction: 0.8), value: active)
            }
            Text("-" + formatTime(duration - clamped * duration))
        }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(.white.opacity(active ? 0.9 : 0.6))
        .animation(.easeOut(duration: 0.15), value: active)
    }
}

// MARK: - Lyrics

/// Title and artist, with lyrics beside them when the song has any. Without lyrics the title gets the
/// whole row instead of sitting next to a "no lyrics" note.
private struct TrackHeading<Title: View, Panel: View>: View {
    @ObservedObject var lyrics: LyricsService
    let showLyrics: Bool
    @ViewBuilder let title: Title
    @ViewBuilder let panel: Panel

    var body: some View {
        let hasLyrics = showLyrics && lyrics.state != .idle && lyrics.state != .notFound && lyrics.state != .loading
        HStack(alignment: .top, spacing: 10) {
            title.frame(maxWidth: hasLyrics ? 170 : .infinity, alignment: .leading)
            if hasLyrics { panel.transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: hasLyrics)
    }
}

/// Synced lyrics that follow the song, filling the space beside the track title.
struct LyricsPanel: View {
    @ObservedObject var lyrics: LyricsService
    let media: MediaController
    let accent: Color
    let style: LyricsStyle
    let glow: Bool

    var body: some View {
        switch lyrics.state {
        case .idle, .notFound:
            EmptyView()
        case .loading:
            HStack(spacing: 6) {
                ProgressView().controlSize(.mini)
                Text("Finding lyrics…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            }
            .frame(maxHeight: .infinity)
        case .plain(let text):
            ScrollView(.vertical, showsIndicators: false) {
                Text(text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .synced(let lines):
            // Wakes only when the next line is due, instead of checking several times a second.
            TimelineView(.explicit(Self.lineChanges(lines, media: media))) { context in
                let position = media.position(at: context.date) + Self.lead
                SyncedLyricsLines(lines: lines, index: Self.index(in: lines, at: position),
                                  accent: accent, style: style, glow: glow)
            }
        }
    }

    /// Lines appear slightly early, so they're readable as they're sung.
    static let lead = 0.25

    /// When each of the coming lines starts. Worked out again whenever the player reports something new
    /// (a seek, a pause, another song), because that redraws the view.
    static func lineChanges(_ lines: [LyricLine], media: MediaController) -> [Date] {
        let now = Date()
        guard media.isPlaying else { return [now] }
        let position = media.position(at: now) + lead
        return [now] + lines.filter { $0.time > position }.map { now.addingTimeInterval($0.time - position + 0.02) }
    }

    /// Index of the line being sung at `position`, or -1 before the first line.
    static func index(in lines: [LyricLine], at position: Double) -> Int {
        var low = 0, high = lines.count - 1, result = -1
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= position {
                result = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return result
    }
}

struct SyncedLyricsLines: View {
    let lines: [LyricLine]
    let index: Int
    let accent: Color
    let style: LyricsStyle
    let glow: Bool

    private func text(_ i: Int) -> String {
        guard i >= 0, i < lines.count else { return i < 0 ? "♪" : "" }
        let t = lines[i].text
        return t.isEmpty ? "♪" : t
    }

    var body: some View {
        ZStack(alignment: .leading) {
            VStack(alignment: .leading, spacing: 3) {
                if style == .threeLines {
                    Text(text(index - 1))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.3))
                        .lineLimit(1)
                }
                Text(text(index))
                    .font(.system(size: style == .threeLines ? 14 : 15, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(style == .threeLines ? 1 : 2)
                    .minimumScaleFactor(0.75)
                    .shadow(color: glow ? accent.opacity(0.7) : .clear, radius: 6)
                if style == .threeLines {
                    Text(text(index + 1))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(index)
            .transition(.asymmetric(
                insertion: .push(from: .bottom).combined(with: .opacity),
                removal: .push(from: .bottom).combined(with: .opacity)
            ))
        }
        .frame(maxHeight: .infinity)
        .clipped()
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
    }
}

/// Choose where sound plays: speakers, AirPods, AirPlay, a display…
struct OutputPicker: View {
    @ObservedObject var audio: SystemAudio
    let accent: Color

    var body: some View {
        Menu {
            Section("Play Sound Through") {
                ForEach(audio.outputs) { device in
                    Button {
                        audio.selectOutput(device.id)
                    } label: {
                        if device.id == audio.currentOutputID {
                            Label(device.name, systemImage: "checkmark")
                        } else {
                            Label(device.name, systemImage: device.symbol)
                        }
                    }
                }
            }
            Divider()
            Button("Sound Settings…") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        } label: {
            Image(systemName: audio.outputSymbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: 24, height: 24)
        .help("Sound output: \(audio.outputName)")
        .onAppear { audio.refreshOutputs() }
    }
}
