import AppKit
import CoreImage
import SwiftUI

/// Where things are in the rendered rooms, as parts of the picture's width and height from the top left.
struct RoomPlan {
    typealias Quad = [CGPoint]
    let sleeve: Quad, picture: Quad?, label: Quad, wall: CGRect
    let stack: [Quad]
    static let arm = CGRect(x: 0.41, y: 0.60, width: 0.198, height: 0.21)
    static let angles = [0, 9, 18, 27, 31, 35, 39, 43, 47]
    static let middle = CGPoint(x: 0.5, y: 0.68)

    private static func q(_ v: [Double]) -> Quad { stride(from: 0, to: 8, by: 2).map { CGPoint(x: v[$0], y: v[$0 + 1]) } }
    static let room = RoomPlan(
        sleeve: q([0.10812, 0.48668, 0.2862, 0.4749, 0.29375, 0.74935, 0.11709, 0.76624]), picture: q([0.56309, 0.0322, 0.68401, 0.0322, 0.67856, 0.27365, 0.56122, 0.27365]),
        label: q([0.41966, 0.69417, 0.47697, 0.69417, 0.47602, 0.72872, 0.41635, 0.72872]), wall: CGRect(x: 0.09, y: 0.07, width: 0.43, height: 0.3),
        stack: [q([0.61249, 0.77721, 0.77892, 0.75827, 0.84946, 0.87738, 0.6622, 0.90172]), q([0.64818, 0.76399, 0.81917, 0.75834, 0.87246, 0.87998, 0.67862, 0.88727]),
                q([0.68468, 0.75178, 0.8589, 0.75925, 0.89387, 0.88165, 0.69591, 0.87202]), q([0.72291, 0.7446, 0.89986, 0.7651, 0.91589, 0.88758, 0.71527, 0.86125]),
                q([0.76215, 0.73837, 0.94052, 0.77174, 0.93666, 0.89238, 0.73589, 0.84983])])
}

/// Paints covers into the rendered room: each is bent to the paper it's printed on and takes on that paper's light.
enum RoomPainter {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static var plates: [String: CIImage] = [:]
    private static let lock = NSLock()

