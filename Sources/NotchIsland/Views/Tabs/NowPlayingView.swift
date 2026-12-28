import SwiftUI

/// The Now Playing tab: music only, with room for large artwork, seeking and volume.
struct NowPlayingView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var audio: SystemAudio
    @ObservedObject var prefs: Preferences
    @Environment(\.isRehearsal) private var isRehearsal

    init(model: IslandModel, prefs: Preferences) {
        self.model = model
        media = model.media
        audio = model.audio
        self.prefs = prefs
    }

    private var accent: Color { model.accent }
    private var animate: Bool { model.animateVisualizer }

    /// The song's words, if it has timed ones and you've asked to see them all.
    private var allLines: [LyricLine]? {
        guard model.isShowingAllLyrics, case .synced(let lines) = model.lyrics.state else { return nil }
        return lines
    }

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
                .hint(media.current.map { "Open \($0.sourceLabel)" } ?? "")
            ZStack(alignment: .topLeading) {
                if let lines = allLines {
                    wordsPage(lines).transition(.blurReplace)
                } else if let track = media.current {
                    details(track).transition(.blurReplace)
                } else {
                    emptyState
                }
            }
            .animation(.spring(response: 0.42, dampingFraction: 0.88), value: allLines == nil)
            .modifier(ClearOfArtwork(progress: model.isOpen ? 1 : 0, active: model.artworkInFlight))
            .animation(model.isOpen ? islandSpring : islandCloseSpring, value: model.isOpen)
        }
        .padding(.horizontal, 4)
        // Rolling the wheel anywhere over the player turns the volume, as in most players.
        .wheelTarget(.volume, outset: 0) { steps in audio.setVolume(audio.volume + Float(steps) / 32) }
        // (Here rather than in the player, so the lyrics page moves on to the next song too.)
        .task(id: media.current.map { "\($0.title)|\($0.artist)|\(prefs.showLyrics)" } ?? "") {
            guard prefs.showLyrics, !isRehearsal, let track = media.current else { return }
            model.lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        }
    }

    // MARK: Artwork

    private var artwork: some View {
        ZStack {
            // The glow is drawn behind the art and kept inside this box (see the clip below) so it
            // never bleeds into the island's edges or across into the scrub bar.
            if prefs.artworkGlow, let art = media.thumbnail {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 102, height: 102)
                    .clipped()
                    .blur(radius: 8)
                    .opacity(model.artworkInFlight ? 0 : (media.isPlaying ? 0.55 : 0.22))
            }
            ArtworkView(image: media.thumbnail, cornerRadius: 20, accent: accent,
                        spinning: prefs.artworkSpin && animate, slide: media.skipDirection)
                .frame(width: 118, height: 118)
                .artworkSpot("open", inFlight: model.artworkInFlight)
        }
        // The halo fades out inside a box that fits the tab's height, so no edge of it is ever cut.
        .frame(width: 132, height: 132)
        .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
        .shadow(color: .black.opacity(model.artworkInFlight ? 0 : 0.45), radius: 8, y: 4)
        // Whose song it is: the player's icon on the corner of the cover.
        .overlay(alignment: .bottomTrailing) {
            if let id = media.current?.appID {
                AppIcon(bundleID: id)
                    .frame(width: 26, height: 26)
                    .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
                    .offset(x: 1, y: 1)
                    .opacity(model.artworkInFlight ? 0 : 1)
            }
        }
        // Its glow and shadow settle in once the cover has landed.
        .animation(.easeOut(duration: 0.3), value: model.artworkInFlight)
        .scaleEffect(media.isPlaying || media.current == nil ? 1 : 0.9)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: media.isPlaying)
    }

    // MARK: Every word of the song

    private func wordsPage(_ lines: [LyricLine]) -> some View {
        FullLyrics(media: media, lines: lines, sweep: prefs.lyricsSweep)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 6) {
                    Button { withAnimation(islandSpring) { model.showsFullLyrics = false } } label: { Image(systemName: "chevron.down") }
                        .hint("Back to the player")
                    Button(action: media.playPause) {
                        Image(systemName: media.isPlaying ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace))
                    }
                    .hint(media.isPlaying ? "Pause" : "Play")
                }
                .buttonStyle(IconButtonStyle(size: 28))
            }
            .overlay(alignment: .bottomTrailing) { LyricTiming(lyrics: model.lyrics) }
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
                    TimelineView(.everyMinute) { _ in Text(track.byline(at: media.position(at: Date()))) }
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
                HStack(spacing: 6) {
                    PlayerSwitcher(media: media, accent: accent)
                    WordsButton(lyrics: model.lyrics, show: prefs.showLyrics) { withAnimation(islandSpring) { model.showsFullLyrics = true } }
                    AudioVisualizer(style: prefs.visualizer, playing: track.isPlaying, animate: animate,
                                    color: accent, height: 20, tap: model.audioTap)
                }
                .padding(.top, 2)
            }

            if let trouble = media.trouble {
                TroubleNote(media: media, trouble: trouble)
            } else if prefs.showProgress && track.duration > 0 {
                // Once a second is enough for the times; the bar moves by itself.
                TimelineView(.song(media)) { _ in
                    ScrubBar(
                        position: media.position(at: Date()),
                        duration: track.duration,
                        isPlaying: track.isPlaying,
                        accent: accent,
                        onSeek: { media.seek(to: $0) }
                    )
                }
                .frame(height: 14)
                .wheelTarget(.scrub, outset: 7) { steps in
                    guard let track = media.current, track.duration > 0 else { return }
                    media.seek(to: min(max(media.position(at: Date()) + steps * 5, 0), track.duration - 1))
                }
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
                    SkipButton(forward: false, symbol: media.skipSymbol(false), action: media.previousTrack)
                    Button(action: media.playPause) {
                        Image(systemName: track.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 31, weight: .semibold))
                            .frame(width: 44, height: 40)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(PressableStyle())
                    SkipButton(forward: true, symbol: media.skipSymbol(true), action: media.nextTrack)
                }
                HStack(spacing: 6) {
                    IslandSlider(
                        value: audio.isMuted ? 0 : Double(audio.volume),
                        symbol: CompactView.volumeSymbol(audio.volume, muted: audio.isMuted),
                        color: .white
                    ) { audio.setVolume(Float($0)) }
                    .frame(maxWidth: 108)
                    // Many monitors have no volume a Mac can change: better to say so than to slide for nothing.
                    .disabled(!audio.canSetVolume)
                    .opacity(audio.canSetVolume ? 1 : 0.35)
                    .help(audio.canSetVolume ? "Volume" : "This output has no volume of its own to change")
                    SleepMenu(sleep: model.sleepTimer, media: media, accent: accent)
                    OutputPicker(audio: audio, accent: accent)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .animation(islandSpring, value: track.title)
    }

    /// Nothing plays: a way to start something, and your day beside it.
    private var emptyState: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing Playing").font(.system(size: 17, weight: .bold))
                if let trouble = media.trouble { TroubleNote(media: media, trouble: trouble) } else {
                    Text("Whatever plays, in any app, shows up here.").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 7) {
                    // Whatever you had on last, without looking for its app.
                    Button { media.startAgain() } label: { Label("Play", systemImage: "play.fill") }.buttonStyle(PillButtonStyle(tint: .white, prominent: true, large: true)).help("Carry on with what played last")
                    if media.isInstalled(.spotify) { Button("Spotify") { media.start(.spotify) }.buttonStyle(PillButtonStyle(large: true)) }
                    if media.isInstalled(.music) { Button("Music") { media.start(.music) }.buttonStyle(PillButtonStyle(large: true)) }
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DayGlance(model: model)
        }
        .frame(maxHeight: .infinity)
    }

    private func repeatHelp(_ track: NowPlaying) -> String {
        switch track.repeatMode {
        case .off: return "Repeat: Off"
        case .all: return "Repeat: All"
        case .one: return "Repeat: One"
        }
    }

}

