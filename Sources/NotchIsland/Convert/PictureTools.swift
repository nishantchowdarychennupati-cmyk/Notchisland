import AppKit
import CoreImage
import CWebP
import ImageIO
import UniformTypeIdentifiers

/// Something that couldn't be converted, and why, in words for the card.
struct ConvertTrouble: LocalizedError {
    let words: String
    init(_ words: String) { self.words = words }
    var errorDescription: String? { words }
}

/// Reads, changes and writes pictures with what macOS has built in.
enum PictureTools {
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    // MARK: Reading

    /// The whole picture, the right way up. `longSide`: no bigger than this, which saves a lot of time and memory.
    static func load(_ url: URL, longSide: Int? = nil) throws -> CGImage {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0, let image = image(in: source, longSide: longSide) { return image }
        // Drawings (SVG) and whatever else macOS can only draw.
        guard let drawing = NSImage(contentsOf: url), drawing.size.width > 0, drawing.size.height > 0 else { throw ConvertTrouble("The picture can't be read") }
        // Small icons are drawn big: a drawing is sharp at any size.
        let long = max(drawing.size.width, drawing.size.height), wanted = min(CGFloat(longSide ?? .max), max(long * 2, 1024)), scale = wanted / long
        guard let image = draw(width: Int(drawing.size.width * scale), height: Int(drawing.size.height * scale), alpha: true, { context, box in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            drawing.draw(in: box)
            NSGraphicsContext.restoreGraphicsState()
        }) else { throw ConvertTrouble("The picture is too big") }
        return image
    }

