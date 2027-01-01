import AppKit
import CoreImage
import SwiftUI

/// The full-size player: the whole picture of what's playing, its controls, and the words beside it.
struct FullLockPlayer: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var stage: LockStage
    @ObservedObject var media: MediaController
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var prefs: Preferences
    let track: NowPlaying
    let room: CGSize

    init(model: IslandModel, stage: LockStage, track: NowPlaying, room: CGSize) {
        self.model = model
        self.stage = stage
        media = model.media
        lyrics = model.lyrics
        prefs = model.prefs
        self.track = track
        self.room = room
    }

    private var onGlass: Bool { stage.backdrop == .wallpaper }
    private var beside: Bool { stage.backdrop == .vinyl }

    private var hasWords: Bool {
        guard prefs.lockLyrics else { return false }
        switch lyrics.state {
        case .synced, .plain: return true
        default: return false
        }
    }

    var body: some View {
        let inset: CGFloat = onGlass ? 24 : 0
        let space = CGSize(width: room.width - inset * 2, height: room.height - inset * 2)
        Group {
            if beside {
                // The record already shows the cover, so with lyrics the picture makes room for the words.
                let width = min(space.width, 520)
                VStack(spacing: 20) {
                    if hasWords {
                        HStack(spacing: 14) {
                            picture(in: CGSize(width: 120, height: 72))
                            title(centred: false)
                            Spacer(minLength: 0)
                            tuck
                        }
                        words(size: 24, width: width)
                    } else {
                        picture(in: CGSize(width: width, height: max(space.height - 230, 120)))
                        title(centred: true).overlay(alignment: .trailing) { tuck }
                    }
                    LockTransport(media: media, audio: model.audio, track: track)
                }
                .frame(width: width)
                .frame(maxHeight: space.height)
            } else {
                let column = min(hasWords ? space.width * 0.44 : space.width, 460)
                HStack(spacing: 44) {
                    VStack(spacing: 18) {
                        picture(in: CGSize(width: column, height: max(space.height - 230, 120)))
                        title(centred: !hasWords).overlay(alignment: .trailing) { tuck }
                        LockTransport(media: media, audio: model.audio, track: track)
                    }
                    .frame(width: column)
                    if hasWords {
                        words(size: 25, width: min(space.width - column - 44, 480))
                            .transition(.opacity.combined(with: .offset(x: 24)))
                    }
                }
            }
        }
        .padding(inset)
        .background { if onGlass { GlassSurface(shape: RoundedRectangle(cornerRadius: 36, style: .continuous)) } }
        .animation(.spring(response: 0.55, dampingFraction: 0.88), value: hasWords)
        .task(id: "\(track.title)|\(track.artist)|\(prefs.lockLyrics)") {
            guard prefs.lockLyrics, !prefs.incognito else { return }
            lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        }
    }

    /// The whole picture, square or wide, never cropped.
    private func picture(in box: CGSize) -> some View {
        let own = media.artwork?.size ?? CGSize(width: 1, height: 1)
        let scale = min(box.width / max(own.width, 1), box.height / max(own.height, 1))
        let size = CGSize(width: own.width * scale, height: own.height * scale)
        let shape = RoundedRectangle(cornerRadius: min(size.height * 0.07, 22), style: .continuous)
        return ZStack {
            if let image = media.artwork {
                Image(nsImage: image).resizable().interpolation(.high).id(ObjectIdentifier(image)).transition(.opacity)
            } else {
                Color.white.opacity(0.1)
                Image(systemName: "music.note").font(.system(size: size.height * 0.3)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.45), radius: 26, y: 12)
        // It settles back a little when paused, as in Apple Music.
        .scaleEffect(track.isPlaying ? 1 : 0.94)
        .animation(Motion.page, value: track.isPlaying)
        .animation(.easeInOut(duration: 0.4), value: media.artwork.map { ObjectIdentifier($0) })
    }

    private func title(centred: Bool) -> some View {
        VStack(alignment: centred ? .center : .leading, spacing: 3) {
            Text(track.title).font(.system(size: 22, weight: .bold)).lineLimit(1)
            Text(track.artist.isEmpty ? track.sourceLabel : track.artist)
                .font(.system(size: 16, weight: .medium)).foregroundStyle(.white.opacity(0.68)).lineLimit(1)
        }
        .padding(.leading, centred ? 34 : 0)
        .padding(.trailing, 34)
        .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
    }

    /// Back to the ordinary lock screen with a small card, until the next time.
    private var tuck: some View {
        Button { stage.isTucked = true } label: {
            Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(.white.opacity(0.14)))
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Make smaller")
    }

    @ViewBuilder private func words(size: CGFloat, width: CGFloat) -> some View {
        Group {
            switch lyrics.state {
            case .synced(let lines):
                FullLyrics(media: media, lines: lines, sweep: prefs.lyricsSweep, size: size, sweepLimit: Int(width / (size * 0.58)))
            case .plain(let text):
                ScrollView(.vertical, showsIndicators: false) {
                    Text(text).font(.system(size: size * 0.72, weight: .semibold)).lineSpacing(7)
                        .foregroundStyle(.white.opacity(0.82)).frame(maxWidth: .infinity, alignment: .leading)
                }
            default: Color.clear
            }
        }
        .frame(width: max(width, 200))
        .frame(maxHeight: .infinity)
    }
}