/// Why pressing play did nothing, and the way out of it.
struct TroubleNote: View {
    @ObservedObject var media: MediaController
    let trouble: MediaController.Trouble

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(words).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.white.opacity(0.8))
            Spacer(minLength: 0)
            Button(action: act) { Text(refused ? "Allow…" : "Open It") }.buttonStyle(PillButtonStyle(tint: .orange))
        }
        .font(.system(size: 12, weight: .medium))
        .frame(height: 24)
        .transition(.opacity)
    }

    private var refused: Bool { if case .refused = trouble { return true }; return false }
    private var words: String {
        switch trouble {
        case .refused(let source): return "macOS doesn’t let NotchIsland control \(source.appName) yet"
        case .silent(let name, _): return "\(name.isEmpty ? "The player" : name) didn’t answer"
        }
    }

    private func act() {
        switch trouble {
        case .refused: media.askForPermission()
        case .silent(_, let id):
            media.dismissTrouble()
            if let id, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil) }
        }
    }
}

/// Two or more players with something on, such as a film and a song: click one to show and control it.
private struct PlayerSwitcher: View {
    @ObservedObject var media: MediaController
    let accent: Color
    @Namespace private var space

    var body: some View {
        if media.players.count > 1 {
            HStack(spacing: 1) {
                ForEach(media.players, id: \.source) { player in
                    let on = player.source == media.current?.source
                    Button { withAnimation(islandSpring) { media.show(player.source) } } label: {
                        icon(player)
                            .frame(width: 18, height: 18)
                            .opacity(on ? 1 : 0.6)
                            .padding(.horizontal, 5)
                            .frame(height: 24)
                            .background {
                                if on { Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "on", in: space) }
                            }
                            // This one is playing too.
                            .overlay(alignment: .bottomTrailing) {
                                if player.isPlaying && !on { Circle().fill(accent).frame(width: 5, height: 5).offset(x: -2, y: -2) }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .help("\(player.sourceLabel): \(player.title)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .contextMenu {
                        Button("Show \(player.sourceLabel)") { withAnimation(islandSpring) { media.show(player.source) } }
                        Button("Play Only \(player.sourceLabel)") { withAnimation(islandSpring) { media.playOnly(player.source) } }
                    }
                }
                if let current = media.current, media.other != nil {
                    Button { withAnimation(islandSpring) { media.playOnly(current.source) } } label: {
                        Image(systemName: "1.circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
                            .frame(width: 22, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .hint("Play only this one and pause the other")
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .background(Capsule().fill(.white.opacity(0.08)))
            .animation(.spring(response: 0.34, dampingFraction: 0.78), value: media.other?.source)
            .transition(.scale(scale: 0.8, anchor: .trailing).combined(with: .opacity))
        }
    }

    @ViewBuilder private func icon(_ player: NowPlaying) -> some View {
        if let id = player.appID { AppIcon(bundleID: id) } else { Image(systemName: "globe").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white) }
    }
}

/// Next / previous. The arrows nudge in their direction when pressed, as in Apple Music.
private struct SkipButton: View {
    let forward: Bool
    let symbol: String
    let action: () -> Void
    @State private var nudge: CGFloat = 0

    var body: some View {
        Button {
            action()
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            withAnimation(.easeOut(duration: 0.09)) { nudge = forward ? 6 : -6 }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.5).delay(0.09)) { nudge = 0 }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .semibold))
                .offset(x: nudge)
                .frame(width: 36, height: 34)
        }
        .buttonStyle(PressableStyle())
        .hint(symbol.hasSuffix("10") ? (forward ? "Ten seconds on" : "Ten seconds back") : (forward ? "Next" : "Previous"))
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

/// Opens the full lyrics. Only there when the song has timed ones.
private struct WordsButton: View {
    @ObservedObject var lyrics: LyricsService
    let show: Bool
    let action: () -> Void

    var body: some View {
        if show, case .synced = lyrics.state {
            Button(action: action) { Image(systemName: "quote.bubble.fill") }
                .buttonStyle(IconButtonStyle(size: 24))
                .hint("Show all the lyrics")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }
}

/// Words that run ahead of the singer or behind: move them half a second. It's remembered for the song.
private struct LyricTiming: View {
    @ObservedObject var lyrics: LyricsService
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 0) {
            Button { lyrics.nudge(by: -0.5) } label: { Image(systemName: "minus") }.hint("Words come too late: show them sooner")
            if lyrics.shift != 0 {
                Text(String(format: "%+.1f s", lyrics.shift))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .contentTransition(.numericText())
                    .onTapGesture { lyrics.nudge(by: -lyrics.shift) }
                    .help("Click for the original timing")
                    .transition(.opacity)
            }
            Button { lyrics.nudge(by: 0.5) } label: { Image(systemName: "plus") }.hint("Words come too soon: show them later")
        }
        .buttonStyle(IconButtonStyle(size: 22))
        .padding(2)
        .background(Capsule().fill(.black.opacity(0.45)))
        .opacity(hovering ? 1 : 0.45)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: lyrics.shift)
    }
}

/// Stop the music by itself: after a while, or when this song ends.
private struct SleepMenu: View {
    @ObservedObject var sleep: SleepTimer
    let media: MediaController
    let accent: Color

