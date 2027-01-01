import AppKit
import CoreImage
import SwiftUI

/// Where things are in a rendered room, as parts of the picture's width and height from the top left.
struct RoomPlan: Decodable {
    typealias Quad = [CGPoint]
    let sleeve: Quad, picture: Quad?, label: Quad, record: Quad, turntable: Quad
    let stack: [Quad]
    /// The part of the picture the arm moves in, and its steps: parked, lifted, across, lowered, then into the record.
    let arm: CGRect, frames: Int, landed: Int, lifted: Int
    /// Free wall for lyrics and the song's name, and what stays in the middle when the picture is cropped.
    let wall: CGRect, title: CGPoint, middle: CGPoint
    let lamp: CGPoint?
    /// The tint of the label's paper in this light.
    let paper: [CGFloat]

    static let all: [String: RoomPlan] = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Scenes/plan.json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: RoomPlan].self, from: data)) ?? [:]
    }()
    static func of(_ scene: String) -> RoomPlan { all[scene] ?? all["day"] ?? empty }
    private static let empty: RoomPlan = {
        let q = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        return RoomPlan(sleeve: q, picture: nil, label: q, record: q, turntable: q, stack: [], arm: .zero, frames: 1, landed: 0, lifted: 0, wall: .zero, title: .zero, middle: CGPoint(x: 0.5, y: 0.7), lamp: nil, paper: [1, 1, 1])
    }()
}

/// Paints covers into the rendered room: each is bent to the paper it's printed on, takes on that paper's light, and
/// hides behind whatever stands in front of it.
enum RoomPainter {
    static let paints = PaintBox()
    private static var plates: [String: CIImage] = [:], masks: [String: CIImage] = [:]
    private static let lock = NSLock()

