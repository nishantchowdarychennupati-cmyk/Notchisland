import SwiftUI

/// Now Playing as a page of its own: covers, records, and three ways to show the words.
struct MusicLook: View {
    let c: DeskContext
    let look: DeskLook
    let now: Date
    @ObservedObject private var media: MediaController
    @ObservedObject private var lyrics: LyricsService

    init(c: DeskContext, look: DeskLook, now: Date) {
        self.c = c
        self.look = look
        self.now = now
        media = c.model.media
        lyrics = c.model.lyrics
    }

    /// (At night the whole page is tinted red at the end.)
    private var white: Color { .white }

    var body: some View {
        let u = c.u
        ZStack {
            if c.style.night { Color.black } else { MusicBackdrop(media: media, kind: .artwork, beside: false) }
            if let track = media.current {
                switch look {
                case .captions, .spotlight, .stardust: words(track)
                default:
                    HStack(spacing: 14 * u) {
                        picture.frame(width: 62 * u, height: 62 * u)
                        details(track).frame(width: 62 * u)
                    }
                    .offset(x: look == .vinyl ? 3 * u : 0)
                }
            } else {
                VStack(spacing: 3 * u) {
                    Image(systemName: "music.note").font(.system(size: 14 * u, weight: .medium)).opacity(0.5)
                    Text("Nothing playing").font(c.style.big(7 * u))
                }
                .foregroundStyle(white.opacity(0.7))
            }
        }
        .saturation(c.style.night ? 0 : 1)
        .colorMultiply(c.style.night ? c.style.text : .white)
        .task(id: media.current.map { "\($0.title)|\($0.artist)" } ?? "") {
            guard !c.isStill, [.captions, .spotlight, .stardust].contains(look), let track = media.current, !c.model.prefs.incognito else { return }
            lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        }
    }

    @ViewBuilder private var picture: some View {
        let u = c.u
        switch look {
        case .vinyl: Turntable(image: media.artwork, playing: media.isPlaying && !c.isStill, diameter: 62 * u, progress: songPart)
        case .disc: CompactDiscView(image: media.artwork, playing: media.isPlaying && c.animate)
        default:
            FullPicture(image: media.artwork, box: CGSize(width: 62 * u, height: 62 * u))
        }
    }

    private var songPart: Double { media.current.map { $0.duration > 0 ? media.position(at: now) / $0.duration : 0 } ?? 0 }