    var body: some View {
        Menu {
            Section("Stop the Music") {
                ForEach([15, 30, 45, 60], id: \.self) { minutes in
                    Button("In \(minutes) Minutes") { sleep.start(after: Double(minutes * 60)) }
                }
                if let track = media.current, track.duration > 0 {
                    Button("When This Song Ends") { sleep.start(after: max(track.duration - media.position(at: Date()) - 8, 1)) }
                }
            }
            if sleep.isFading {
                Divider()
                Button("Keep Playing") { sleep.cancel() }
            }
            if let end = sleep.endsAt {
                Divider()
                Button("Turn Off (stops at \(end.formatted(date: .omitted, time: .shortened)))") { sleep.cancel() }
            }
        } label: {
            Image(systemName: sleep.endsAt == nil ? "moon.zzz" : "moon.zzz.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(sleep.endsAt == nil ? Color.white.opacity(0.7) : accent)
                .frame(width: 24, height: 24)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .hint(sleep.endsAt.map { "The music stops at \($0.formatted(date: .omitted, time: .shortened))" } ?? "Sleep timer")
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
        .hint(help)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isOn)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: symbol)
    }
}

/// Progress bar that can be clicked or dragged to seek.
struct ScrubBar: View {
    let position: Double
    let duration: Double
    var isPlaying = false
    let accent: Color
    let onSeek: (Double) -> Void