    static func file(_ name: String) -> URL? { Bundle.main.resourceURL?.appendingPathComponent("Scenes/\(name).webp") }
    static func plate(_ name: String) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        if let known = plates[name] { return known }
        guard let url = file(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return nil }
        if plates.count > 1 { plates = [:] }
        let made = CIImage(cgImage: image)
        plates[name] = made
        return made
    }

    static func paint(_ name: String, cover: CGImage?, recent: [CGImage], photo: CGImage?) -> CGImage? {
        guard let plate = plate(name) else { return nil }
        let size = plate.extent.size, plan = RoomPlan.room, gain = name == "night" ? 1.32 : 1.3
        func bend(_ image: CGImage, _ quad: RoomPlan.Quad) -> CIImage {
            let shape = quad.map { CIVector(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
            var from = CIImage(cgImage: image)
            // The middle of a wide or tall picture, to the paper's own proportions.
            let want: CGFloat = quad == (plan.picture ?? []) ? 0.79 : 1.0, w = from.extent.width, h = from.extent.height
            from = from.cropped(to: w / h > want ? CGRect(x: (w - h * want) / 2, y: 0, width: h * want, height: h) : CGRect(x: 0, y: (h - w / want) / 2, width: w, height: w / want))
            return from.applyingFilter("CIPerspectiveTransform", parameters: ["inputTopLeft": shape[0], "inputTopRight": shape[1], "inputBottomRight": shape[2], "inputBottomLeft": shape[3]])
        }
        var art = CIImage.empty()
        let spare: [CGImage] = blanks
        for (i, quad) in plan.stack.enumerated() {
            // The newest lies on top; plain sleeves fill in until there have been five songs.
            let index = plan.stack.count - 1 - i
            art = bend(index < recent.count ? recent[index] : spare[i % spare.count], quad).composited(over: art)
        }
        if let cover { art = bend(cover, plan.sleeve).composited(over: art) }
        if name != "cut", let picture = plan.picture, let image = photo ?? print { art = bend(image, picture).composited(over: art) }
        art = art.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0)])
        let painted = art.applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": plate]).composited(over: plate)
        return context.createCGImage(painted, from: plate.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// The label turns by itself, so it gets the room's light as one even tint.
    static func label(_ cover: CGImage, _ name: String) -> CGImage? {
        let side = 256, tint: [CGFloat] = name == "night" ? [0.74, 0.62, 0.56] : [0.93, 0.91, 0.88]
        guard let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: side, height: side), w = CGFloat(cover.width), h = CGFloat(cover.height), k = CGFloat(side) / min(w, h)
        c.addEllipse(in: all.insetBy(dx: 1, dy: 1)); c.clip()
        c.interpolationQuality = .high
        c.draw(cover, in: CGRect(x: (CGFloat(side) - w * k) / 2, y: (CGFloat(side) - h * k) / 2, width: w * k, height: h * k))
        c.setBlendMode(.multiply)
        c.setFillColor(CGColor(red: tint[0], green: tint[1], blue: tint[2], alpha: 1)); c.fill(all)
        c.setBlendMode(.normal)
        c.setFillColor(CGColor(gray: 0.12, alpha: 1)); c.fillEllipse(in: all.insetBy(dx: 119, dy: 119))
        c.setFillColor(CGColor(gray: 0.72, alpha: 1)); c.fillEllipse(in: all.insetBy(dx: 122, dy: 122))
        return c.makeImage()
    }

    private static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(c)
        return c.makeImage()
    }

    private static let blanks: [CGImage] = [(0.80, 0.35, 0.24), (0.88, 0.72, 0.42), (0.30, 0.45, 0.44), (0.90, 0.85, 0.76), (0.22, 0.27, 0.38)].enumerated().compactMap { i, color in
        draw(300, 300) { c in
            c.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
            c.setFillColor(CGColor(gray: i == 3 ? 0.2 : 1, alpha: 0.82)); c.fillEllipse(in: CGRect(x: 60 + i * 16, y: 86, width: 120, height: 120))
            c.setFillColor(CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1)); c.fillEllipse(in: CGRect(x: 104 + i * 16, y: 130, width: 32, height: 32))
        }
    }

    /// What hangs in the frame until you choose a photo of your own.
    private static let print: CGImage? = draw(400, 506) { c in
        func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) { c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1)) }
        fill(0.95, 0.91, 0.83); c.fill(CGRect(x: 0, y: 0, width: 400, height: 506))
        fill(0.89, 0.47, 0.30); c.fillEllipse(in: CGRect(x: 120, y: 250, width: 170, height: 170))
        fill(0.20, 0.36, 0.40); c.move(to: CGPoint(x: 0, y: 170)); c.addCurve(to: CGPoint(x: 400, y: 200), control1: CGPoint(x: 120, y: 340), control2: CGPoint(x: 260, y: 90)); c.addLine(to: CGPoint(x: 400, y: 0)); c.addLine(to: .zero); c.fillPath()
        fill(0.87, 0.69, 0.42); c.move(to: CGPoint(x: 0, y: 90)); c.addCurve(to: CGPoint(x: 400, y: 80), control1: CGPoint(x: 150, y: 10), control2: CGPoint(x: 270, y: 190)); c.addLine(to: CGPoint(x: 400, y: 0)); c.addLine(to: .zero); c.fillPath()
    }
}

/// A room with your record on. Everything that moves is handed to the window server.
struct RecordRoom: NSViewRepresentable {
    let scene: String
    let cover: NSImage?
    let recent: [NSImage]
    let photo: String
    let playing: Bool
    let progress: Double
    let zoom: CGFloat
    var fits = false
    var restsWhenHidden = false

    func makeNSView(context: Context) -> Room { Room(rests: restsWhenHidden) }
    func updateNSView(_ view: Room, context: Context) { view.show(scene: scene, cover: cover, recent: recent, photo: photo, playing: playing, progress: progress, zoom: zoom, fits: fits) }

