import CoreGraphics
import Foundation

/// Picture formats macOS can't write by itself. Each is only a few lines.
enum RarePictures {
    /// Windows' icon file: every size as a bitmap that any program can read, the biggest one as a PNG.
    static func ico(_ images: [CGImage]) throws -> Data {
        var parts: [(side: Int, body: Data)] = []
        for image in images {
            guard image.width < 256 else { parts.append((0, try PictureTools.data(image, as: "png", quality: 1))); continue }
            let side = image.width, pixels = try Pixels(image, alpha: true), maskRow = (side + 31) / 32 * 4
            var body = Data()
            func put(_ value: Int, _ size: Int) { for i in 0..<size { body.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
            // (Twice as high as it is: the picture and its mask.)
            put(40, 4); put(side, 4); put(side * 2, 4); put(1, 2); put(32, 2); put(0, 4); put(side * side * 4 + maskRow * side, 4); put(0, 4); put(0, 4); put(0, 4); put(0, 4)
            var mask = Data()
            for y in stride(from: side - 1, through: 0, by: -1) {
                var bits = [UInt8](repeating: 0, count: maskRow)
                for x in 0..<side {
                    let p = (y * side + x) * 4
                    body.append(contentsOf: [pixels.bytes[p + 2], pixels.bytes[p + 1], pixels.bytes[p], pixels.bytes[p + 3]])
                    if pixels.bytes[p + 3] == 0 { bits[x / 8] |= 128 >> UInt8(x % 8) }
                }
                mask.append(contentsOf: bits)
            }
            parts.append((side, body + mask))
        }
        guard !parts.isEmpty else { throw ConvertTrouble("The icon can't be written") }
        var out = Data(), at = 6 + parts.count * 16
        func put(_ value: Int, _ size: Int) { for i in 0..<size { out.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        put(0, 2); put(1, 2); put(parts.count, 2)
        for part in parts { put(part.side, 1); put(part.side, 1); put(0, 2); put(1, 2); put(32, 2); put(part.body.count, 4); put(at, 4); at += part.body.count }
        for part in parts { out += part.body }
        return out
    }

    static func ppm(_ image: CGImage) throws -> Data { ppm(try Pixels(image, alpha: false)) }
    static func qoi(_ image: CGImage) throws -> Data { let alpha = PictureTools.hasAlpha(image); return qoi(try Pixels(image, alpha: alpha), alpha: alpha) }
    static func radiance(_ image: CGImage) throws -> Data { radiance(try Pixels(image, alpha: false)) }

    static func ppm(_ p: Pixels) -> Data {
        var out = Data("P6\n\(p.width) \(p.height)\n255\n".utf8)
        out.reserveCapacity(out.count + p.width * p.height * 3)
        for i in stride(from: 0, to: p.bytes.count, by: 4) { out.append(contentsOf: p.bytes[i..<(i + 3)]) }
        return out
    }

    /// The "Quite OK Image Format", as written down at qoiformat.org.
    static func qoi(_ p: Pixels, alpha: Bool) -> Data {
        var out: [UInt8] = Array("qoif".utf8)
        out.reserveCapacity(p.bytes.count / 2)
        for value in [p.width, p.height] { for shift in [24, 16, 8, 0] { out.append(UInt8(truncatingIfNeeded: value >> shift)) } }
        out += [alpha ? 4 : 3, 0]
        var seen = [(UInt8, UInt8, UInt8, UInt8)](repeating: (0, 0, 0, 0), count: 64), last: (UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 255), run = 0
        func close() { if run > 0 { out.append(0xC0 | UInt8(run - 1)); run = 0 } }
        for i in stride(from: 0, to: p.bytes.count, by: 4) {
            let now = (p.bytes[i], p.bytes[i + 1], p.bytes[i + 2], p.bytes[i + 3])
            if now == last { run += 1; if run == 62 { close() }; continue }
            close()
            let place = (Int(now.0) * 3 + Int(now.1) * 5 + Int(now.2) * 7 + Int(now.3) * 11) % 64
            if seen[place] == now { out.append(UInt8(place)) } else {
                seen[place] = now
                if now.3 == last.3 {
                    let r = Int(Int8(bitPattern: now.0 &- last.0)), g = Int(Int8(bitPattern: now.1 &- last.1)), b = Int(Int8(bitPattern: now.2 &- last.2)), rg = r - g, bg = b - g
                    if (-2...1).contains(r), (-2...1).contains(g), (-2...1).contains(b) { let low: Int = (g + 2) << 2 | (b + 2), high: Int = 0x40 | (r + 2) << 4; out.append(UInt8(high | low)) } else if (-32...31).contains(g), (-8...7).contains(rg), (-8...7).contains(bg) {
                        out.append(UInt8(0x80 | (g + 32)))
                        out.append(UInt8((rg + 8) << 4 | (bg + 8)))
                    } else { out += [0xFE, now.0, now.1, now.2] }
                } else { out += [0xFF, now.0, now.1, now.2, now.3] }
            }
            last = now
        }
        close()
        return Data(out + [0, 0, 0, 0, 0, 0, 0, 1])
    }

    /// Radiance HDR: light as it is, not as a screen shows it, with one exponent for all three colours.
    static func radiance(_ p: Pixels) -> Data {
        let light = (0..<256).map { v -> Float in let s = Float(v) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
        var out = Data("#?RADIANCE\nFORMAT=32-bit_rle_rgbe\n\n-Y \(p.height) +X \(p.width)\n".utf8)
        out.reserveCapacity(out.count + p.width * p.height * 4)
        for i in stride(from: 0, to: p.bytes.count, by: 4) {
            let r = light[Int(p.bytes[i])], g = light[Int(p.bytes[i + 1])], b = light[Int(p.bytes[i + 2])], most = max(r, g, b)
            guard most > 1e-32 else { out.append(contentsOf: [0, 0, 0, 0]); continue }
            let exponent = Int(most.exponent) + 1, scale = 256 / pow(2, Float(exponent))
            out.append(contentsOf: [UInt8(min(r * scale, 255)), UInt8(min(g * scale, 255)), UInt8(min(b * scale, 255)), UInt8(exponent + 128)])
        }
        return out
    }

    // MARK: Hidden details

    /// Takes everything hidden out of a JPG without touching the picture: place, camera, editing history, comments.
    /// Which way up it goes is all that's kept, and its colours. Nil when it isn't a JPG.
    static func cleaned(jpeg data: Data, orientation: Int) -> Data? {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var out: [UInt8] = [0xFF, 0xD8], at = 2
        if orientation > 1 {
            // The smallest Exif there is: one entry, the orientation.
            let exif: [UInt8] = Array("Exif\0\0MM\0*".utf8) + [0, 0, 0, 8, 0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, UInt8(orientation), 0, 0, 0, 0, 0, 0]
            out += [0xFF, 0xE1, UInt8((exif.count + 2) >> 8), UInt8((exif.count + 2) & 255)] + exif
        }
        while at + 4 <= b.count {
            guard b[at] == 0xFF else { return nil }
            let mark = b[at + 1]
            if mark == 0xFF { at += 1; continue }
            // The picture itself: all the rest, up to its end. (Phones hide a second picture or a film behind it.)
            if mark == 0xDA {
                var end = at + 2
                while end + 1 < b.count, !(b[end] == 0xFF && b[end + 1] == 0xD9) { end += 1 }
                out += b[at..<min(end + 2, b.count)]
                return Data(out)
            }
            let length = Int(b[at + 2]) << 8 | Int(b[at + 3]), next = at + 2 + length
            guard length >= 2, next <= b.count else { return nil }
            // Kept: JFIF, the colour profile and Adobe's note on how the colours are stored.
            let isProfile = mark == 0xE2 && b[(at + 4)..<next].starts(with: Array("ICC_PROFILE".utf8)), isApp = (0xE0...0xEF).contains(mark)
            if !(isApp || mark == 0xFE) || mark == 0xE0 || mark == 0xEE || isProfile { out += b[at..<next] }
            at = next
        }
        return nil
    }

    /// The same for a PNG.
    static func cleaned(png data: Data) -> Data? {
        let b = [UInt8](data)
        guard b.count > 8, Array(b[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] else { return nil }
        var out = Array(b[0..<8]), at = 8
        while at + 12 <= b.count {
            let length = Int(b[at]) << 24 | Int(b[at + 1]) << 16 | Int(b[at + 2]) << 8 | Int(b[at + 3]), next = at + 12 + length
            guard length >= 0, next <= b.count else { return nil }
            let name = String(decoding: b[(at + 4)..<(at + 8)], as: UTF8.self)
            if !["eXIf", "tEXt", "zTXt", "iTXt", "tIME"].contains(name) { out += b[at..<next] }
            at = next
            if name == "IEND" { return Data(out) }
        }
        return nil
    }
}