    private func details(_ track: NowPlaying) -> some View {
        let u = c.u
        return VStack(spacing: 4 * u) {
            Text("NOW PLAYING · \(track.sourceLabel.uppercased())").font(.system(size: 2.4 * u, weight: .semibold)).tracking(0.5 * u).foregroundStyle(white.opacity(0.55))
            VStack(spacing: u) {
                Text(track.title).font(c.style.big(7.4 * u, .bold)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                Text(track.artist).font(c.style.big(5 * u, .medium)).foregroundStyle(white.opacity(0.75)).lineLimit(1)
                if !track.album.isEmpty { Text(track.album).font(c.style.big(3.4 * u, .medium)).foregroundStyle(white.opacity(0.5)).lineLimit(1) }
            }
            if track.duration > 0 {
                VStack(spacing: 1.2 * u) {
                    Capsule().fill(white.opacity(0.2)).frame(height: 1.1 * u)
                        .overlay(alignment: .leading) { GeometryReader { Capsule().fill(white.opacity(0.9)).frame(width: $0.size.width * min(max(songPart, 0), 1)) } }
                    HStack { Text(formatTime(media.position(at: now))); Spacer(); Text("-" + formatTime(max(track.duration - media.position(at: now), 0))) }
                        .font(.system(size: 2.5 * u, weight: .medium)).monospacedDigit().foregroundStyle(white.opacity(0.55))
                }
            }
            HStack(spacing: 6 * u) {
                control(media.skipSymbol(false), 5) { media.previousTrack() }
                control(track.isPlaying ? "pause.fill" : "play.fill", 7.4) { media.playPause() }
                control(media.skipSymbol(true), 5) { media.nextTrack() }
            }
        }
        .foregroundStyle(white)
    }

    private func control(_ symbol: String, _ size: CGFloat, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: size * c.u, weight: .semibold)).contentTransition(.symbolEffect(.replace)).frame(width: size * 1.7 * c.u, height: 10 * c.u).contentShape(Rectangle()) }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(playerHint(symbol))
    }

    // MARK: Words

    private func words(_ track: NowPlaying) -> some View {
        let u = c.u
        return ZStack {
            switch lyrics.state {
            case .synced(let lines):
                SungWords(c: c, look: look, media: media, lines: lines).padding(.horizontal, 12 * u)
            default:
                VStack(spacing: 6 * u) {
                    FullPicture(image: media.artwork, box: CGSize(width: 44 * u, height: 44 * u))
                    Text(track.title).font(c.style.big(7 * u, .bold)).lineLimit(1)
                    Text(reason).font(c.style.big(3.4 * u, .medium)).foregroundStyle(white.opacity(0.5))
                }
            }
            VStack {
                VStack(spacing: 0) {
                    Text(now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))).font(.system(size: 2.4 * u, weight: .semibold)).opacity(0.6)
                    Text(c.style.time(now)).font(c.style.big(7 * u, .medium)).monospacedDigit().opacity(0.85)
                }
                Spacer()
                HStack(spacing: 2 * u) {
                    ArtworkView(image: media.artwork, cornerRadius: u).frame(width: 8 * u, height: 8 * u)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(track.title).font(.system(size: 2.8 * u, weight: .semibold))
                        Text(track.artist).font(.system(size: 2.4 * u, weight: .medium)).opacity(0.6)
                    }
                    .lineLimit(1)
                    Spacer()
                }
            }
            .padding(5 * u)
        }
        .foregroundStyle(white)
    }

    private var reason: String {
        switch lyrics.state {
        case .loading, .idle: return "Looking for the words…"
        case .plain: return "This song’s words don’t come with their timing"
        default: return "No words are listed for this song"
        }
    }
}

/// The whole picture, square or wide.
struct FullPicture: View {
    let image: NSImage?
    let box: CGSize

    var body: some View {
        let own = image?.size ?? CGSize(width: 1, height: 1), scale = min(box.width / max(own.width, 1), box.height / max(own.height, 1))
        ArtworkView(image: image, cornerRadius: min(own.height * scale * 0.06, 24)).frame(width: own.width * scale, height: own.height * scale)
            .shadow(color: .black.opacity(0.4), radius: box.height * 0.05, y: box.height * 0.025)
    }
}

/// Words as they're sung. When each word starts is worked out from its length within the line.
private struct SungWords: View {
    let c: DeskContext
    let look: DeskLook
    @ObservedObject var media: MediaController
    let lines: [LyricLine]

    struct Word: Identifiable { let id: Int, text: String, start: Double, end: Double }