    /// The picture's place in a view of this size, from the top left.
    static func place(_ size: CGSize, zoom: CGFloat, fits: Bool) -> CGRect {
        let scale = fits ? min(size.width / 1600, size.height / 1000) * zoom : max(size.width / 1600, size.height / 1000) * zoom, w = 1600 * scale, h = 1000 * scale
        if fits { return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h) }
        let m = RoomPlan.middle, x = size.width / 2 - w * m.x, y = size.height * (zoom > 1.1 ? 0.58 : m.y) - h * m.y
        return CGRect(x: min(max(x, size.width - w), 0), y: min(max(y, size.height - h), 0), width: w, height: h)
    }

    final class Room: NSView {
        private let plate = CALayer(), arm = CALayer(), labelBox = CATransformLayer(), label = CALayer()
        private let rests: Bool
        private var scene = "", key = "", zoom: CGFloat = 1, fits = false, wantsTurn = false, isTurning = false, step = 0, watching: NSObjectProtocol?, mover: Timer?
        private var arms: [Int: CGImage] = [:]
        private static let queue = DispatchQueue(label: "notchisland.room", qos: .userInitiated)

        init(rests: Bool) {
            self.rests = rests
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            plate.contentsGravity = .resize
            arm.contentsGravity = .resize
            label.contentsGravity = .resize
            for part in [plate, arm, labelBox] { layer?.addSublayer(part) }
            labelBox.addSublayer(label)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            (spin.fromValue, spin.toValue, spin.duration, spin.repeatCount, spin.isRemovedOnCompletion) = (0, -2 * Double.pi, 5, .infinity, false)
            label.add(spin, forKey: "spin")
            label.speed = 0
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        deinit { if let watching { NotificationCenter.default.removeObserver(watching) }; mover?.invalidate() }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func show(scene: String, cover: NSImage?, recent: [NSImage], photo: String, playing: Bool, progress: Double, zoom: CGFloat, fits: Bool) {
            if scene != self.scene {
                self.scene = scene
                (arms, step) = ([:], 0)
                loadArm(0)
            }
            if zoom != self.zoom || fits != self.fits { (self.zoom, self.fits) = (zoom, fits); needsLayout = true }
            let now = "\(scene)|\(cover.map { "\(ObjectIdentifier($0))" } ?? "")|\(recent.map { "\(ObjectIdentifier($0))" })|\(photo)"
            if now != key {
                key = now
                let art = cover?.cgImage(forProposedRect: nil, context: nil, hints: nil), old = recent.compactMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }
                Self.queue.async { [weak self] in
                    let mine = photo.isEmpty ? nil : CGImageSourceCreateWithURL(URL(fileURLWithPath: photo) as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary) }
                    let picture = RoomPainter.paint(scene, cover: art, recent: old, photo: mine), sticker = art.flatMap { RoomPainter.label($0, scene) }
                    DispatchQueue.main.async {
                        guard let self, self.key == now else { return }
                        self.fade(self.plate, to: picture)
                        self.fade(self.label, to: sticker)
                    }
                }
            }
            wantsTurn = playing
            turn()
            // Parked, or on the groove that fits how far the song has got.
            moveArm(to: playing ? 3 + Int((min(max(progress, 0), 0.999) * 6).rounded(.down)) : 0)
        }

        private func fade(_ part: CALayer, to image: CGImage?) {
            if part.contents != nil { let t = CATransition(); t.duration = 0.7; part.add(t, forKey: "fade") }
            CATransaction.begin(); CATransaction.setDisableActions(true); part.contents = image; CATransaction.commit()
        }

        private func loadArm(_ index: Int, then done: (() -> Void)? = nil) {
            if arms[index] != nil { done?(); return }
            let name = scene
            Self.queue.async { [weak self] in
                guard let url = RoomPainter.file("\(name)-arm\(RoomPlan.angles[index])"), let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else { return }
                DispatchQueue.main.async {
                    guard let self, self.scene == name else { return }
                    self.arms[index] = image
                    if index == self.step { self.fade(self.arm, to: image) }
                    done?()
                }
            }
        }

        /// One position after another, each melting into the next.
        private func moveArm(to target: Int) {
            guard target != step, mover == nil else { return }
            for i in min(step, target)...max(step, target) { loadArm(i) }
            let t = Timer(timeInterval: 0.13, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                let next = self.step + (target > self.step ? 1 : -1)
                guard self.step != target, let image = self.arms[next] else { if self.step == target { timer.invalidate(); self.mover = nil }; return }
                self.step = next
                let fade = CATransition(); fade.duration = 0.16; self.arm.add(fade, forKey: "fade")
                CATransaction.begin(); CATransaction.setDisableActions(true); self.arm.contents = image; CATransaction.commit()
            }
            RunLoop.main.add(t, forMode: .common)
            mover = t
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let r = RecordRoom.place(bounds.size, zoom: zoom, fits: fits), h = bounds.height
            func rect(_ p: CGRect) -> CGRect { CGRect(x: r.minX + p.minX * r.width, y: h - (r.minY + p.maxY * r.height), width: p.width * r.width, height: p.height * r.height) }
            plate.frame = rect(CGRect(x: 0, y: 0, width: 1, height: 1))
            arm.frame = rect(RoomPlan.arm)
            let side: CGFloat = 128
            label.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            label.position = CGPoint(x: side / 2, y: side / 2)
            labelBox.anchorPoint = .zero
            labelBox.position = .zero
            labelBox.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            let quad = RoomPlan.room.label.map { CGPoint(x: r.minX + $0.x * r.width, y: h - (r.minY + $0.y * r.height)) }
            labelBox.transform = Self.bend(side, to: [quad[3], quad[2], quad[1], quad[0]])
        }

        /// The transform that lays a square (bottom left, bottom right, top right, top left) onto four points.
        private static func bend(_ s: CGFloat, to q: [CGPoint]) -> CATransform3D {
            let dx1 = q[1].x - q[2].x, dx2 = q[3].x - q[2].x, dx3 = q[0].x - q[1].x + q[2].x - q[3].x, dy1 = q[1].y - q[2].y, dy2 = q[3].y - q[2].y, dy3 = q[0].y - q[1].y + q[2].y - q[3].y
            let d = dx1 * dy2 - dx2 * dy1, g = (dx3 * dy2 - dx2 * dy3) / d, i = (dx1 * dy3 - dx3 * dy1) / d
            var t = CATransform3DIdentity
            t.m11 = (q[1].x - q[0].x + g * q[1].x) / s; t.m21 = (q[3].x - q[0].x + i * q[3].x) / s; t.m41 = q[0].x
            t.m12 = (q[1].y - q[0].y + g * q[1].y) / s; t.m22 = (q[3].y - q[0].y + i * q[3].y) / s; t.m42 = q[0].y
            t.m14 = g / s; t.m24 = i / s
            return t
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            if rests, let window { watching = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in self?.turn() } }
            turn()
        }

        private func turn() {
            let hidden = rests && window?.occlusionState.contains(.visible) != true, go = wantsTurn && window != nil && !hidden && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            guard go != isTurning else { return }
            isTurning = go
            if go {
                let stopped = label.timeOffset
                (label.speed, label.timeOffset, label.beginTime) = (1, 0, 0)
                label.beginTime = label.convertTime(CACurrentMediaTime(), from: nil) - stopped
            } else {
                let now = label.convertTime(CACurrentMediaTime(), from: nil)
                (label.speed, label.timeOffset) = (0, now)
            }
        }
    }
}