    static func file(_ name: String) -> URL? { Bundle.main.resourceURL?.appendingPathComponent("Scenes/\(name).webp") }
    static func image(_ name: String, cached: Bool = true) -> CGImage? {
        guard let url = file(name), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: cached] as CFDictionary)
    }

    /// The last rooms used stay in memory (one, or two while it changes); everything else is read again.
    static func plate(_ name: String) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        if let known = plates[name] { return known }
        guard let image = image(name) else { return nil }
        if plates.count > 2 { plates = [:] }
        let made = CIImage(cgImage: image)
        plates[name] = made
        return made
    }
    /// Only the part around the paper: a whole one takes 21 MB, and there are seven in a room.
    private static func mask(_ name: String, _ quad: RoomPlan.Quad) -> CIImage? {
        lock.lock(); defer { lock.unlock() }
        if let known = masks[name] { return known }
        guard let whole = image("mask-\(name)", cached: false) else { return nil }
        let w = CGFloat(whole.width), h = CGFloat(whole.height), xs = quad.map { $0.x * w }, ys = quad.map { (1 - $0.y) * h }
        guard let left = xs.min(), let right = xs.max(), let low = ys.min(), let high = ys.max() else { return nil }
        let part = CGRect(x: left, y: low, width: right - left, height: high - low).insetBy(dx: -24, dy: -24).integral
        guard let cut = draw(Int(part.width), Int(part.height), { $0.draw(whole, in: CGRect(x: -part.minX, y: -part.minY, width: w, height: h)) }) else { return nil }
        let made = CIImage(cgImage: cut).transformed(by: CGAffineTransform(translationX: part.minX, y: part.minY))
        masks[name] = made
        return made
    }
    /// Nothing is on screen any more: give the pictures back.
    static func forget() {
        lock.lock(); plates = [:]; masks = [:]; lock.unlock()
        AppDelegate.giveMemoryBack()
    }

    struct Job {
        var scene = "day", cover: CGImage?, recent: [CGImage] = [], photo: CGImage?, worn = true
    }

    /// The room with its covers. `shade` is the same room with the sun off the wall, for the shadows that move.
    static func paint(_ job: Job, shade: Bool = false) -> CGImage? {
        guard let plate = plate(job.scene + (shade ? "-shade" : "")) else { return nil }
        let size = plate.extent.size, plan = RoomPlan.of(job.scene), top = job.scene == "over" ? "over-" : ""
        var art = plate
        func lay(_ image: CGImage, _ quad: RoomPlan.Quad, _ name: String, turned: Int, want: CGFloat = 1, worn: Bool) {
            guard let mask = mask(top + name, quad) else { return }
            var from = CIImage(cgImage: image)
            // The middle of a wide or tall picture, to the paper's own proportions.
            let w = from.extent.width, h = from.extent.height
            from = from.cropped(to: w / h > want ? CGRect(x: (w - h * want) / 2, y: 0, width: h * want, height: h) : CGRect(x: 0, y: (h - w / want) / 2, width: w, height: w / want))
            if worn { from = wear(from, turned: turned) }
            // A little larger than the paper, so its very edge is covered too; the mask cuts it exactly.
            let mid = CGPoint(x: quad.map(\.x).reduce(0, +) / 4, y: quad.map(\.y).reduce(0, +) / 4)
            let shape = quad.map { CIVector(x: (mid.x + ($0.x - mid.x) * 1.006) * size.width, y: (1 - (mid.y + ($0.y - mid.y) * 1.006)) * size.height) }
            let bent = from.applyingFilter("CIPerspectiveTransform", parameters: ["inputTopLeft": shape[0], "inputTopRight": shape[1], "inputBottomRight": shape[2], "inputBottomLeft": shape[3]])
            let gain: CGFloat = 1.16
            let printed = bent.applyingFilter("CIColorMatrix", parameters: ["inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0), "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0)])
                .applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": plate])
            art = printed.composited(over: art).applyingFilter("CIBlendWithMask", parameters: ["inputBackgroundImage": art, "inputMaskImage": mask])
        }
        for (i, quad) in plan.stack.enumerated() {
            // The newest lies on top; plain sleeves fill in until there have been five songs.
            let index = plan.stack.count - 1 - i
            if let picture = index < job.recent.count ? job.recent[index] : blanks[i % max(blanks.count, 1)] { lay(picture, quad, "stack\(i)", turned: i + 1, worn: job.worn) }
        }
        lay(job.cover ?? empty, plan.sleeve, "sleeve", turned: 0, worn: job.worn)
        if let picture = plan.picture, let image = job.photo ?? print { lay(image, picture, "picture", turned: 0, want: 0.835, worn: false) }
        guard var made = paints.brush.createCGImage(art.cropped(to: plate.extent), from: plate.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
        if shade, let holed = hole(made, plan.arm) { made = holed }
        return made
    }

    /// The arm's part of the picture is drawn separately, so the shade leaves it out.
    private static func hole(_ image: CGImage, _ part: CGRect) -> CGImage? {
        draw(image.width, image.height) { c in
            let w = CGFloat(image.width), h = CGFloat(image.height)
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            c.setBlendMode(.clear)
            c.fill(CGRect(x: part.minX * w, y: (1 - part.maxY) * h, width: part.width * w, height: part.height * h))
        }
    }

    // MARK: Paper

    private static let ring = image("wear").map { CIImage(cgImage: $0) }, fibre = image("shade").map { CIImage(cgImage: $0) }

    /// Printed on card that has been in and out of a shelf: fibre in the ink, soft corners, the ring of its record.
    static func wear(_ cover: CIImage, turned: Int) -> CIImage {
        guard let ring, let fibre else { return cover }
        func fit(_ sheet: CIImage) -> CIImage {
            let e = cover.extent, s = sheet.extent.width
            // Each sleeve has had its own life.
            return sheet.transformed(by: CGAffineTransform(translationX: -s / 2, y: -s / 2).concatenating(CGAffineTransform(rotationAngle: .pi / 2 * CGFloat(turned % 4))).concatenating(CGAffineTransform(scaleX: e.width / s, y: e.height / s)).concatenating(CGAffineTransform(translationX: e.midX, y: e.midY)))
        }
        let inked = cover.applyingFilter("CIMultiplyCompositing", parameters: ["inputBackgroundImage": fit(fibre)])
        return fit(ring).composited(over: inked).cropped(to: cover.extent)
    }

    /// A cover on its own, in the room's light, for its way to the pile.
    static func card(_ job: Job) -> CGImage? {
        guard let cover = job.cover else { return nil }
        // (The stand is partly in the shade, so the sleeve doesn't light up as it leaves.)
        let side = 640, dim: CGFloat = job.scene == "day" ? 0.86 : 1, p = RoomPlan.of(job.scene).paper.map { $0 * dim }
        return draw(side, side) { c in
            fill(c, cover, side)
            c.setBlendMode(.multiply)
            c.setFillColor(CGColor(red: p[0], green: p[1], blue: p[2], alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    /// The label turns by itself, so it gets the room's light as one even tint.
    static func label(_ cover: CGImage, _ scene: String) -> CGImage? {
        let side = 384, p = RoomPlan.of(scene).paper
        return draw(side, side) { c in
            let all = CGRect(x: 0, y: 0, width: side, height: side)
            c.addEllipse(in: all.insetBy(dx: 1, dy: 1)); c.clip()
            fill(c, cover, side)
            // A pressed ring and a slightly darker rim, as on a real one.
            c.setStrokeColor(CGColor(gray: 0, alpha: 0.16)); c.setLineWidth(3); c.strokeEllipse(in: all.insetBy(dx: 118, dy: 118))
            c.setStrokeColor(CGColor(gray: 1, alpha: 0.12)); c.setLineWidth(2); c.strokeEllipse(in: all.insetBy(dx: 120.5, dy: 120.5))
            c.setStrokeColor(CGColor(gray: 0, alpha: 0.22)); c.setLineWidth(5); c.strokeEllipse(in: all.insetBy(dx: 2, dy: 2))
            c.setBlendMode(.multiply)
            c.setFillColor(CGColor(red: p[0], green: p[1], blue: p[2], alpha: 1)); c.fill(all)
            c.setBlendMode(.normal)
            c.setFillColor(CGColor(gray: 0.05, alpha: 0.75)); c.fillEllipse(in: all.insetBy(dx: 177, dy: 177))
            c.setFillColor(CGColor(red: 0.8 * p[0], green: 0.8 * p[1], blue: 0.82 * p[2], alpha: 1)); c.fillEllipse(in: all.insetBy(dx: 181, dy: 181))
            c.setFillColor(CGColor(gray: 1, alpha: 0.55)); c.fillEllipse(in: CGRect(x: 187, y: 193, width: 6, height: 6))
        }
    }

    private static func fill(_ c: CGContext, _ image: CGImage, _ side: Int) {
        let w = CGFloat(image.width), h = CGFloat(image.height), k = CGFloat(side) / min(w, h)
        c.interpolationQuality = .high
        c.draw(image, in: CGRect(x: (CGFloat(side) - w * k) / 2, y: (CGFloat(side) - h * k) / 2, width: w * k, height: h * k))
    }

    static func draw(_ w: Int, _ h: Int, _ body: (CGContext) -> Void) -> CGImage? {
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        body(c)
        return c.makeImage()
    }

    /// A sleeve with nothing printed on it yet.
    private static let empty: CGImage = draw(64, 64) { c in c.setFillColor(CGColor(red: 0.86, green: 0.82, blue: 0.74, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 64, height: 64)) }!

    private static let blanks: [CGImage?] = [(0.72, 0.30, 0.20), (0.85, 0.68, 0.38), (0.24, 0.38, 0.38), (0.88, 0.83, 0.73), (0.17, 0.21, 0.31)].enumerated().map { i, color in
        draw(480, 480) { c in
            let ink = CGColor(red: color.0, green: color.1, blue: color.2, alpha: 1), light = CGColor(gray: i == 3 ? 0.18 : 0.96, alpha: 0.86)
            c.setFillColor(ink); c.fill(CGRect(x: 0, y: 0, width: 480, height: 480))
            c.setFillColor(light); c.setStrokeColor(light); c.setLineWidth(5)
            switch i {
            case 0: for k in 0..<9 { c.strokeEllipse(in: CGRect(x: 240, y: 240, width: 0, height: 0).insetBy(dx: CGFloat(-30 - k * 20), dy: CGFloat(-30 - k * 20))) }
            case 1: for k in 0..<7 { c.fill(CGRect(x: 60, y: 70 + k * 52, width: 360 - k * 40, height: 22)) }
            case 2: c.fillEllipse(in: CGRect(x: 90, y: 150, width: 210, height: 210)); c.setFillColor(CGColor(red: 0.86, green: 0.50, blue: 0.30, alpha: 0.9)); c.fillEllipse(in: CGRect(x: 210, y: 90, width: 180, height: 180))
            case 3: for k in 0..<5 { c.fill(CGRect(x: 60 + k * 78, y: 90, width: 34, height: 90 + (k * 97) % 210)) }
            default: c.move(to: CGPoint(x: 0, y: 150)); c.addCurve(to: CGPoint(x: 480, y: 190), control1: CGPoint(x: 150, y: 360), control2: CGPoint(x: 310, y: 40)); c.setLineWidth(16); c.strokePath(); c.fillEllipse(in: CGRect(x: 300, y: 300, width: 90, height: 90))
            }
        }
    }

    /// What hangs in the frame until you choose a photo of your own.
    private static let print: CGImage? = draw(668, 800) { c in
        func ink(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) { c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: a)) }
        ink(0.93, 0.88, 0.78); c.fill(CGRect(x: 0, y: 0, width: 668, height: 800))
        ink(0.86, 0.42, 0.25); c.fillEllipse(in: CGRect(x: 214, y: 380, width: 270, height: 270))
        for (i, tone) in [(0.62, 0.55, 0.44), (0.36, 0.43, 0.42), (0.17, 0.27, 0.31)].enumerated() {
            let y = CGFloat(330 - i * 105); ink(tone.0, tone.1, tone.2, 0.96)
            c.move(to: CGPoint(x: 0, y: y)); c.addCurve(to: CGPoint(x: 668, y: y + CGFloat(i * 46 - 40)), control1: CGPoint(x: 190, y: y + CGFloat(150 - i * 170)), control2: CGPoint(x: 430, y: y - CGFloat(130 - i * 190)))
            c.addLine(to: CGPoint(x: 668, y: 0)); c.addLine(to: .zero); c.fillPath()
        }
    }
}

/// Turns layers together at the speed of a real record: it runs up, turns evenly, and runs down when the music stops.
private final class Spindle {
    private var layers: [CALayer] = []
    private(set) var isTurning = false
    private var angle = 0.0, since = 0.0, runUp = 0.0
    /// Seconds for one turn.
    var turn = 1.8 { didSet { if turn != oldValue, isTurning { stop(gently: false); start(gently: false) } } }

    func add(_ layer: CALayer) { layers.append(layer) }

    /// Where the record is now, turning clockwise.
    private var now: Double {
        guard isTurning else { return angle }
        let t = CACurrentMediaTime() - since, w = 2 * Double.pi / turn
        return t < runUp ? angle + w * t * t / (2 * runUp) : angle + w * (runUp / 2 + t - runUp)
    }

    private func set(_ value: Double) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for layer in layers { layer.transform = CATransform3DMakeRotation(-value, 0, 0, 1) }
        CATransaction.commit()
    }

    func start(gently: Bool = true) {
        guard !isTurning else { return }
        (isTurning, since, runUp) = (true, CACurrentMediaTime(), gently ? 1.1 : 0)
        let w = 2 * Double.pi / turn, begin = angle, after = angle + w * runUp / 2
        for layer in layers {
            layer.removeAllAnimations()
            let here = layer.convertTime(since, from: nil)
            if runUp > 0 {
                let up = CABasicAnimation(keyPath: "transform.rotation.z")
                (up.fromValue, up.toValue, up.duration, up.beginTime, up.fillMode, up.isRemovedOnCompletion) = (-begin, -after, runUp, here, .forwards, false)
                // (These points make it exactly the curve of an even pull.)
                up.timingFunction = CAMediaTimingFunction(controlPoints: 1 / 3, 0, 2 / 3, 1 / 3)
                layer.add(up, forKey: "up")
            }
            let round = CABasicAnimation(keyPath: "transform.rotation.z")
            (round.fromValue, round.toValue, round.duration, round.beginTime, round.repeatCount, round.isRemovedOnCompletion) = (-after, -after - 2 * Double.pi, turn, here + runUp, .infinity, false)
            layer.add(round, forKey: "round")
        }
    }

    func stop(gently: Bool = true) {
        guard isTurning else { return }
        let at = now, speed = min((CACurrentMediaTime() - since) / max(runUp, 0.001), 1) * 2 * Double.pi / turn, slow = 1.5, end = gently ? at + speed * slow / 2 : at
        isTurning = false
        angle = end.truncatingRemainder(dividingBy: 2 * Double.pi)
        for layer in layers { layer.removeAllAnimations() }
        set(end)
        guard gently else { return }
        for layer in layers {
            let down = CABasicAnimation(keyPath: "transform.rotation.z")
            (down.fromValue, down.toValue, down.duration) = (-at, -end, slow)
            down.timingFunction = CAMediaTimingFunction(controlPoints: 1 / 3, 2 / 3, 2 / 3, 1)
            layer.add(down, forKey: "down")
        }
    }
}