    static func split(_ line: LyricLine, next: LyricLine?) -> [Word] {
        let parts = line.text.split(separator: " ").map(String.init), total = Double(parts.reduce(0) { $0 + $1.count + 2 })
        let length = SweepLine.length(of: line, until: next)
        var at = line.time, list: [Word] = []
        for (i, part) in parts.enumerated() {
            let d = length * Double(part.count + 2) / max(total, 1)
            list.append(Word(id: i, text: part, start: at, end: at + d))
            at += d
        }
        return list
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !media.isPlaying || c.isStill)) { context in
            let position = media.position(at: context.date) + LyricsPanel.lead - c.store.s.lyricsShift
            let index = LyricsPanel.index(in: lines, at: position)
            if index >= 0, index < lines.count {
                let line = lines[index], words = Self.split(line, next: index + 1 < lines.count ? lines[index + 1] : nil), u = c.u
                Group {
                    if words.isEmpty {
                        Text("♪").font(.system(size: 20 * u)).opacity(0.5)
                    } else {
                        switch look {
                        case .spotlight: spotlight(words, position)
                        case .stardust: stardust(words, position)
                        default: captions(words, position, previous: index > 0 ? lines[index - 1].text : "")
                        }
                    }
                }
                .id(index)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 5 * u)), removal: .opacity.combined(with: .offset(y: -7 * u))))
                .animation(.easeOut(duration: 0.4), value: index)
            } else {
                Text("♪").font(.system(size: 20 * c.u)).opacity(0.5)
            }
        }
    }

    private func amount(_ word: Word, _ position: Double, over: Double = 0.22) -> Double { min(max((position - word.start) / over, 0), 1) }

    private func captions(_ words: [Word], _ position: Double, previous: String) -> some View {
        let u = c.u, long = words.reduce(0) { $0 + $1.text.count } > 34
        return VStack(spacing: 5 * u) {
            Text(previous).font(c.style.big(6 * u, .semibold)).opacity(0.22).blur(radius: 0.5 * u).lineLimit(1)
            WrapLayout(spacing: 3.4 * u, lineSpacing: 1.6 * u) {
                ForEach(words) { word in
                    let a = amount(word, position), sung = position > word.end
                    Text(word.text).font(c.style.big((long ? 12 : 16) * u, .heavy)).opacity(0.16 + (sung ? 0.6 : 0.84) * a)
                        .scaleEffect(1 + 0.05 * sin(a * .pi)).offset(y: (1 - a) * 1.4 * u)
                }
            }
        }
    }

    private func spotlight(_ words: [Word], _ position: Double) -> some View {
        let u = c.u, current = words.last { $0.start <= position } ?? words[0], a = amount(current, position, over: 0.3)
        let before = words.prefix { $0.id < current.id }.suffix(3).map(\.text).joined(separator: " ")
        return VStack(spacing: 2 * u) {
            Text(before.isEmpty ? " " : before).font(.system(size: 7 * u, weight: .medium, design: .serif)).opacity(0.35).lineLimit(1)
            Text(current.text).font(.system(size: 30 * u, weight: .semibold, design: .serif)).italic().lineLimit(1).minimumScaleFactor(0.3)
                .blur(radius: (1 - a) * 3 * u).opacity(0.25 + 0.75 * a).scaleEffect(0.92 + 0.08 * a).id(current.id)
        }
    }

    private func stardust(_ words: [Word], _ position: Double) -> some View {
        let u = c.u, long = words.reduce(0) { $0 + $1.text.count } > 34, end = words.last?.end ?? 0
        return WrapLayout(spacing: 3.2 * u, lineSpacing: 1.6 * u) {
            ForEach(words) { word in
                let a = amount(word, position, over: 0.5), gone = min(max((position - end - 0.25 - Double(word.id) * 0.05) / 0.7, 0), 1)
                Text(word.text).font(c.style.big((long ? 11 : 14) * u, .bold)).opacity(a * (1 - gone)).blur(radius: ((1 - a) + gone) * u)
                    .overlay { Dust(seed: UInt64(word.id + 1), gather: a, scatter: gone).padding(-7 * u) }
            }
        }
    }

    /// Points of light that come together into a word and drift off again.
    private struct Dust: View {
        let seed: UInt64
        let gather: Double, scatter: Double
        var body: some View {
            Canvas { context, size in
                let away = max(1 - gather, scatter)
                guard away > 0.01, away < 0.995 else { return }
                var random = SeededRandom(seed: seed)
                for _ in 0..<44 {
                    let x = random.next(in: 0.16...0.84), y = random.next(in: 0.36...0.64), dx = random.next(in: -0.55...0.55), dy = random.next(in: -0.9...0.6), r = random.next(in: 0.6...1.9)
                    let p = CGPoint(x: size.width * (x + dx * away * away), y: size.height * (y + (dy - (scatter > 0 ? 0.4 : 0)) * away * away))
                    context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.85 * sin(away * .pi))))
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Lines of words, each line centred.
struct WrapLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private func rows(_ width: CGFloat, _ views: Subviews) -> [(range: Range<Int>, width: CGFloat, height: CGFloat)] {
        var list: [(range: Range<Int>, width: CGFloat, height: CGFloat)] = [], start = 0, w: CGFloat = 0, h: CGFloat = 0
        for i in views.indices {
            let size = views[i].sizeThatFits(.unspecified)
            if i > start, w + spacing + size.width > width { list.append((start..<i, w, h)); (start, w, h) = (i, 0, 0) }
            w += (i > start ? spacing : 0) + size.width
            h = max(h, size.height)
        }
        if start < views.count { list.append((start..<views.count, w, h)) }
        return list
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let list = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: list.map(\.width).max() ?? 0, height: list.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(list.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(bounds.width, subviews) {
            var x = bounds.midX - row.width / 2
            for i in row.range {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

/// A disc printed with the cover, with a band of colour that stays put while the disc turns under it.
struct CompactDiscView: View {
    let image: NSImage?
    let playing: Bool

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.86), Color(white: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing))
                SpinningPicture(image: image, playing: playing, period: 4).frame(width: d * 0.965, height: d * 0.965)
                Circle().fill(AngularGradient(stops: Self.rainbow, center: .center, angle: .degrees(-40))).blendMode(.screen).opacity(0.75).padding(d * 0.018)
                Circle().fill(Color(white: 0.85).opacity(0.85)).frame(width: d * 0.29).overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: d * 0.006))
                Circle().strokeBorder(.black.opacity(0.18), lineWidth: d * 0.004).frame(width: d * 0.22)
                Circle().fill(.black.opacity(0.82)).frame(width: d * 0.115)
                Circle().strokeBorder(.white.opacity(0.5), lineWidth: d * 0.005)
            }
            .frame(width: d, height: d)
            .compositingGroup()
            .shadow(color: .black.opacity(0.45), radius: d * 0.05, y: d * 0.025)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private static let rainbow: [Gradient.Stop] = {
        var stops: [Gradient.Stop] = []
        for start in [0.02, 0.52] {
            stops.append(.init(color: .clear, location: start))
            for (i, hue) in [0.95, 0.12, 0.3, 0.5, 0.65, 0.8].enumerated() { stops.append(.init(color: Color(hue: hue, saturation: 0.75, brightness: 0.8).opacity(0.75), location: start + 0.04 + Double(i) * 0.03)) }
            stops.append(.init(color: .clear, location: start + 0.26))
        }
        stops.append(.init(color: .clear, location: 1))
        return stops
    }()
}

