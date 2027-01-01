import AppKit
import SwiftUI

/// Draws marks on a picture, the same way on screen and into the file.
struct MarkPainter {
    /// How big the whole picture is drawn: points on screen, pixels in the file.
    let frame: CGSize

    enum Piece {
        case fill(CGPath, NSColor)
        case line(CGPath, CGFloat, NSColor)
        /// From that corner, so many times as big.
        case words(NSAttributedString, CGPoint, CGFloat)
    }

    /// A marker lets this much of its colour through.
    static let tint = 0.55

    // MARK: What a mark consists of

    func pieces(of mark: Mark, number: Int) -> [Piece] {
        let at = mark.spots(in: frame), ink = mark.ink.color, line = mark.line(in: frame), box = mark.span(in: frame)
        guard let first = at.first else { return [] }
        switch mark.kind {
        case .arrow: return at.count > 1 ? [.fill(Self.rounded(Mark.arrow(from: first, to: at[1], line: line)), ink)] : []
        case .box:
            let path = Self.box(box, min(line * 2.2, min(box.width, box.height) / 2))
            return [mark.isFilled ? .fill(path, ink) : .line(path, line, ink)]
        case .oval:
            let path = CGPath(ellipseIn: box, transform: nil)
            return [mark.isFilled ? .fill(path, ink) : .line(path, line, ink)]
        case .pen, .marker: return [.line(Self.smooth(at), line, ink)]
        case .words:
            let letter = mark.letter(in: frame), scale = letter / CGFloat(mark.typedAt), text = Self.text(mark.words, CGFloat(mark.typedAt), mark), size = Self.size(of: text)
            let corner = CGPoint(x: first.x - size.width * scale / 2, y: first.y - size.height * scale / 2), words = Piece.words(text, corner, scale)
            guard mark.isFilled else { return [words] }
            return [.fill(Self.label(CGRect(x: corner.x, y: corner.y, width: size.width * scale, height: size.height * scale), letter: letter), ink), words]
        case .step:
            let disc = mark.disc(in: frame), size: CGFloat = 40, font = Self.font(size, .bold), scale = disc / size * (number > 9 ? 0.46 : 0.56)
            let text = NSAttributedString(string: "\(number)", attributes: [.font: font, .foregroundColor: mark.ink.onIt]), width = text.size().width
            func circle(_ wide: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: first.x - wide / 2, y: first.y - wide / 2, width: wide, height: wide), transform: nil) }
            // (A digit is as high as a capital letter: that's what's put in the middle, not the whole line.)
            return [.fill(circle(disc), mark.ink == .white ? NSColor(white: 0.78, alpha: 1) : .white), .fill(circle(disc * 0.87), ink),
                    .words(text, CGPoint(x: first.x - width * scale / 2, y: first.y - (font.ascender - font.capHeight / 2) * scale), scale)]
        case .hide: return []
        }
    }

    /// How much room the words of a mark take, without their label.
    func words(of mark: Mark) -> CGSize {
        let scale = mark.letter(in: frame) / CGFloat(mark.typedAt), size = Self.size(of: Self.text(mark.words.isEmpty ? " " : mark.words, CGFloat(mark.typedAt), mark))
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    /// The same with it.
    func room(of mark: Mark) -> CGSize {
        let size = words(of: mark)
        return mark.isFilled ? Self.label(CGRect(origin: .zero, size: size), letter: mark.letter(in: frame)).boundingBox.size : size
    }

    /// Everything that's drawn of it, without its shadow.
    func bounds(of mark: Mark) -> CGRect {
        let box = mark.span(in: frame), line = mark.line(in: frame)
        func around(_ size: CGSize) -> CGRect { CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height) }
        switch mark.kind {
        case .arrow: return box.insetBy(dx: -line * 2.4, dy: -line * 2.4)
        case .words: return around(room(of: mark))
        case .step: return around(CGSize(width: mark.disc(in: frame), height: mark.disc(in: frame)))
        case .hide: return box
        default: return box.insetBy(dx: -line / 2 - 1, dy: -line / 2 - 1)
        }
    }

    /// A soft shadow lifts it off the picture, so that it's seen on any colour. Not for what's drawn by hand or hidden.
    func shadow(of mark: Mark) -> (radius: CGFloat, drop: CGFloat, strength: Double)? {
        switch mark.kind {
        case .arrow, .box, .oval: let line = mark.line(in: frame); return (line * 0.6, line * 0.3, 0.38)
        case .words: let letter = mark.letter(in: frame); return (letter * 0.09, letter * 0.04, mark.isFilled ? 0.35 : 0.5)
        case .step: let disc = mark.disc(in: frame); return (disc * 0.07, disc * 0.04, 0.4)
        case .pen, .marker, .hide: return nil
        }
    }

    // MARK: On screen

    func draw(_ mark: Mark, number: Int, in context: GraphicsContext) {
        for piece in pieces(of: mark, number: number) {
            switch piece {
            case .fill(let path, let color): context.fill(Path(path), with: .color(Color(nsColor: color)))
            case .line(let path, let width, let color): context.stroke(Path(path), with: .color(Color(nsColor: color)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            case .words(let text, let corner, let scale): context.withCGContext { Self.write(text, corner, scale, $0) }
            }
        }
    }

    // MARK: Into the file

    /// All of them, on a picture that's just been drawn there. (The context counts from the bottom left, as usual.)
    static func paint(_ marks: [Mark], on image: CGImage, in context: CGContext, _ box: CGRect) {
        let painter = MarkPainter(frame: box.size), pixels = PixelSource(image)
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: box.minX, y: box.maxY)
        context.scaleBy(x: 1, y: -1)
        for mark in marks.layered {
            context.saveGState()
            if mark.kind == .hide {
                let side = Squares.side(for: mark, in: box.size)
                if let tiles = pixels?.tiles(side: side) {
                    let area = mark.span(in: box.size), whole = CGSize(width: CGFloat(tiles.squares.columns) * CGFloat(side), height: CGFloat(tiles.squares.rows) * CGFloat(side))
                    context.addPath(Self.box(area, Self.round(area)))
                    context.clip()
                    // In place of what was there, not over it: nothing may shine through.
                    context.setBlendMode(.copy)
                    context.interpolationQuality = .none
                    context.translateBy(x: 0, y: whole.height)
                    context.scaleBy(x: 1, y: -1)
                    context.draw(tiles.image, in: CGRect(origin: .zero, size: whole))
                } else {
                    context.setFillColor(.black)
                    context.fill(mark.span(in: box.size))
                }
            } else {
                let shadow = painter.shadow(of: mark)
                if let shadow {
                    // (Shadows know nothing of turned or scaled contexts: where they fall is worked out here.)
                    let t = context.ctm
                    context.setShadow(offset: CGSize(width: t.c * shadow.drop, height: t.d * shadow.drop), blur: shadow.radius * 2 * hypot(t.a, t.b), color: CGColor(gray: 0, alpha: shadow.strength))
                    context.beginTransparencyLayer(auxiliaryInfo: nil)
                }
                if mark.kind == .marker {
                    context.setBlendMode(mark.isOnDark ? .screen : .multiply)
                    context.setAlpha(tint)
                }
                for piece in painter.pieces(of: mark, number: marks.number(of: mark.id)) {
                    switch piece {
                    case .fill(let path, let color): context.setFillColor(color.cgColor); context.addPath(path); context.fillPath()
                    case .line(let path, let width, let color):
                        context.setStrokeColor(color.cgColor)
                        context.setLineWidth(width)
                        context.setLineCap(.round)
                        context.setLineJoin(.round)
                        context.addPath(path)
                        context.strokePath()
                    case .words(let text, let corner, let scale): write(text, corner, scale, context)
                    }
                }
                if shadow != nil { context.endTransparencyLayer() }
            }
            context.restoreGState()
        }
    }

    // MARK: Shapes

    /// A hidden place has corners only a little round: what's in them should be hidden, too.
    static func round(_ area: CGRect) -> CGFloat { min(area.width, area.height) * 0.04 }

    static func box(_ box: CGRect, _ round: CGFloat) -> CGPath { Path(roundedRect: box, cornerRadius: max(round, 0), style: .continuous).cgPath }

    private static func label(_ words: CGRect, letter: CGFloat) -> CGPath { box(words.insetBy(dx: -letter * 0.42, dy: -letter * 0.2), letter * 0.4) }

    private static func rounded(_ corners: [(point: CGPoint, round: CGFloat)]) -> CGPath {
        let path = CGMutablePath()
        guard let first = corners.first?.point, let last = corners.last?.point else { return path }
        path.move(to: CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2))
        for (i, corner) in corners.enumerated() { path.addArc(tangent1End: corner.point, tangent2End: corners[(i + 1) % corners.count].point, radius: corner.round) }
        path.closeSubpath()
        return path
    }

    /// Through the middle between every two points, bent towards them: a hand never draws corners.
    private static func smooth(_ at: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = at.first, let last = at.last else { return path }
        path.move(to: first)
        for i in at.indices.dropFirst().dropLast() { path.addQuadCurve(to: CGPoint(x: (at[i].x + at[i + 1].x) / 2, y: (at[i].y + at[i + 1].y) / 2), control: at[i]) }
        // (Just a click is a dot.)
        path.addLine(to: at.count == 1 ? CGPoint(x: last.x + 0.01, y: last.y) : last)
        return path
    }

    // MARK: Words

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont {
        let plain = NSFont.systemFont(ofSize: size, weight: weight)
        return plain.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? plain
    }

    static func text(_ words: String, _ size: CGFloat, _ mark: Mark) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [.font: font(size), .foregroundColor: mark.isFilled ? mark.ink.onIt : mark.ink.color])
    }

    private static func size(of text: NSAttributedString) -> CGSize {
        text.boundingRect(with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]).size
    }

    private static func write(_ text: NSAttributedString, _ corner: CGPoint, _ scale: CGFloat, _ context: CGContext) {
        let size = size(of: text), before = NSGraphicsContext.current
        context.saveGState()
        context.translateBy(x: corner.x, y: corner.y)
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        text.draw(with: CGRect(x: 0, y: 0, width: size.width + 4, height: size.height + 4), options: [.usesLineFragmentOrigin])
        NSGraphicsContext.current = before
        context.restoreGState()
    }
}