/// A room with your record on. Everything that moves is handed to the window server.
struct RecordRoom: NSViewRepresentable {
    /// Makes what the first one needs, which takes a moment. (Not on the main queue.)
    static func warmUp() { Room.warmUp() }

    let scene: String
    let cover: NSImage?
    let recent: [NSImage]
    let photo: String
    let playing: Bool
    let progress: Double
    let zoom: CGFloat
    var fits = false
    var restsWhenHidden = false
    /// A picture of the room for Settings: nothing moves.
    var isStill = false
    var worn = true
    var turn = 1.8
    /// How far across the turntable stands.
    var at: CGFloat = 0.5

    func makeNSView(context: Context) -> Room { Room(rests: restsWhenHidden, still: isStill) }
    func updateNSView(_ view: Room, context: Context) { view.show(self) }
    static func dismantleNSView(_ view: Room, coordinator: ()) { view.end() }

    /// The picture's place in a view of this size, from the top left.
    static func place(_ size: CGSize, zoom: CGFloat, fits: Bool, scene: String = "day", at: CGFloat = 0.5) -> CGRect {
        let scale = fits ? min(size.width / 1600, size.height / 1000) * zoom : max(size.width / 1600, size.height / 1000) * zoom, w = 1600 * scale, h = 1000 * scale
        if fits { return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h) }
        let m = RoomPlan.of(scene).middle, x = size.width * at - w * m.x, y = size.height * (zoom > 1.1 ? 0.6 : m.y) - h * m.y
        return CGRect(x: min(max(x, size.width - w), 0), y: min(max(y, size.height - h), 0), width: w, height: h)
    }

    final class Room: NSView {
        private let plate = CALayer(), shade = CALayer(), leaves = CALayer(), arm = CALayer(), glow = CAGradientLayer(), disc = CALayer(), sheen = CALayer(), labelBox = CALayer(), label = CALayer(), glass = CALayer()
        private var twigs: [CALayer] = [], lights: [CALayer] = [], motes: CAEmitterLayer?, card: CALayer?
        private let rests: Bool, still: Bool, spindle = Spindle()
        /// What the room shows now, and whether a new cover is still being waited for.
        private var painted: RecordRoom?, waitedFor: DispatchWorkItem?
        private var want: RecordRoom?, scene = "", key = "", coverKey = "", hasPainted = false, wasNight = false
        private var step = 0, goal = 0, mover: Timer?, parkLater: DispatchWorkItem?
        private var frames: [Int: CGImage] = [:], loading: Set<Int> = []
        private var watching: NSObjectProtocol?
        private static let queue = DispatchQueue(label: "notchisland.room", qos: .userInitiated)
        private static var count = 0
        private var plan: RoomPlan { RoomPlan.of(scene) }
        private var calm: Bool { still || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        init(rests: Bool, still: Bool) {
            (self.rests, self.still) = (rests, still)
            super.init(frame: .zero)
            Self.count += 1
            wantsLayer = true
            layer?.masksToBounds = true
            for part in [plate, shade, arm, label, sheen] { part.contentsGravity = .resize }
            for part in [plate, arm, shade, glass, disc, labelBox, glow] { layer?.addSublayer(part) }
            shade.mask = leaves
            disc.addSublayer(sheen)
            labelBox.addSublayer(label)
            spindle.add(label); spindle.add(sheen)
            let nothing = ["contents", "position", "bounds", "transform", "opacity", "frame", "hidden"].reduce(into: [String: CAAction]()) { $0[$1] = NSNull() }
            for part in [plate, shade, leaves, arm, disc, sheen, labelBox, label, glass, glow] as [CALayer] { part.actions = nothing }
        }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func end() {
            if let watching { NotificationCenter.default.removeObserver(watching) }
            watching = nil
            mover?.invalidate(); mover = nil
            parkLater?.cancel()
            waitedFor?.cancel()
            Self.count -= 1
            // The last room to close gives its pictures back (some 60 MB).
            if Self.count == 0 { Self.queue.asyncAfter(deadline: .now() + 20) { DispatchQueue.main.async { if Self.count == 0 { RoomPainter.forget() } } } }
        }

        func show(_ new: RecordRoom) {
            let old = want
            want = new
            if new.scene != scene {
                scene = new.scene
                (frames, step, goal, hasPainted) = ([:], 0, 0, false)
                painted = nil
                waitedFor?.cancel(); waitedFor = nil
                mover?.invalidate(); mover = nil
                loadFrame(0) { [weak self] in self?.showFrame(0, fade: 0) }
                dress()
                needsLayout = true
            }
            if old?.zoom != new.zoom || old?.fits != new.fits || old?.at != new.at { needsLayout = true }
            if spindle.turn != new.turn { spindle.turn = new.turn }
            let id = new.cover.map { "\(ObjectIdentifier($0))" } ?? ""
            let now = "\(scene)|\(id)|\(new.recent.map { "\(ObjectIdentifier($0))" })|\(new.photo)|\(new.worn)"
            // Players often send the new song before its picture. The old sleeve waits on its stand until then,
            // instead of a blank one; only a song that really has no picture gets that.
            if now != key, new.cover == nil, hasPainted, painted?.cover != nil, !calm {
                if waitedFor == nil {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, let want = self.want else { return }
                        self.waitedFor = nil
                        if want.cover == nil { self.painted = nil; self.show(want) }
                    }
                    waitedFor = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
                }
            } else if now != key {
                waitedFor?.cancel(); waitedFor = nil
                key = now
                // One song after another in the same room: the old sleeve goes to the pile.
                let before = painted, flies = hasPainted && !calm && id != coverKey && !id.isEmpty && before?.cover != nil && new.recent.first === before?.cover && !isHiddenNow
                coverKey = id
                painted = new
                paint(new, now, old: flies ? before : nil)
            }
            turnIfNeeded()
            let landed = plan.landed, last = max(plan.frames - 1, landed)
            if new.playing {
                parkLater?.cancel(); parkLater = nil
                goTo(landed + Int((min(max(new.progress, 0), 1) * Double(last - landed)).rounded()))
            } else if step >= landed || goal >= landed {
                // Paused: the arm waits on the record for a while, then goes home.
                if parkLater == nil {
                    let work = DispatchWorkItem { [weak self] in self?.goTo(0) }
                    parkLater = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + (calm ? 0 : 6), execute: work)
                }
            }
        }

        private var isHiddenNow: Bool { window == nil || rests && window?.occlusionState.contains(.visible) != true }

        // MARK: Covers

        private func paint(_ new: RecordRoom, _ now: String, old: RecordRoom?) {
            func picture(_ image: NSImage?) -> CGImage? { image?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            var base = RoomPainter.Job()
            (base.scene, base.cover, base.recent, base.worn) = (scene, picture(new.cover), new.recent.compactMap(picture), new.worn)
            let photo = new.photo, small = still, hasShade = scene == "day" && !calm, pile = old.map { $0.recent.compactMap(picture) }, leaving = old.flatMap { picture($0.cover) }
            let wanted = base
            Self.queue.async { [weak self] in
                var job = wanted
                if !photo.isEmpty { job.photo = CGImageSourceCreateWithURL(URL(fileURLWithPath: photo) as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1000] as CFDictionary) } }
                let sticker = job.cover.flatMap { RoomPainter.label($0, job.scene) }
                // While a sleeve is on its way, the new one already stands there and the pile is still as it was.
                var between: (CGImage?, CGImage?) = (nil, nil), flying: CGImage?
                if let pile, let leaving {
                    var half = job, gone = job
                    half.recent = pile
                    between = (RoomPainter.paint(half), hasShade ? RoomPainter.paint(half, shade: true) : nil)
                    gone.cover = leaving
                    flying = RoomPainter.card(gone)
                }
                var done = (RoomPainter.paint(job), hasShade ? RoomPainter.paint(job, shade: true) : nil)
                if small, let big = done.0 { done.0 = RoomPainter.draw(960, 600) { $0.interpolationQuality = .high; $0.draw(big, in: CGRect(x: 0, y: 0, width: 960, height: 600)) } }
                let (final, middle, card) = (done, between, flying)
                DispatchQueue.main.async {
                    guard let self, self.key == now else { return }
                    let first = !self.hasPainted
                    self.hasPainted = true
                    if let card, middle.0 != nil {
                        self.fly(card)
                        self.put(middle, fade: 0)
                        self.change(self.label, to: sticker, over: 0.6)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.92) { [weak self] in if self?.key == now { self?.put(final, fade: 0.18) } }
                    } else {
                        self.put(final, fade: first ? 0 : 0.6)
                        self.change(self.label, to: sticker, over: first ? 0 : 0.6)
                    }
                }
            }
        }

        private func put(_ pictures: (CGImage?, CGImage?), fade: Double) {
            change(plate, to: pictures.0, over: fade)
            change(shade, to: pictures.1, over: fade)
        }

        private func change(_ part: CALayer, to image: CGImage?, over seconds: Double) {
            if seconds > 0, part.contents != nil { let t = CATransition(); t.duration = seconds; part.add(t, forKey: "fade") }
            part.contents = image
        }

        /// The sleeve that has been played lifts off the stand and lands on the pile.
        private func fly(_ image: CGImage) {
            let from = plan.sleeve
            guard let to = plan.stack.last else { return }
            card?.removeFromSuperlayer()
            let flight = CALayer(), side: CGFloat = 512
            (flight.contents, flight.contentsGravity, flight.anchorPoint) = (image, .resize, .zero)
            (flight.bounds, flight.position) = (CGRect(x: 0, y: 0, width: side, height: side), .zero)
            (flight.shadowColor, flight.shadowRadius, flight.shadowOffset) = (.black, 26, CGSize(width: 0, height: -16))
            flight.shadowPath = CGPath(rect: flight.bounds, transform: nil)
            layer?.addSublayer(flight)
            card = flight
            let count = 58, length = 0.96, shape = (0...count).map { i -> CATransform3D in
                let t = Double(i) / Double(count), e = CGFloat(t * t * t * (t * (6 * t - 15) + 10)), up = sin(.pi * CGFloat(t))
                let quad = zip(from, to).map { a, b in CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * e) }
                let mid = CGPoint(x: quad.map(\.x).reduce(0, +) / 4, y: quad.map(\.y).reduce(0, +) / 4), grow = 1 + 0.10 * up
                return Self.bend(side, to: corners(quad.map { CGPoint(x: mid.x + ($0.x - mid.x) * grow, y: mid.y + ($0.y - mid.y) * grow - 0.13 * up) }))
            }
            let way = CAKeyframeAnimation(keyPath: "transform")
            (way.values, way.calculationMode, way.duration, way.fillMode, way.isRemovedOnCompletion) = (shape.map { NSValue(caTransform3D: $0) }, .discrete, length, .forwards, false)
            let shadow = CAKeyframeAnimation(keyPath: "shadowOpacity")
            (shadow.values, shadow.keyTimes, shadow.duration) = ([0, 0.45, 0.45, 0.05], [0, 0.25, 0.75, 1], length)
            flight.transform = shape[count]
            flight.add(way, forKey: "way")
            flight.add(shadow, forKey: "shadow")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.14) { [weak self, weak flight] in
                guard let flight else { return }
                CATransaction.begin(); CATransaction.setCompletionBlock { flight.removeFromSuperlayer() }
                let out = CABasicAnimation(keyPath: "opacity"); (out.fromValue, out.toValue, out.duration) = (1, 0, 0.2)
                flight.opacity = 0; flight.add(out, forKey: "out")
                CATransaction.commit()
                if self?.card === flight { self?.card = nil }
            }
        }

        // MARK: The arm

        private func loadFrame(_ index: Int, then done: (() -> Void)? = nil) {
            if frames[index] != nil { done?(); return }
            // Already on its way: only the arm's own steps ask twice, and they ask again.
            if done == nil, !loading.insert(index).inserted { return }
            let name = scene
            Self.queue.async { [weak self] in
                let image = RoomPainter.image(String(format: "%@-%02d", name, index))
                DispatchQueue.main.async {
                    self?.loading.remove(index)
                    guard let self, self.scene == name, let image else { return }
                    self.frames[index] = image
                    done?()
                }
            }
        }

        private func showFrame(_ index: Int, fade: Double) {
            guard let image = frames[index] else { return }
            step = index
            if fade > 0 { let t = CATransition(); t.duration = fade; arm.add(t, forKey: "fade") }
            arm.contents = image
        }

        /// Moves the arm there, picture by picture, slower where a real one is slower.
        private func goTo(_ target: Int) {
            goal = min(max(target, 0), max(plan.frames - 1, 0))
            guard goal != step, mover == nil else { return }
            if calm || isHiddenNow || abs(goal - step) == 1 {
                let end = goal
                loadFrame(end) { [weak self] in
                    guard let self, self.mover == nil, self.goal == end else { return }
                    self.showFrame(end, fade: self.calm || self.isHiddenNow ? 0 : 0.8)
                    self.frames = self.frames.filter { $0.key == end }
                }
                return
            }
            for i in min(step, goal)...max(step, goal) { loadFrame(i) }
            var wait = 0.0
            let t = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] timer in
                guard let self else { return timer.invalidate() }
                if self.step == self.goal {
                    timer.invalidate()
                    self.mover = nil
                    self.frames = self.frames.filter { $0.key == self.goal }
                    return
                }
                wait -= 1 / 30
                guard wait <= 0.001 else { return }
                let next = self.step + (self.goal > self.step ? 1 : -1)
                guard self.frames[next] != nil else { return self.loadFrame(next) }
                self.showFrame(next, fade: 0)
                // Gently off its rest, gently onto the record.
                let lifted = self.plan.lifted, landed = self.plan.landed
                let near = min(abs(next - lifted), abs(landed - 3 - next))
                wait = next <= lifted || (next > landed - 3 && next <= landed) ? 0.067 : (near < 4 ? 0.055 : 0.033)
                if next == landed - 3 && self.goal >= landed { wait = 0.22 }
            }
            RunLoop.main.add(t, forMode: .common)
            mover = t
        }

        // MARK: Light and air

        /// What moves in this room besides the record.
        private func dress() {
            for part in twigs + lights { part.removeFromSuperlayer() }
            (twigs, lights) = ([], [])
            motes?.removeFromSuperlayer(); motes = nil
            glass.sublayers?.forEach { $0.removeFromSuperlayer() }
            glass.mask = nil
            glow.isHidden = true
            disc.isHidden = scene == "cut" && still
            sheen.contents = Self.streaks
            if disc.mask == nil { let cut = CALayer(); cut.contents = Self.keepOff; cut.contentsGravity = .resize; disc.mask = cut }
            disc.opacity = scene == "day" || scene == "cut" || scene == "over" ? 0.5 : 0.36
            guard !calm else { return }
            switch scene {
            case "day":
                // Leaves outside the window: their shadows sway where the sun falls.
                for (i, image) in [Self.branch(3), Self.branch(8), Self.branch(14)].enumerated() {
                    let twig = CALayer()
                    (twig.contents, twig.contentsGravity, twig.anchorPoint) = (image, .resizeAspect, CGPoint(x: 0.5, y: 1))
                    leaves.addSublayer(twig)
                    twigs.append(twig)
                    let sway = CABasicAnimation(keyPath: "transform.rotation.z"), drift = CABasicAnimation(keyPath: "transform.translation.x")
                    let lean = [0.42, -0.30, 0.10][i], reach = [0.036, 0.046, 0.030][i]
                    (sway.fromValue, sway.toValue, sway.duration) = (lean - reach, lean + reach, [6.4, 4.9, 7.8][i])
                    (drift.fromValue, drift.toValue, drift.duration) = (-9, 9, [9.1, 7.3, 11.3][i])
                    for move in [sway, drift] { (move.autoreverses, move.repeatCount, move.isRemovedOnCompletion, move.timingFunction) = (true, .infinity, false, CAMediaTimingFunction(name: .easeInEaseOut)); move.timeOffset = Double(i) * 1.7; move.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30) }
                    twig.add(sway, forKey: "sway"); twig.add(drift, forKey: "drift")
                }
                addMotes()
            case "night":
                // The lamp's light is never quite still.
                glow.isHidden = false
                breathe(glow, from: 0.0, to: 0.16, over: 5.2)
            case "rain":
                dressWindow()
                glow.isHidden = false
                breathe(glow, from: 0.0, to: 0.12, over: 6.1)
            default: break
            }
        }

        private func breathe(_ part: CALayer, from: Double, to: Double, over seconds: Double) {
            let a = CABasicAnimation(keyPath: "opacity")
            (a.fromValue, a.toValue, a.duration, a.autoreverses, a.repeatCount, a.isRemovedOnCompletion, a.timingFunction) = (from, to, seconds, true, .infinity, false, CAMediaTimingFunction(name: .easeInEaseOut))
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 15)
            part.add(a, forKey: "breathe")
        }

        /// Dust in the sun.
        private func addMotes() {
            let source = CAEmitterLayer(), cell = CAEmitterCell()
            (source.emitterShape, source.emitterMode, source.renderMode) = (.rectangle, .surface, .additive)
            cell.contents = Self.mote
            (cell.birthRate, cell.lifetime, cell.lifetimeRange, cell.velocity, cell.velocityRange, cell.emissionRange) = (2.4, 13, 5, 7, 6, .pi * 2)
            (cell.scale, cell.scaleRange, cell.xAcceleration, cell.yAcceleration, cell.alphaRange) = (0.13, 0.09, 0.5, -0.25, 0.4)
            cell.color = CGColor(red: 1, green: 0.93, blue: 0.8, alpha: 0.34)
            source.emitterCells = [cell]
            source.beginTime = CACurrentMediaTime()
            source.timeOffset = 14
            layer?.addSublayer(source)
            motes = source
        }

        /// Rain on the window, and a city that isn't asleep.
        private func dressWindow() {
            let cut = CALayer()
            cut.contentsGravity = .resize
            glass.mask = cut
            Self.queue.async { let shape = Self.clear("mask-glass"); DispatchQueue.main.async { cut.contents = shape } }
            var random = SeededRandom(seed: 77)
            for i in 0..<9 {
                // Windows that go on and off, and cars along the street.
                let light = CALayer(), isCar = i >= 6
                light.contents = Self.bokeh
                light.opacity = isCar ? 0.5 : 0
                light.backgroundColor = nil
                light.name = isCar ? "car" : "window"
                light.setValue(random.next(in: 0.22...0.95), forKey: "at")
                light.setValue(isCar ? 0.50 + random.next(in: 0...0.035) : random.next(in: 0.10...0.42), forKey: "down")
                light.setValue(isCar ? 0.030 : random.next(in: 0.014...0.022), forKey: "wide")
                glass.addSublayer(light)
                lights.append(light)
                if !isCar {
                    let a = CAKeyframeAnimation(keyPath: "opacity")
                    let on = random.next(in: 0.2...0.5)
                    (a.values, a.keyTimes, a.duration, a.repeatCount, a.isRemovedOnCompletion, a.timeOffset) = ([0, 0, on, on, 0], [0, 0.35, 0.38, 0.86, 0.9], random.next(in: 17...41), .infinity, false, random.next(in: 0...17))
                    a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 30, preferred: 15)
                    light.add(a, forKey: "on")
                }
            }
            let rain = Precipitation.Falling(isSnow: false, heavy: false)
            rain.layer?.opacity = 0.5
            if let sheet = rain.layer { glass.addSublayer(sheet) }
            falling = rain
        }
        private var falling: Precipitation.Falling?

        // MARK: Places

        private func corners(_ quad: RoomPlan.Quad) -> RoomPlan.Quad {
            guard let want else { return quad }
            let r = RecordRoom.place(bounds.size, zoom: want.zoom, fits: want.fits, scene: scene, at: want.at), h = bounds.height
            let q = quad.map { CGPoint(x: r.minX + $0.x * r.width, y: h - (r.minY + $0.y * r.height)) }
            return [q[3], q[2], q[1], q[0]]
        }

        override func layout() {
            super.layout()
            guard let want, bounds.width > 1 else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let r = RecordRoom.place(bounds.size, zoom: want.zoom, fits: want.fits, scene: scene, at: want.at), h = bounds.height
            func rect(_ p: CGRect) -> CGRect { CGRect(x: r.minX + p.minX * r.width, y: h - (r.minY + p.maxY * r.height), width: p.width * r.width, height: p.height * r.height) }
            let all = rect(CGRect(x: 0, y: 0, width: 1, height: 1))
            (plate.frame, shade.frame, glass.frame, arm.frame) = (all, all, all, rect(plan.arm))
            leaves.frame = CGRect(origin: .zero, size: all.size)
            glass.mask?.frame = glass.bounds
            glow.frame = bounds
            if let lamp = plan.lamp {
                glow.type = .radial
                glow.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
                glow.locations = [0, 0.10, 0.9]
                let c = rect(CGRect(x: lamp.x, y: lamp.y, width: 0, height: 0)).origin
                glow.startPoint = CGPoint(x: c.x / max(bounds.width, 1), y: c.y / max(bounds.height, 1))
                glow.endPoint = CGPoint(x: glow.startPoint.x + 0.95, y: glow.startPoint.y + 0.95 * bounds.width / max(bounds.height, 1))
            }
            // From the top edge, over the wall and a little over the desk.
            for (i, twig) in twigs.enumerated() {
                let size = all.height * [0.74, 0.62, 0.50][i]
                twig.bounds = CGRect(x: 0, y: 0, width: size, height: size)
                twig.position = CGPoint(x: all.width * [0.10, 0.47, 0.80][i], y: all.height * [1.10, 1.12, 1.08][i])
            }
            if let motes {
                motes.frame = bounds
                motes.emitterPosition = CGPoint(x: bounds.midX, y: bounds.height * 0.55)
                motes.emitterSize = CGSize(width: bounds.width * 0.9, height: bounds.height * 0.7)
            }
            falling?.frame = CGRect(origin: .zero, size: all.size)
            falling?.layout()
            for light in lights {
                let at = light.value(forKey: "at") as? Double ?? 0.5, down = light.value(forKey: "down") as? Double ?? 0.3, wide = (light.value(forKey: "wide") as? Double ?? 0.02) * all.width
                light.bounds = CGRect(x: 0, y: 0, width: wide, height: wide)
                light.position = CGPoint(x: at * all.width, y: (1 - down) * all.height)
                guard light.name == "car" else { continue }
                let drive = CABasicAnimation(keyPath: "position.x"), left = at > 0.5
                drive.fromValue = all.width * (left ? 1.05 : 0.15)
                drive.toValue = all.width * (left ? 0.15 : 1.05)
                (drive.duration, drive.repeatCount, drive.isRemovedOnCompletion, drive.timeOffset) = (26 + at * 21, .infinity, false, at * 40)
                drive.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 60, preferred: 30)
                light.add(drive, forKey: "drive")
            }
            for (box, quad, side, inside) in [(labelBox, plan.label, 192.0, label), (disc, plan.record, 512.0, sheen)] as [(CALayer, RoomPlan.Quad, CGFloat, CALayer)] {
                box.anchorPoint = .zero
                box.transform = CATransform3DIdentity
                box.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                box.position = .zero
                inside.bounds = box.bounds
                inside.position = CGPoint(x: side / 2, y: side / 2)
                box.mask?.frame = box.bounds
                box.transform = Self.bend(side, to: corners(quad))
            }
        }

        /// The transform that lays a square (bottom left, bottom right, top right, top left) onto four points.
        static func bend(_ s: CGFloat, to q: [CGPoint]) -> CATransform3D {
            let dx1 = q[1].x - q[2].x, dx2 = q[3].x - q[2].x, dx3 = q[0].x - q[1].x + q[2].x - q[3].x, dy1 = q[1].y - q[2].y, dy2 = q[3].y - q[2].y, dy3 = q[0].y - q[1].y + q[2].y - q[3].y
            let d = dx1 * dy2 - dx2 * dy1
            guard abs(d) > 0.0001 else { return CATransform3DIdentity }
            let g = (dx3 * dy2 - dx2 * dy3) / d, i = (dx1 * dy3 - dx3 * dy1) / d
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
            if rests, let window { watching = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in self?.turnIfNeeded() } }
            turnIfNeeded()
        }

        private func turnIfNeeded() {
            guard let want else { return }
            // Covered by windows: nothing moves, and nothing is drawn.
            let hidden = isHiddenNow, go = want.playing && !hidden && !calm
            if go { spindle.start() } else { spindle.stop(gently: !hidden && !calm) }
            let speed: Float = hidden || calm || !want.playing && rests && scene == "over" ? 0 : 1
            let air: [CALayer?] = [glow, motes, falling?.layer]
            for part in twigs + lights + air.compactMap({ $0 }) where (part.speed == 0) != (speed == 0) { hold(part, speed == 0) }
        }

        private func hold(_ part: CALayer, _ stop: Bool) {
            if stop {
                let now = part.convertTime(CACurrentMediaTime(), from: nil)
                (part.speed, part.timeOffset) = (0, now)
            } else {
                let stopped = part.timeOffset
                (part.speed, part.timeOffset, part.beginTime) = (1, 0, 0)
                part.beginTime = part.convertTime(CACurrentMediaTime(), from: nil) - stopped
            }
        }

        // MARK: Drawings

        private static func soft(_ image: CGImage?, _ radius: Double) -> CGImage? {
            guard let image else { return nil }
            let from = CIImage(cgImage: image)
            return RoomPainter.paints.brush.createCGImage(from.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: from.extent), from: from.extent)
        }

        private static var branches: [Int: CGImage] = [:]
        /// A branch with its leaves, hanging from the top edge, out of focus.
        private static func branch(_ seed: Int) -> CGImage? {
            if let known = branches[seed] { return known }
            var random = SeededRandom(seed: UInt64(seed))
            let made = soft(RoomPainter.draw(700, 700) { c in
                c.setStrokeColor(.black); c.setFillColor(.black); c.setLineCap(.round)
                func leaf(_ at: CGPoint, _ angle: Double, _ size: CGFloat) {
                    c.saveGState(); c.translateBy(x: at.x, y: at.y); c.rotate(by: angle)
                    c.move(to: .zero); c.addQuadCurve(to: CGPoint(x: size, y: 0), control: CGPoint(x: size * 0.42, y: size * 0.36)); c.addQuadCurve(to: .zero, control: CGPoint(x: size * 0.42, y: -size * 0.36)); c.fillPath()
                    c.restoreGState()
                }
                for stem in 0..<4 {
                    var p = CGPoint(x: 350 + Double(stem - 2) * 26, y: 700), a = -Double.pi / 2 + (Double(stem) - 1.5) * 0.34
                    let steps = 13 - stem
                    for k in 0..<steps {
                        let n = CGPoint(x: p.x + cos(a) * 42, y: p.y + sin(a) * 42)
                        c.setLineWidth(CGFloat(7 - Double(k) * 0.42)); c.move(to: p); c.addLine(to: n); c.strokePath()
                        if k > 1 { for side in [-1.0, 1.0] where random.next(in: 0...1) > 0.14 { leaf(n, a + side * random.next(in: 0.5...1.05), CGFloat(random.next(in: 46...78))) } }
                        p = n; a += random.next(in: -0.16...0.16) - (a + Double.pi / 2) * 0.05
                    }
                    leaf(p, a, 62)
                }
            }, 5.5)
            branches[seed] = made
            return made
        }

        /// Dust and fine scratches that show the record turning.
        private static let streaks: CGImage? = RoomPainter.draw(768, 768) { c in
            var random = SeededRandom(seed: 19)
            c.translateBy(x: 384, y: 384)
            for _ in 0..<240 {
                let r = random.next(in: 142...374), a = random.next(in: 0...6.283), long = random.next(in: 0.02...0.24)
                c.setStrokeColor(CGColor(gray: 1, alpha: CGFloat(random.next(in: 0.05...0.30)))); c.setLineWidth(CGFloat(random.next(in: 0.7...1.9))); c.setLineCap(.round)
                c.addArc(center: .zero, radius: r, startAngle: a, endAngle: a + long, clockwise: false); c.strokePath()
            }
            // The pressing is never perfectly even: two broad, very faint bands.
            for (a, wide) in [(0.4, 0.5), (3.7, 0.7)] {
                for k in 0..<18 { let t = Double(k) / 18; c.setFillColor(CGColor(gray: 1, alpha: 0.012)); c.move(to: .zero); c.addArc(center: .zero, radius: 376, startAngle: a - wide * t, endAngle: a + wide * t, clockwise: false); c.fillPath() }
            }
            c.setBlendMode(.clear); c.fillEllipse(in: CGRect(x: -134, y: -134, width: 268, height: 268))
        }

        static func warmUp() { _ = (keepOff, streaks) }

        /// Everything but the side of the record the arm is on.
        private static let keepOff: CGImage? = soft(RoomPainter.draw(256, 256) { c in
            c.setFillColor(.black); c.fillEllipse(in: CGRect(x: 2, y: 2, width: 252, height: 252))
            c.setBlendMode(.clear); c.move(to: CGPoint(x: 128, y: 128)); c.addArc(center: CGPoint(x: 128, y: 128), radius: 300, startAngle: -1.15, endAngle: 1.35, clockwise: false); c.fillPath()
        }, 7)

        private static let mote: CGImage? = soft(RoomPainter.draw(48, 48) { c in c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillEllipse(in: CGRect(x: 14, y: 14, width: 20, height: 20)) }, 5)
        private static let bokeh: CGImage? = soft(RoomPainter.draw(96, 96) { c in
            c.setFillColor(CGColor(red: 1, green: 0.74, blue: 0.44, alpha: 0.75)); c.fillEllipse(in: CGRect(x: 12, y: 12, width: 72, height: 72))
            c.setStrokeColor(CGColor(red: 1, green: 0.82, blue: 0.58, alpha: 0.5)); c.setLineWidth(5); c.strokeEllipse(in: CGRect(x: 14, y: 14, width: 68, height: 68))
        }, 2.6)

        /// A black and white cut-out as one a layer can use (clear and solid).
        private static func clear(_ name: String) -> CGImage? {
            guard let from = RoomPainter.image(name).map({ CIImage(cgImage: $0) }) else { return nil }
            return RoomPainter.paints.brush.createCGImage(from.applyingFilter("CIMaskToAlpha"), from: from.extent)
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
        let file = clear ? "cut" : scene.file, aside = beside && scene == .turntable
        let zoom: CGFloat = self.scene != nil ? 1 : clear ? 1.5 * prefs.sceneSize : aside ? 1.36 : prefs.sceneFraming.zoom
        GeometryReader { geo in
            TimelineView(.periodic(from: .now, by: media.isPlaying ? 5 : 3600)) { time in
                let progress = media.current.map { $0.duration > 0 ? media.position(at: time.date) / $0.duration : 0 } ?? 0
                let r = RecordRoom.place(geo.size, zoom: zoom, fits: clear, scene: file, at: aside ? 0.3 : 0.5)
                ZStack {
                    RecordRoom(scene: file, cover: media.artwork, recent: media.recentCovers, photo: prefs.scenePhoto, playing: media.isPlaying, progress: progress, zoom: zoom, fits: clear, restsWhenHidden: onDesktop, isStill: self.scene != nil,
                               worn: prefs.sceneWorn, turn: prefs.sceneCalm ? 3.6 : 1.8, at: aside ? 0.3 : 0.5)
                    if aside { LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: UnitPoint(x: 0.42, y: 0.5), endPoint: UnitPoint(x: 0.72, y: 0.5)) }
                    if words != .off, !aside, case .synced(let lines) = lyrics.state { SceneWords(media: media, lines: lines, style: words, scene: scene, lower: beside, size: geo.size, place: r, isClear: clear) }
                    if onDesktop, prefs.sceneTitle, let track = media.current, !clear || words != .subtitles { SceneTitle(track: track, scene: scene, place: r, isClear: clear) }
                }
            }
        }
        .task(id: "\(media.current.map { $0.title + $0.artist } ?? "")\(words)") {
            guard words != .off, !prefs.incognito, let track = media.current else { return }
            lyrics.load(title: track.title, artist: track.artist, album: track.album, duration: track.duration)
        }
    }
}