/// The chosen scene with its words, for the desktop, the lock screen and previews.
struct RecordSceneView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController
    @ObservedObject var lyrics: LyricsService
    @ObservedObject var prefs: Preferences
    /// On the desktop it may be see-through, smaller, and named; elsewhere it fills its space.
    var onDesktop = false
    var beside = false
    var scene: RecordScene?

    init(model: IslandModel, onDesktop: Bool = false, beside: Bool = false, scene: RecordScene? = nil) {
        self.model = model
        (self.onDesktop, self.beside, self.scene) = (onDesktop, beside, scene)
        media = model.media
        lyrics = model.lyrics
        prefs = model.prefs
    }

    var body: some View {
        let scene = self.scene ?? prefs.recordScene, clear = onDesktop && prefs.sceneSeeThrough, words = self.scene == nil ? prefs.lyricsInScene : .off
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: media.isPlaying ? 5 : 3600)) { time in
                let progress = media.current.map { $0.duration > 0 ? media.position(at: time.date) / $0.duration : 0 } ?? 0
                ZStack {
                    Color.clear
                    if scene == .turntable {
                        if clear {
                            Turntable(image: media.artwork, playing: media.isPlaying, diameter: min(geo.size.width, geo.size.height) * 0.86 * prefs.sceneSize, restsWhenHidden: true, progress: progress)
                        } else {
                            MusicBackdrop(media: media, kind: .vinyl, beside: beside, restsWhenHidden: onDesktop, progress: progress, size: onDesktop ? prefs.sceneSize / 0.7 : 1)
                        }
                    } else {
                        let zoom = clear ? 1.5 * prefs.sceneSize : prefs.sceneFraming.zoom
                        RecordRoom(scene: clear ? "cut" : scene.rawValue, cover: media.artwork, recent: media.recentCovers, photo: prefs.scenePhoto, playing: media.isPlaying, progress: progress, zoom: self.scene == nil ? zoom : 1, fits: clear, restsWhenHidden: onDesktop)
                    }
                    if words != .off, !(beside && scene == .turntable), case .synced(let lines) = lyrics.state { SceneWords(media: media, lines: lines, style: words, scene: scene, lower: beside, size: geo.size, zoom: scene == .turntable ? 1 : (clear ? 1.5 * prefs.sceneSize : prefs.sceneFraming.zoom), fits: clear) }
                    if onDesktop, prefs.sceneTitle, scene != .turntable, !clear, let track = media.current {
                        // On the wall behind the turntable, in the same paint as the words.
                        let r = RecordRoom.place(geo.size, zoom: prefs.sceneFraming.zoom, fits: false), night = scene == .night
                        VStack(spacing: r.height * 0.002) { Text(track.title).font(.system(size: r.width * 0.0145, weight: .semibold, design: .serif)); Text(track.artist).font(.system(size: r.width * 0.0105, weight: .medium, design: .serif)).opacity(0.75) }
                            .foregroundStyle(night ? Color(red: 0.96, green: 0.86, blue: 0.72).opacity(0.62) : Color(red: 0.26, green: 0.17, blue: 0.12).opacity(0.72)).blendMode(night ? .plusLighter : .multiply)
                            .lineLimit(1).frame(width: r.width * 0.3).position(x: r.minX + r.width * 0.455, y: r.minY + r.height * 0.45)
                    } else if onDesktop, prefs.sceneTitle, words != .subtitles, let track = media.current {
                        VStack(spacing: 2) { Text(track.title).font(.system(size: 17, weight: .semibold)); Text(track.artist).font(.system(size: 13, weight: .medium)).opacity(0.7) }
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 5, y: 1).lineLimit(1).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, max(geo.size.height * 0.11, 96))
                    }
                }
            }
        }
        .task(id: "\(media.current.map { $0.title + $0.artist } ?? "")\(words)") {
            guard words != .off, !prefs.incognito, let track = media.current else { return }
            lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        }
    }
}

