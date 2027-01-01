import CoreGraphics
import Foundation

/// What's been done to a photo in the editor. All of it in fractions and levels, never in pixels, so the small picture on screen and
/// the big one that's saved get exactly the same.
///
/// The arithmetic comes from flipfile's Photo Editor (https://github.com/wcksnrdn/flipfile), © 2026 wcksnrdn, MIT License.
struct PhotoEdits: Equatable {
    /// -100…100 each; 0 leaves the photo as it is.
    struct Tone: Equatable {
        var brightness = 0.0, contrast = 0.0, saturation = 0.0, warmth = 0.0
        var isPlain: Bool { self == Tone() }
    }

    /// Quarter turns to the right: 0…3.
    var turns = 0
    /// Mirrored as seen on screen, after turning.
    var flipsAcross = false
    var flipsDown = false
    /// The part that's kept, from 0 to 1, from the top left. Nil: all of it.
    var crop: CGRect?
    /// 0 < scale ≤ 1 of the cropped size.
    var scale = 1.0
    var tone = Tone()
    /// What's drawn on it. Goes with the picture when that's turned or mirrored; words stay upright.
    var marks: [Mark] = []

    static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    func isTurned(like other: PhotoEdits) -> Bool { (turns, flipsAcross, flipsDown) == (other.turns, other.flipsAcross, other.flipsDown) }
    /// The photo itself looks the same: only the part that's kept, its size or what's drawn on it may be different.
    func looksLike(_ other: PhotoEdits) -> Bool { isTurned(like: other) && tone == other.tone }

    // MARK: Looks

    struct Look: Identifiable, Equatable { let name: String, tone: Tone; var id: String { name } }
    static let looks: [Look] = [
        Look(name: "Original", tone: Tone()),
        Look(name: "Vivid", tone: Tone(contrast: 15, saturation: 35)),
        Look(name: "Bright", tone: Tone(brightness: 25, contrast: -5)),
        Look(name: "Warm", tone: Tone(saturation: 10, warmth: 40)),
        Look(name: "Cool", tone: Tone(saturation: 5, warmth: -40)),
        Look(name: "Dramatic", tone: Tone(brightness: -10, contrast: 45, saturation: -20)),
        Look(name: "Fade", tone: Tone(brightness: 10, contrast: -30, saturation: -25)),
        Look(name: "Mono", tone: Tone(contrast: 15, saturation: -100)),
        Look(name: "Noir", tone: Tone(brightness: -10, contrast: 50, saturation: -100))
    ]
    var look: Look? { Self.looks.first { $0.tone == tone } }

    // MARK: Turning

    static func turned(_ size: CGSize, _ turns: Int) -> CGSize { turns % 2 == 1 ? CGSize(width: size.height, height: size.width) : size }

    /// Turns what's on screen, the crop with it. A flip changes direction: mirroring then turning is turning then mirroring the other way.
    mutating func turn(right: Bool) {
        turns = (turns + (right ? 1 : 3)) % 4
        (flipsAcross, flipsDown) = (flipsDown, flipsAcross)
        crop = crop.map { c in right ? CGRect(x: 1 - c.minY - c.height, y: c.minX, width: c.height, height: c.width) : CGRect(x: c.minY, y: 1 - c.minX - c.width, width: c.height, height: c.width) }
        marks = marks.map { $0.after(right ? .right : .left) }
    }

    mutating func flip(across: Bool) {
        if across { flipsAcross.toggle() } else { flipsDown.toggle() }
        crop = crop.map { c in across ? CGRect(x: 1 - c.minX - c.width, y: c.minY, width: c.width, height: c.height) : CGRect(x: c.minX, y: 1 - c.minY - c.height, width: c.width, height: c.height) }
        marks = marks.map { $0.after(across ? .across : .down) }
    }

    // MARK: Cropping