    static func image(in source: CGImageSource, at index: Int = 0, longSide: Int? = nil) -> CGImage? {
        let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] ?? [:]
        let width = info[kCGImagePropertyPixelWidth] as? Int ?? 0, height = info[kCGImagePropertyPixelHeight] as? Int ?? 0, long = max(width, height)
        let turn = info[kCGImagePropertyOrientation] as? Int ?? 1
        if turn == 1, longSide == nil || long <= longSide! { return CGImageSourceCreateImageAtIndex(source, index, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
        // (The way to have it turned upright, too.)
        return CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: min(longSide ?? .max, max(long, 1))
        ] as CFDictionary)
    }

    /// Width and height as you see it, without reading the whole picture.
    static func size(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (info[kCGImagePropertyOrientation] as? Int ?? 1) > 4 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Where and when it was taken and with what, for the new file. (Not which way up: that's been put right.)
    static func details(of url: URL) -> [CFString: Any] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [:] }
        var kept: [CFString: Any] = [:]
        for key in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary, kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] { kept[key] = info[key] }
        if var tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = nil
            kept[kCGImagePropertyTIFFDictionary] = tiff
        }
        return kept
    }

    static func hasAlpha(_ image: CGImage) -> Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) }

    /// Whether any part really is see-through. (Many screenshots say they could be, and aren't.)
    static func isSeeThrough(_ image: CGImage) -> Bool {
        guard hasAlpha(image) else { return false }
        // A small copy is enough to find out.
        let scale = min(1, 400 / CGFloat(max(image.width, image.height))), width = max(Int(CGFloat(image.width) * scale), 1), height = max(Int(CGFloat(image.height) * scale), 1)
        var pixels = [UInt8](repeating: 0, count: width * height)
        return pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return true }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return bytes.contains { $0 < 250 }
        }
    }

    // MARK: Drawing

    /// A new picture of that size. Colours are ordinary sRGB unless told otherwise, so it looks the same everywhere.
    static func draw(width: Int, height: Int, alpha: Bool, space: CGColorSpace = sRGB, _ paint: (CGContext, CGRect) -> Void) -> CGImage? {
        guard width > 0, height > 0, let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                                             bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { return nil }
        let box = CGRect(x: 0, y: 0, width: width, height: height)
        if !alpha { context.setFillColor(.white); context.fill(box) }
        context.interpolationQuality = .high
        paint(context, box)
        return context.makeImage()
    }

    /// Smaller, never bigger.
    static func fitted(_ image: CGImage, longSide: Int?) -> CGImage {
        guard let longSide, max(image.width, image.height) > longSide else { return image }
        return scaled(image, by: Double(longSide) / Double(max(image.width, image.height)))
    }

    static func scaled(_ image: CGImage, by factor: Double) -> CGImage {
        guard factor != 1 else { return image }
        let width = max(Int((Double(image.width) * factor).rounded()), 1), height = max(Int((Double(image.height) * factor).rounded()), 1)
        return draw(width: width, height: height, alpha: hasAlpha(image), space: image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? sRGB) { $0.draw(image, in: $1) } ?? image
    }

    /// On white, in sRGB: for formats that know neither see-through parts nor other colours.
    static func flattened(_ image: CGImage) -> CGImage {
        if !hasAlpha(image), image.colorSpace?.name == CGColorSpace.sRGB, image.bitsPerComponent == 8 { return image }
        return draw(width: image.width, height: image.height, alpha: false) { $0.draw(image, in: $1) } ?? image
    }

    static func turned(_ image: CGImage, _ id: String) -> CGImage {
        let isQuarter = id == "turn.right" || id == "turn.left", width = isQuarter ? image.height : image.width, height = isQuarter ? image.width : image.height
        return draw(width: width, height: height, alpha: hasAlpha(image), space: image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? sRGB) { context, box in
            context.interpolationQuality = .none
            switch id {
            case "turn.right": context.translateBy(x: 0, y: box.height); context.rotate(by: -.pi / 2)
            case "turn.left": context.translateBy(x: box.width, y: 0); context.rotate(by: .pi / 2)
            case "turn.half": context.translateBy(x: box.width, y: box.height); context.rotate(by: .pi)
            case "flip.across": context.translateBy(x: box.width, y: 0); context.scaleBy(x: -1, y: 1)
            case "flip.down": context.translateBy(x: 0, y: box.height); context.scaleBy(x: 1, y: -1)
            default: break
            }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        } ?? image
    }

    static func grey(_ image: CGImage) -> CGImage {
        let result = CIImage(cgImage: image).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        return context.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: sRGB) ?? image
    }

    static func square(_ image: CGImage, onWhite: Bool) -> CGImage {
        let side = max(image.width, image.height)
        return draw(width: side, height: side, alpha: !onWhite) { context, _ in
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: (side - image.width) / 2, y: (side - image.height) / 2, width: image.width, height: image.height))
        } ?? image
    }

    // MARK: Writing

    private static let types: [String: String] = [
        "jpg": "public.jpeg", "jpeg": "public.jpeg", "png": "public.png", "heic": "public.heic", "avif": "public.avif", "tiff": "public.tiff", "tif": "public.tiff", "gif": "com.compuserve.gif",
        "bmp": "com.microsoft.bmp", "icns": "com.apple.icns", "jp2": "public.jpeg-2000", "psd": "com.adobe.photoshop-image", "tga": "com.truevision.tga-image", "exr": "com.ilm.openexr-image"
    ]
    private static let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
    /// What this macOS can write, or NotchIsland by itself. (AVIF came with macOS 26.)
    static func canWrite(_ ending: String) -> Bool { types[ending].map(writable.contains) ?? ["webp", "qoi", "ppm", "hdr", "svg", "ico"].contains(ending) }

    /// The picture as a file of that format. `quality` counts for JPG, HEIC, AVIF, WebP and JP2 only.
    static func data(_ image: CGImage, as ending: String, quality: Double, details: [CFString: Any] = [:]) throws -> Data {
        switch ending {
        case "webp": return try webp(image, quality: quality)
        case "qoi": return try RarePictures.qoi(image)
        case "ppm": return try RarePictures.ppm(image)
        case "hdr": return try RarePictures.radiance(image)
        case "svg":
            let png = try data(image, as: "png", quality: 1)
            return Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(image.width)\" height=\"\(image.height)\" viewBox=\"0 0 \(image.width) \(image.height)\"><image width=\"\(image.width)\" height=\"\(image.height)\" href=\"data:image/png;base64,\(png.base64EncodedString())\"/></svg>\n".utf8)
        case "ico":
            let whole = image.width == image.height ? image : square(image, onWhite: false)
            // (macOS writes only a few of the sizes Windows and browsers ask for, so NotchIsland does it.)
            return try RarePictures.ico([16, 24, 32, 48, 64, 128, 256].compactMap { side in side <= max(whole.width, 32) || side == 256 && whole.width > 128 ? draw(width: side, height: side, alpha: true) { $0.draw(whole, in: $1) } : nil })
        case "icns": return try icon(image, as: ending, sides: [16, 32, 128, 256, 512, 1024])
        default: break
        }
        guard let type = types[ending], writable.contains(type) else { throw ConvertTrouble("This version of macOS can't write \(ending.uppercased())") }
        // Formats without see-through parts get a white background, and ordinary colours: many programs ignore others there.
        let ready = ["jpg", "jpeg", "bmp"].contains(ending) ? flattened(image) : ending == "png" && image.bitsPerComponent == 8 && image.colorSpace?.name != CGColorSpace.sRGB
            ? draw(width: image.width, height: image.height, alpha: hasAlpha(image)) { $0.draw(image, in: $1) } ?? image : image
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type as CFString, 1, nil) else { throw ConvertTrouble("The picture can't be written") }
        var options = details
        options[kCGImageDestinationLossyCompressionQuality] = quality
        if ending.hasPrefix("tif") {
            var tiff = options[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            tiff[kCGImagePropertyTIFFCompression] = 5  // LZW, without loss
            options[kCGImagePropertyTIFFDictionary] = tiff
        }
        CGImageDestinationAddImage(destination, ready, options as CFDictionary)
        guard CGImageDestinationFinalize(destination), out.length > 0 else { throw ConvertTrouble("The picture can't be written as \(ending.uppercased())") }
        return out as Data
    }

    /// Every size an icon needs, in one file. A picture that isn't square gets room around it.
    private static func icon(_ image: CGImage, as ending: String, sides: [Int]) throws -> Data {
        let whole = image.width == image.height ? image : square(image, onWhite: false), fitting = sides.filter { $0 <= max(whole.width, 256) }, out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, types[ending]! as CFString, fitting.count, nil) else { throw ConvertTrouble("The icon can't be written") }
        for side in fitting {
            guard let small = draw(width: side, height: side, alpha: true, { $0.draw(whole, in: $1) }) else { continue }
            CGImageDestinationAddImage(destination, small, nil)
        }
        guard CGImageDestinationFinalize(destination) else { throw ConvertTrouble("The icon can't be written") }
        return out as Data
    }

    private static func webp(_ image: CGImage, quality: Double) throws -> Data {
        guard image.width <= 16_383, image.height <= 16_383 else { throw ConvertTrouble("WebP pictures can be 16,383 pixels wide at most") }
        let alpha = hasAlpha(image), pixels = try Pixels(image, alpha: alpha)
        var out: UnsafeMutablePointer<UInt8>?
        let width = Int32(pixels.width), height = Int32(pixels.height), stride = Int32(pixels.width * 4), size: Int
        // (See-through pixels have to be given with their full colours.)
        if quality >= 1 { size = WebPEncodeLosslessRGBA(pixels.bytes, width, height, stride, &out) } else { size = WebPEncodeRGBA(pixels.bytes, width, height, stride, Float(quality * 100), &out) }
        guard size > 0, let out else { throw ConvertTrouble("The picture can't be written as WebP") }
        defer { WebPFree(out) }
        return Data(bytes: out, count: size)
    }

    // MARK: Moving pictures

    struct Frames {
        var images: [CGImage]
        var seconds: [Double]
    }

    /// The frames of a moving GIF, PNG, HEICS or WebP; nil for a still picture.
    static func frames(of url: URL, longSide: Int? = nil, every step: Int = 1) -> Frames? {
        guard ["gif", "png", "apng", "webp", "heics", "avif"].contains(url.pathExtension.lowercased()), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return nil }
        var all = Frames(images: [], seconds: []), carried = 0.0
        for i in 0..<count {
            let info = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [CFString: Any] ?? [:]
            var length = 0.1
            for (group, exact, rough) in [(kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime), (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime),
                                          (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime), (kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSUnclampedDelayTime, kCGImagePropertyHEICSDelayTime)] {
                if let part = info[group] as? [CFString: Any], let value = (part[exact] ?? part[rough]) as? Double, value > 0 { length = value; break }
            }
            // Browsers show frames without a proper time for a tenth of a second.
            if length < 0.011 { length = 0.1 }
            if i % step != 0 { if !all.seconds.isEmpty { all.seconds[all.seconds.count - 1] += length } else { carried += length }; continue }
            guard let image = autoreleasepool(invoking: { image(in: source, at: i, longSide: longSide) }) else { continue }
            all.images.append(image)
            all.seconds.append(length + carried)
            carried = 0
        }
        return all.images.count > 1 ? all : nil
    }

    /// A moving GIF or PNG that starts over for ever.
    static func moving(_ frames: Frames, as ending: String) throws -> Data {
        let isGIF = ending == "gif", group = isGIF ? kCGImagePropertyGIFDictionary : kCGImagePropertyPNGDictionary, out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, types[ending]! as CFString, frames.images.count, nil) else { throw ConvertTrouble("The moving picture can't be written") }
        CGImageDestinationSetProperties(destination, [group: [isGIF ? kCGImagePropertyGIFLoopCount : kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary)
        for (image, seconds) in zip(frames.images, frames.seconds) {
            CGImageDestinationAddImage(destination, image, [group: [isGIF ? kCGImagePropertyGIFDelayTime : kCGImagePropertyAPNGDelayTime: seconds, isGIF ? kCGImagePropertyGIFUnclampedDelayTime : kCGImagePropertyAPNGUnclampedDelayTime: seconds]] as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw ConvertTrouble("The moving picture can't be written") }
        return out as Data
    }

    // MARK: Smaller

    /// How good and how big each level leaves a picture (as in flipfile).
    static func squeeze(_ level: String) -> (quality: Double, longSide: Int?) {
        switch level {
        case "squeeze.light": return (0.82, nil)
        case "squeeze.balanced": return (0.72, 3200)
        case "squeeze.strong": return (0.58, 1920)
        default: return (0.40, 1280)
        }
    }

    /// The smaller picture and the ending it has then: pictures without loss become JPG, or WebP when they're see-through.
    static func smaller(_ image: CGImage, from ending: String, level: String, details: [CFString: Any] = [:]) throws -> (data: Data, ending: String) {
        let (quality, longSide) = squeeze(level), small = fitted(image, longSide: longSide), own = ending.lowercased()
        let kept = ["jpg": "jpg", "jpeg": "jpg", "heic": "heic", "heif": "heic", "webp": "webp", "avif": canWrite("avif") ? "avif" : "jpg"][own]
        if let kept { return (try data(small, as: kept, quality: quality, details: details), kept) }
        if level == "squeeze.light", ["png", "tiff", "tif", "bmp", "gif"].contains(own) { return (try data(small, as: "png", quality: 1, details: details), "png") }
        if isSeeThrough(small) { return (try data(small, as: "webp", quality: quality), "webp") }
        return (try data(small, as: "jpg", quality: quality, details: details), "jpg")
    }

    /// As good as possible in at most that many bytes: less quality first, then fewer pixels.
    static func fitting(_ image: CGImage, from ending: String, bytes limit: Int) throws -> (data: Data, ending: String) {
        let own = ending.lowercased(), kept = own == "webp" || isSeeThrough(image) ? "webp" : own == "heic" || own == "heif" ? "heic" : "jpg"
        var side = max(image.width, image.height)
        for _ in 0..<12 {
            let small = fitted(image, longSide: side)
            var best: Data?, low = 0.3, high = 0.95
            for _ in 0..<6 {
                let middle = (low + high) / 2, attempt = try data(small, as: kept, quality: middle)
                if attempt.count <= limit { best = attempt; low = middle } else { high = middle }
            }
            if let best { return (best, kept) }
            side = side * 3 / 4
            if side < 48 { break }
        }
        throw ConvertTrouble("The picture can't be made that small")
    }
}

/// The colours of a picture, four bytes for every pixel, see-through ones with their full colour.
struct Pixels {
    let width: Int
    let height: Int
    var bytes: [UInt8]

    init(_ image: CGImage, alpha: Bool) throws {
        (width, height) = (image.width, image.height)
        var all = [UInt8](repeating: 255, count: width * height * 4)
        let row = width * 4, size = (width, height)
        let ok = all.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: row, space: PictureTools.sRGB, bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { return false }
            let box = CGRect(x: 0, y: 0, width: size.0, height: size.1)
            if alpha { context.clear(box) } else { context.setFillColor(.white); context.fill(box) }
            context.draw(image, in: box)
            return true
        }
        guard ok else { throw ConvertTrouble("The picture is too big") }
        if alpha {
            all.withUnsafeMutableBufferPointer { p in
                var i = 0
                while i < p.count {
                    let a = Int(p[i + 3])
                    if a > 0 && a < 255 { for c in 0..<3 { p[i + c] = UInt8(min((Int(p[i + c]) * 255 + a / 2) / a, 255)) } }
                    i += 4
                }
            }
        } else {
            // (What stands in the fourth byte isn't said.)
            all.withUnsafeMutableBufferPointer { p in var i = 3; while i < p.count { p[i] = 255; i += 4 } }
        }
        bytes = all
    }
}