    @State private var dragFraction: Double?
    @State private var hovering = false
    /// Where the pointer is along the bar, for the time preview.
    @State private var pointer: CGFloat?

    var body: some View {
        let fraction = dragFraction ?? (duration > 0 ? position / duration : 0)
        let clamped = min(max(fraction, 0), 1)
        let active = hovering || dragFraction != nil

        HStack(spacing: 8) {
            Text(formatTime(clamped * duration))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.18))
                    GlidingBar(position: clamped * duration, duration: duration, isMoving: isPlaying && dragFraction == nil, color: accent)
                }
                .frame(height: active ? 7 : 4)
                .frame(maxHeight: .infinity)
                // The time you'd jump to, right above the pointer.
                .overlay(alignment: .topLeading) {
                    if let pointer, active {
                        let share = Double(min(max(pointer / max(geo.size.width, 1), 0), 1))
                        Text(formatTime(share * duration))
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2.5)
                            .background(Capsule().fill(.black.opacity(0.8)).overlay(Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.75)))
                            .fixedSize()
                            .frame(width: 0, height: 0)
                            .offset(x: min(max(pointer, 18), geo.size.width - 18), y: -9)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .bottom)))
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let point) = phase { pointer = point.x } else { pointer = nil }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            dragFraction = min(max(value.location.x / max(geo.size.width, 1), 0), 1)
                            pointer = value.location.x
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
                                  accent: accent, style: style, glow: glow, media: Preferences.shared.lyricsSweep ? media : nil)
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
    /// Given when lines should fill as they're sung.
    var media: MediaController? = nil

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
                if let media, index >= 0, index < lines.count, !lines[index].text.isEmpty, lines[index].text.count < 44 {
                    // Fills as it's sung.
                    SweepLine(text: lines[index].text, size: style == .threeLines ? 14 : 15, start: lines[index].time,
                              duration: SweepLine.length(of: lines[index], until: index + 1 < lines.count ? lines[index + 1] : nil),
                              media: media, stamp: media.sampledAt, playing: media.isPlaying)
                        .shadow(color: glow ? accent.opacity(0.7) : .clear, radius: 6)
                } else {
                    Text(text(index))
                        .font(.system(size: style == .threeLines ? 14 : 15, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(style == .threeLines ? 1 : 2)
                        .minimumScaleFactor(0.75)
                        .shadow(color: glow ? accent.opacity(0.7) : .clear, radius: 6)
                }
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
        // (The list keeps itself up to date. Reading it here held up the player just as it slid in.)
        .help("Sound output: \(audio.outputName)")
        .accessibilityLabel("Sound output")
    }
}

/// The time, the weather and what's next, for when there's no music to show.
private struct DayGlance: View {
    @ObservedObject var model: IslandModel
    @ObservedObject private var weather: WeatherService
    @ObservedObject private var calendar: CalendarService

    init(model: IslandModel) {
        self.model = model
        weather = model.weather
        calendar = model.calendar
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = context.date, next = calendar.upcoming.first { $0.end > now && $0.end.timeIntervalSince($0.start) < 23 * 3600 }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: -2) {
                        Text(now, format: .dateTime.hour().minute()).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                        Text(now, format: .dateTime.weekday(.wide).day().month(.wide)).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer(minLength: 8)
                    if let today = weather.current {
                        Button { model.select(.world) } label: {
                            HStack(spacing: 5) {
                                Image(systemName: WeatherService.symbol(code: today.code, isDay: today.isDay)).symbolRenderingMode(.multicolor).font(.system(size: 17))
                                Text(weather.formatted(today.temperature)).font(.system(size: 17, weight: .semibold)).monospacedDigit()
                            }
                            .padding(.top, 9)
                        }
                        .buttonStyle(PressableStyle())
                        .help("The weather")
                    }
                }
                Spacer(minLength: 6)
                Button { model.select(.agenda) } label: {
                    HStack(spacing: 9) {
                        Capsule().fill(next.map { Color(nsColor: $0.color) } ?? Color.white.opacity(0.25)).frame(width: 3.5, height: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(next?.title ?? (calendar.hasAccess ? "Nothing left today" : "Your next event")).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            Text(next.map { $0.start <= now ? "Now, until \($0.end.formatted(date: .omitted, time: .shortened))" : $0.start.formatted(.relative(presentation: .named)).firstUppercased } ?? (calendar.hasAccess ? "Enjoy it" : "Allow the calendar in Agenda")).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .help("Your agenda")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 292)
        .frame(maxHeight: .infinity)
        .islandCard()
    }
}

private extension String { var firstUppercased: String { prefix(1).uppercased() + dropFirst() } }