/// The line being sung, as part of the scene.
private struct SceneWords: View {
    @ObservedObject var media: MediaController
    let lines: [LyricLine]
    let style: SceneLyrics, scene: RecordScene
    /// Under the lock screen's clock.
    let lower: Bool
    let size: CGSize
    let zoom: CGFloat
    let fits: Bool

    var body: some View {
        TimelineView(.explicit(LyricsPanel.lineChanges(lines, media: media))) { time in
            let index = LyricsPanel.index(in: lines, at: media.position(at: time.date) + LyricsPanel.lead - DeskStore.shared.s.lyricsShift)
            let line = index >= 0 && index < lines.count ? lines[index].text : "", next = index + 1 < lines.count ? lines[index + 1].text : ""
            let r = scene == .turntable ? CGRect(origin: .zero, size: size) : RecordRoom.place(size, zoom: zoom, fits: fits)
            ZStack {
                switch style {
                case .wall where scene != .turntable && !fits:
                    let all = RoomPlan.room.wall, w = lower ? CGRect(x: all.minX, y: 0.19, width: all.width, height: 0.22) : all, night = scene == .night
                    Text(line.isEmpty ? "♪" : line).font(.system(size: r.width * 0.036, weight: .semibold, design: .serif)).multilineTextAlignment(.leading).lineLimit(3).minimumScaleFactor(0.5)
                        // Paint takes the wall's light and shade.
                        .foregroundStyle(night ? Color(red: 0.96, green: 0.86, blue: 0.72).opacity(0.74) : Color(red: 0.26, green: 0.17, blue: 0.12).opacity(0.78)).blendMode(night ? .plusLighter : .multiply)
                        .frame(width: r.width * w.width, height: r.height * w.height, alignment: .leading).position(x: r.minX + r.width * w.midX, y: r.minY + r.height * w.midY)
                case .sleeve where scene != .turntable:
                    let q = RoomPlan.room.sleeve, wide = r.width * (q[2].x - q[3].x)
                    Text(line.isEmpty ? "♪" : line).font(.system(size: wide * 0.1, weight: .semibold, design: .serif)).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.5).foregroundStyle(Color(white: 0.12))
                        .padding(wide * 0.07).frame(width: wide * 0.97, height: wide * 0.5)
                        .background { Rectangle().fill(Color(white: scene == .night ? 0.72 : 0.95).opacity(0.8)).shadow(color: .black.opacity(0.25), radius: wide * 0.01, y: wide * 0.005) }
                        .rotationEffect(.degrees(-3)).position(x: r.minX + r.width * (q[2].x + q[3].x) / 2, y: r.minY + r.height * (q[2].y + q[3].y) / 2 - wide * 0.3)
                default:
                    VStack(spacing: size.height * 0.008) { Text(line.isEmpty ? "♪" : line).font(.system(size: size.height * 0.032, weight: .semibold)); Text(next).font(.system(size: size.height * 0.02, weight: .medium)).opacity(0.55) }
                        .foregroundStyle(.white).shadow(color: .black, radius: 1).shadow(color: .black.opacity(0.7), radius: 7, y: 2).multilineTextAlignment(.center).lineLimit(2)
                        .frame(maxWidth: size.width * 0.7).frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, max(size.height * 0.115, 90))
                }
            }
            .id(index).transition(.opacity).animation(.easeInOut(duration: 0.45), value: index)
        }
        .frame(width: size.width, height: size.height).allowsHitTesting(false)
    }
}