// MARK: - In place of the wallpaper

private struct BackdropArt {
    private static let paints = PaintBox()

    /// A soft wash of the cover's colours. Made once per song, so nothing has to blur a whole screen live.
    static func wash(_ image: NSImage) -> NSImage? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = 260 / CGFloat(max(cg.width, cg.height, 1))
        let small = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let soft = small.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 30])
            .applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.35])
        guard let result = paints.brush.createCGImage(soft, from: small.extent) else { return nil }
        return NSImage(cgImage: result, size: small.extent.size)
    }
}

/// The cover's colours, with a record turning on top if you like.
struct MusicBackdrop: View {
    @ObservedObject var media: MediaController
    let kind: LockBackground
    /// To the side of the player, or in the middle when there's no player.
    var beside = true
    /// Stops turning when windows cover it (only tell the truth about that on the desktop, not the lock screen).
    var restsWhenHidden = false
    var progress = 0.4
    var size = 1.0
    @State private var wash: NSImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(white: 0.06)
                if let wash {
                    Color.clear.overlay { Image(nsImage: wash).resizable().interpolation(.high).aspectRatio(contentMode: .fill) }
                        .clipped()
                        .id(ObjectIdentifier(wash))
                        .transition(.opacity)
                }
                Color.black.opacity(kind == .vinyl ? 0.5 : 0.34)
                RadialGradient(colors: [.clear, .black.opacity(0.5)], center: .center, startRadius: geo.size.height * 0.3, endRadius: geo.size.width * 0.72)
                if kind == .vinyl {
                    Turntable(image: media.artwork, playing: media.isPlaying, diameter: min(geo.size.height * 0.66, geo.size.width * 0.46) * size,
                              restsWhenHidden: restsWhenHidden, progress: progress)
                        .position(x: geo.size.width * (beside ? 0.27 : 0.5), y: geo.size.height * (beside ? 0.47 : 0.5))
                }
            }
        }
        .animation(.easeInOut(duration: 0.8), value: wash.map { ObjectIdentifier($0) })
        .task(id: media.artwork.map { ObjectIdentifier($0) }) {
            guard let image = media.artwork else { return wash = nil }
            let made = await Task.detached(priority: .userInitiated) { BackdropArt.wash(image) }.value
            if !Task.isCancelled { wash = made }
        }
    }
}

/// The lock screen's background, with a clock of its own because it covers the system's.
struct LockBackdropView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs = Preferences.shared
    let kind: LockBackground

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                if kind == .vinyl { RecordSceneView(model: model, beside: true) } else { MusicBackdrop(media: model.media, kind: kind) }
                let isRoom = kind == .vinyl && prefs.recordScene != .turntable
                if isRoom { LinearGradient(colors: [.black.opacity(0.38), .clear], startPoint: .top, endPoint: .center) }
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 0) {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.system(size: geo.size.height * 0.02, weight: .semibold)).opacity(0.85)
                        Text(context.date.clock)
                            .font(.system(size: geo.size.height * 0.078, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    .foregroundStyle(.white)
                }
                .padding(.top, geo.size.height * 0.045)
                // In a room the picture hangs in the middle, so the clock moves to the free wall.
                .offset(x: isRoom ? -geo.size.width * 0.22 : 0)
            }
        }
        // Clears towards the bottom, where macOS keeps the password field.
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.785),
                                     .init(color: .black.opacity(0.3), location: 0.86), .init(color: .black.opacity(0.2), location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }
}

struct LockBackdropWindow: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var stage: LockStage
    /// Kept while the window fades away.
    @State private var last: LockBackground = .vinyl

    var body: some View {
        LockBackdropView(model: model, kind: stage.backdrop == .wallpaper ? last : stage.backdrop)
            .onAppear { if stage.backdrop != .wallpaper { last = stage.backdrop } }
            .onChange(of: stage.backdrop) { _, now in if now != .wallpaper { last = now } }
    }
}