extension Mark.Ink {
    var color: NSColor {
        switch self {
        case .red: return NSColor(srgbRed: 1, green: 0.23, blue: 0.19, alpha: 1)
        case .orange: return NSColor(srgbRed: 1, green: 0.58, blue: 0, alpha: 1)
        case .yellow: return NSColor(srgbRed: 1, green: 0.8, blue: 0, alpha: 1)
        case .green: return NSColor(srgbRed: 0.16, green: 0.74, blue: 0.33, alpha: 1)
        case .blue: return NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
        case .black: return NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)
        case .white: return NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        }
    }
    /// What's written on it.
    var onIt: NSColor { self == .yellow || self == .white ? NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1) : NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1) }
}

/// The pixels of a picture, read once, and the squares made of them.
final class PixelSource {
    struct Tiles { let squares: Squares, image: CGImage }
    private let context: CGContext
    private let size: (width: Int, height: Int)
    private var made: [Int: Tiles] = [:]

    init?(_ image: CGImage) {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: PictureTools.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.context = context
        size = (image.width, image.height)
    }

    /// `side` in pixels of the picture.
    func tiles(side: Double) -> Tiles? {
        let key = Int(side * 100)
        if let done = made[key] { return done }
        guard let data = context.data else { return nil }
        let squares = Squares(data.assumingMemoryBound(to: UInt8.self), width: size.width, height: size.height, rowBytes: context.bytesPerRow, side: side)
        guard let provider = CGDataProvider(data: Data(squares.bytes) as CFData),
              let image = CGImage(width: squares.columns, height: squares.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: squares.columns * 4, space: PictureTools.sRGB,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        let tiles = Tiles(squares: squares, image: image)
        made[key] = tiles
        return tiles
    }
}