/// The song and its artist, painted where there's room for them.
private struct SceneTitle: View {
    let track: NowPlaying
    let scene: RecordScene
    let place: CGRect
    let isClear: Bool

    var body: some View {
        let r = place, at = RoomPlan.of(isClear ? "cut" : scene.file).title
        VStack(spacing: r.height * 0.003) {
            Text(track.title).font(.system(size: r.width * 0.0155, weight: .semibold, design: isClear ? .default : .serif))
            Text(track.artist).font(.system(size: r.width * 0.0112, weight: .medium, design: isClear ? .default : .serif)).opacity(0.75)
        }
        .modifier(WallPaint(scene: scene, isClear: isClear))
        .lineLimit(1).minimumScaleFactor(0.7).truncationMode(.tail).frame(width: r.width * 0.2)
        .id(track.title + track.artist).transition(.opacity)
        .position(x: r.minX + r.width * (isClear ? 0.49 : at.x + (scene == .day || scene == .night ? 0.012 : 0)), y: r.minY + r.height * (isClear ? 0.965 : at.y))
        .animation(.easeInOut(duration: 0.7), value: track.title)
    }
}

/// Ink that takes the light of what it's on.
private struct WallPaint: ViewModifier {
    let scene: RecordScene
    var isClear = false

    func body(content: Content) -> some View {
        if isClear {
            content.foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 5, y: 1)
        } else if scene.isDark {
            content.foregroundStyle(Color(red: 1, green: 0.90, blue: 0.76).opacity(0.72)).blendMode(.plusLighter)
        } else {
            content.foregroundStyle(Color(red: 0.24, green: 0.15, blue: 0.10).opacity(0.76)).blendMode(.multiply)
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
    let place: CGRect
    let isClear: Bool

    var body: some View {
        TimelineView(.explicit(LyricsPanel.lineChanges(lines, media: media))) { time in
            let index = LyricsPanel.index(in: lines, at: media.position(at: time.date) + LyricsPanel.lead - DeskStore.shared.s.lyricsShift)
            let line = index >= 0 && index < lines.count ? lines[index].text : "", next = index + 1 < lines.count ? lines[index + 1].text : ""
            let r = place, plan = RoomPlan.of(isClear ? "cut" : scene.file)
            ZStack {
                switch style {
                case .wall where !isClear:
                    let all = plan.wall, w = lower ? CGRect(x: all.minX, y: max(all.minY, 0.2), width: all.width, height: 0.22) : all, middle = scene == .rain || scene == .turntable
                    Text(line.isEmpty ? "♪" : line).font(.system(size: r.width * 0.034, weight: .semibold, design: .serif)).multilineTextAlignment(middle ? .center : .leading).lineLimit(3).minimumScaleFactor(0.45)
                        .modifier(WallPaint(scene: scene))
                        .frame(width: r.width * w.width, height: r.height * w.height, alignment: middle ? .center : .leading).position(x: r.minX + r.width * w.midX, y: r.minY + r.height * w.midY)
                case .sleeve:
                    let q = plan.sleeve, wide = r.width * (q[2].x - q[3].x), light = plan.paper
                    // A sheet of vellum over the cover, turned the way the sleeve is.
                    Text(line.isEmpty ? "♪" : line).font(.system(size: wide * 0.095, weight: .semibold, design: .serif)).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.5).foregroundStyle(Color(white: 0.10).opacity(0.9))
                        .padding(wide * 0.07).frame(width: wide * 0.97, height: wide * 0.5)
                        .background { Rectangle().fill(Color(red: light[0], green: light[1], blue: light[2]).opacity(0.84)).shadow(color: .black.opacity(0.28), radius: wide * 0.012, y: wide * 0.006) }
                        .rotationEffect(.radians(atan2((q[2].y - q[3].y) * r.height, (q[2].x - q[3].x) * r.width))).position(x: r.minX + r.width * (q[2].x + q[3].x) / 2, y: r.minY + r.height * (q[2].y + q[3].y) / 2 - wide * 0.3)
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