struct DesktopBackdrop: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var prefs: Preferences

    init(model: IslandModel) {
        self.model = model
        prefs = model.prefs
    }

    var body: some View {
        if prefs.lockBackground == .vinyl { RecordSceneView(model: model, onDesktop: true) } else { MusicBackdrop(media: model.media, kind: prefs.lockBackground, beside: false, restsWhenHidden: true) }
    }
}

// MARK: - The record

/// A record on a turntable: the cover is its label, and the arm lifts off when you pause.
struct Turntable: View {
    let image: NSImage?
    let playing: Bool
    let diameter: CGFloat
    var restsWhenHidden = false
    /// How far into the song it is, from 0 to 1.
    var progress = 0.4

    var body: some View {
        ZStack {
            RecordView(image: image, playing: playing && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, restsWhenHidden: restsWhenHidden)
                .frame(width: diameter, height: diameter)
            arm
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private var arm: some View {
        let metal = LinearGradient(colors: [Color(white: 0.95), Color(white: 0.6), Color(white: 0.86)], startPoint: .leading, endPoint: .trailing)
        let length = diameter * 0.61, thick = max(diameter * 0.012, 1.5)
        // Drawn hanging straight down from its pivot, then swung over the record.
        return ZStack(alignment: .top) {
            ArmTube().stroke(metal, style: StrokeStyle(lineWidth: thick, lineCap: .round)).frame(width: diameter * 0.08, height: length)
            RoundedRectangle(cornerRadius: thick, style: .continuous).fill(metal)
                .frame(width: thick * 3, height: diameter * 0.06)
                .rotationEffect(.degrees(16))
                .offset(x: -diameter * 0.022, y: length - diameter * 0.045)
            RoundedRectangle(cornerRadius: thick * 0.8, style: .continuous).fill(LinearGradient(colors: [Color(white: 0.6), Color(white: 0.3)], startPoint: .leading, endPoint: .trailing))
                .frame(width: thick * 3.8, height: diameter * 0.05)
                .offset(y: -diameter * 0.075)
        }
        .frame(width: diameter * 0.08, height: length, alignment: .top)
        .rotationEffect(.degrees(playing ? 11 + 15 * min(max(progress, 0), 1) : -5), anchor: .top)
        .shadow(color: .black.opacity(0.5), radius: diameter * 0.012, x: diameter * 0.008, y: diameter * 0.014)
        .background(alignment: .top) {
            Circle().fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.14)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.75))
                .frame(width: diameter * 0.085, height: diameter * 0.085)
                .offset(y: -diameter * 0.0425)
        }
        .offset(x: diameter * 0.52, y: -diameter * 0.38 + length / 2)
        .animation(.spring(response: 0.9, dampingFraction: 0.82), value: playing)
        .animation(.linear(duration: 1), value: progress)
    }
}

private struct ArmTube: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.midX, y: r.minY))
            p.addCurve(to: CGPoint(x: r.midX - r.width * 0.25, y: r.maxY - r.height * 0.04), control1: CGPoint(x: r.midX + r.width * 0.05, y: r.height * 0.55), control2: CGPoint(x: r.midX + r.width * 0.3, y: r.height * 0.8))
        }
    }
}

/// The record itself. The window server turns the label on its own, so it costs the app nothing.
struct RecordView: NSViewRepresentable {
    /// Makes the grooves, which takes a moment the first time. (Not on the main queue.)
    static func warmUp() { Record.warmUp() }

    let image: NSImage?
    let playing: Bool
    let restsWhenHidden: Bool

    func makeNSView(context: Context) -> Record { Record(restsWhenHidden: restsWhenHidden) }

    func updateNSView(_ view: Record, context: Context) {
        view.show(image)
        view.isPlaying = playing
    }

    final class Record: NSView {
        private let shade = CALayer(), disc = CALayer(), sheen = CAGradientLayer(), ring = CAShapeLayer()
        private let label = CALayer(), hole = CALayer()
        private let restsWhenHidden: Bool
        private var shown: NSImage?
        private var isTurning = false
        private var watching: NSObjectProtocol?
        var isPlaying = false { didSet { if isPlaying != oldValue { turn() } } }