    /// The biggest piece of that shape (width by height, in pixels), in the middle.
    static func fitting(_ ratio: Double?, in frame: CGSize) -> CGRect {
        guard let ratio else { return whole }
        let r = ratio * Double(frame.height) / Double(frame.width), width = min(r, 1), height = min(1 / r, 1)
        return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

    /// Which side or corner is being pulled: -1 left or top, 1 right or bottom, 0 neither. Both 0 moves it all.
    struct Handle: Hashable { var x: Int, y: Int }
    static let handles: [Handle] = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)].map { Handle(x: $0.0, y: $0.1) }
    static let smallest = 0.04

    /// The crop after pulling a handle that far. `ratio` (in fractions of the frame) keeps its shape, held at the opposite side.
    static func pulled(_ start: CGRect, _ handle: Handle, dx: Double, dy: Double, ratio: Double?) -> CGRect {
        func clamp(_ v: Double, _ low: Double, _ high: Double) -> Double { min(max(v, low), max(high, low)) }
        if handle.x == 0, handle.y == 0 { return CGRect(x: clamp(Double(start.minX) + dx, 0, 1 - Double(start.width)), y: clamp(Double(start.minY) + dy, 0, 1 - Double(start.height)), width: Double(start.width), height: Double(start.height)) }
        var left = Double(start.minX), top = Double(start.minY), right = Double(start.maxX), bottom = Double(start.maxY)
        if handle.x < 0 { left = clamp(left + dx, 0, right - smallest) }
        if handle.x > 0 { right = clamp(right + dx, left + smallest, 1) }
        if handle.y < 0 { top = clamp(top + dy, 0, bottom - smallest) }
        if handle.y > 0 { bottom = clamp(bottom + dy, top + smallest, 1) }
        guard let ratio else { return CGRect(x: left, y: top, width: right - left, height: bottom - top) }
        var width = right - left, height = bottom - top
        // At a corner, the side that moved most leads.
        if handle.x != 0, handle.y != 0 { if width / height > ratio { height = width / ratio } else { width = height * ratio } } else if handle.x != 0 { height = width / ratio } else { width = height * ratio }
        let ax = handle.x < 0 ? Double(start.maxX) : handle.x > 0 ? Double(start.minX) : Double(start.midX), ay = handle.y < 0 ? Double(start.maxY) : handle.y > 0 ? Double(start.minY) : Double(start.midY)
        let roomX = handle.x < 0 ? ax : handle.x > 0 ? 1 - ax : 2 * min(ax, 1 - ax), roomY = handle.y < 0 ? ay : handle.y > 0 ? 1 - ay : 2 * min(ay, 1 - ay), fit = min(1, roomX / width, roomY / height)
        width *= fit
        height *= fit
        return CGRect(x: handle.x < 0 ? ax - width : handle.x > 0 ? ax : ax - width / 2, y: handle.y < 0 ? ay - height : handle.y > 0 ? ay : ay - height / 2, width: width, height: height)
    }

    /// The crop in whole pixels, always inside the photo and at least one pixel big. From the top left.
    static func pixels(_ crop: CGRect, _ width: Int, _ height: Int) -> (x: Int, y: Int, width: Int, height: Int) {
        func part(_ v: CGFloat) -> Double { Double(v).isFinite ? min(max(Double(v), 0), 1) : 0 }
        let x = min(Int((part(crop.minX) * Double(width)).rounded()), max(0, width - 1)), y = min(Int((part(crop.minY) * Double(height)).rounded()), max(0, height - 1))
        return (x, y, min(max(Int((part(crop.width) * Double(width)).rounded()), 1), width - x), min(max(Int((part(crop.height) * Double(height)).rounded()), 1), height - y))
    }

    /// How big the saved photo will be.
    func size(of photo: CGSize) -> CGSize {
        let frame = Self.turned(photo, turns), piece = Self.pixels(crop ?? Self.whole, Int(frame.width), Int(frame.height)), by = min(max(scale, 0.01), 1)
        return CGSize(width: max((Double(piece.width) * by).rounded(), 1), height: max((Double(piece.height) * by).rounded(), 1))
    }

    // MARK: Tone

    /// Brightness, contrast, warmth and saturation as one step: for red, green and blue, how much of each colour goes in, and what's
    /// added. Colours from 0 to 1.
    var matrix: (red: [Double], green: [Double], blue: [Double], plus: [Double]) {
        let gain = pow(2, tone.brightness / 100), contrast = 1 + tone.contrast / 100, warm = tone.warmth / 100 * 25 / 255, s = 1 + tone.saturation / 100, middle = 128.0 / 255
        let luma = [0.2126, 0.7152, 0.0722], shift = [warm, 0, -warm].map { middle - middle * contrast + $0 }
        func row(_ i: Int) -> [Double] { (0..<3).map { ((1 - s) * luma[$0] + ($0 == i ? s : 0)) * gain * contrast } }
        let around = zip(luma, shift).reduce(0) { $0 + $1.0 * $1.1 }
        return (row(0), row(1), row(2), shift.map { around + ($0 - around) * s })
    }
}