/// A round picture the window server turns by itself.
struct SpinningPicture: NSViewRepresentable {
    let image: NSImage?
    let playing: Bool
    var period = 5.0

    func makeNSView(context: Context) -> Turning { Turning(period: period) }
    func updateNSView(_ view: Turning, context: Context) { view.show(image); view.isPlaying = playing }

    final class Turning: NSView {
        private let part = CALayer()
        private var shown: NSImage?
        private var isTurning = false
        var isPlaying = false { didSet { if isPlaying != oldValue { turn() } } }

        init(period: Double) {
            super.init(frame: .zero)
            wantsLayer = true
            part.contentsGravity = .resizeAspectFill
            part.masksToBounds = true
            part.backgroundColor = NSColor(white: 0.25, alpha: 1).cgColor
            layer?.addSublayer(part)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            (spin.fromValue, spin.toValue) = (0, -2 * Double.pi)
            spin.duration = period
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            part.add(spin, forKey: "spin")
            part.speed = 0
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ image: NSImage?) {
            guard image !== shown else { return }
            shown = image
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            part.contents = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            CATransaction.commit()
        }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let side = min(bounds.width, bounds.height)
            part.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            part.position = CGPoint(x: bounds.midX, y: bounds.midY)
            part.cornerRadius = side / 2
            CATransaction.commit()
        }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); turn() }
        private func turn() {
            let go = isPlaying && window != nil
            guard go != isTurning else { return }
            isTurning = go
            if go {
                let stopped = part.timeOffset
                (part.speed, part.timeOffset, part.beginTime) = (1, 0, 0)
                part.beginTime = part.convertTime(CACurrentMediaTime(), from: nil) - stopped
            } else {
                let now = part.convertTime(CACurrentMediaTime(), from: nil)
                (part.speed, part.timeOffset) = (0, now)
            }
        }
    }
}