        init(restsWhenHidden: Bool) {
            self.restsWhenHidden = restsWhenHidden
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = false
            shade.shadowColor = NSColor.black.cgColor
            shade.shadowOpacity = 0.6
            disc.contents = Self.grooves
            // Light catching the grooves in two opposite wedges. It stays put while the record turns.
            sheen.type = .conic
            sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
            sheen.endPoint = CGPoint(x: 0.5, y: 0)
            let light = [0, 0.02, 0.17, 0.02, 0, 0, 0.02, 0.12, 0.02, 0, 0]
            sheen.colors = light.map { NSColor.white.withAlphaComponent($0).cgColor }
            sheen.locations = [0, 0.06, 0.12, 0.18, 0.26, 0.5, 0.56, 0.62, 0.68, 0.76, 1]
            ring.fillRule = .evenOdd
            sheen.mask = ring
            label.contentsGravity = .resizeAspectFill
            label.masksToBounds = true
            label.backgroundColor = NSColor(white: 0.2, alpha: 1).cgColor
            hole.backgroundColor = NSColor(white: 0.04, alpha: 1).cgColor
            for part in [shade, disc, sheen, label, hole] { layer?.addSublayer(part) }
            // It has to be there from the start for the animation to be paused and resumed.
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 5
            spin.repeatCount = .infinity
            spin.isRemovedOnCompletion = false
            spin.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            label.add(spin, forKey: "spin")
            label.speed = 0
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        deinit { if let watching { NotificationCenter.default.removeObserver(watching) } }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(_ image: NSImage?) {
            guard image !== shown || (image == nil && label.contents == nil) else { return }
            shown = image
            let fade = CATransition()
            fade.duration = 0.5
            label.add(fade, forKey: "contents")
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            label.contents = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            CATransaction.commit()
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let side = min(bounds.width, bounds.height), centre = CGPoint(x: bounds.midX, y: bounds.midY)
            func place(_ part: CALayer, _ size: CGFloat) {
                part.bounds = CGRect(x: 0, y: 0, width: size, height: size)
                part.position = centre
            }
            for part in [shade, disc, sheen] { place(part, side) }
            shade.shadowRadius = side * 0.05
            shade.shadowOffset = CGSize(width: 0, height: -side * 0.02)
            shade.shadowPath = CGPath(ellipseIn: shade.bounds, transform: nil)
            place(label, side * 0.38)
            label.cornerRadius = side * 0.19
            place(hole, side * 0.018)
            hole.cornerRadius = side * 0.009
            let path = CGMutablePath()
            path.addEllipse(in: sheen.bounds.insetBy(dx: side * 0.006, dy: side * 0.006))
            path.addEllipse(in: sheen.bounds.insetBy(dx: side * 0.3, dy: side * 0.3))
            ring.path = path
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            if restsWhenHidden, let window {
                watching = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    self?.turn()
                }
            }
            turn()
        }

        /// Stops where it is and carries on from there, like a real one.
        private func turn() {
            let hidden = restsWhenHidden && window?.occlusionState.contains(.visible) != true
            let go = isPlaying && window != nil && !hidden
            guard go != isTurning else { return }
            isTurning = go
            if go {
                let stopped = label.timeOffset
                label.speed = 1
                label.timeOffset = 0
                label.beginTime = 0
                label.beginTime = label.convertTime(CACurrentMediaTime(), from: nil) - stopped
            } else {
                let now = label.convertTime(CACurrentMediaTime(), from: nil)
                label.speed = 0
                label.timeOffset = now
            }
        }

        static func warmUp() { _ = grooves }

        /// Black vinyl with fine grooves, a smooth edge, and gaps between the tracks. Drawn once.
        private static let grooves: CGImage? = {
            let side = 1400
            guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let middle = CGFloat(side) / 2
            func circle(_ r: CGFloat) -> CGRect { CGRect(x: middle - r, y: middle - r, width: r * 2, height: r * 2) }
            c.setFillColor(CGColor(gray: 0.055, alpha: 1))
            c.fillEllipse(in: circle(middle - 1))
            c.setStrokeColor(CGColor(gray: 0.3, alpha: 1))
            c.setLineWidth(2)
            c.strokeEllipse(in: circle(middle - 3))
            let gaps: [CGFloat] = [0.55, 0.66, 0.74, 0.86]
            var r = middle * 0.43
            var step = 0
            while r < middle * 0.965 {
                let part = r / middle
                if !gaps.contains(where: { abs($0 - part) < 0.006 }) {
                    // Louder and quieter stretches, so it doesn't look like a printed pattern.
                    let tone = 0.095 + 0.035 * sin(Double(step) * 0.21) * sin(Double(step) * 0.047) + (step % 2 == 0 ? 0.03 : 0)
                    c.setStrokeColor(CGColor(gray: CGFloat(tone), alpha: 1))
                    c.setLineWidth(1.3)
                    c.strokeEllipse(in: circle(r))
                }
                r += 2.6
                step += 1
            }
            c.setStrokeColor(CGColor(gray: 0.16, alpha: 1))
            c.setLineWidth(2)
            c.strokeEllipse(in: circle(middle * 0.4))
            return c.makeImage()
        }()
    }
}
