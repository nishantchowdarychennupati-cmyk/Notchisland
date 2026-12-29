import CoreImage
import CoreVideo
import Metal
import MetalFX
import Vision
import VideoToolbox

/// Lifts the subject of a photo off its background, like Photos does.
enum Lift {
    static func subject(of image: CGImage) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw ConvertTrouble("No clear subject was found in it") }
        let buffer = try found.generateMaskedImage(ofInstances: found.allInstances, from: handler, croppedToInstancesExtent: true), picture = CIImage(cvPixelBuffer: buffer)
        guard let result = PictureTools.paints.brush.createCGImage(picture, from: picture.extent, format: .RGBA8, colorSpace: PictureTools.sRGB) else { throw ConvertTrouble("The subject can't be cut out") }
        return result
    }
}

/// Makes pictures bigger without making them soft. On macOS 26 with Apple silicon, Apple's own model draws the detail; elsewhere a
/// careful enlargement keeps the edges clean.
enum Enlarger {
    static func enlarge(_ image: CGImage, by times: Int, work: Work) throws -> CGImage {
        guard image.width * image.height * times * times <= 200_000_000 else { throw ConvertTrouble("That would be more than 200 megapixels") }
        if #available(macOS 26.0, *), !PictureTools.hasAlpha(image) || !PictureTools.isSeeThrough(image), let big = try? learned(image, work: work) {
            return times == 4 ? big : PictureTools.scaled(big, by: Double(image.width * times) / Double(big.width))
        }
        try work.check()
        return careful(image, by: times)
    }

    /// Lanczos, then the edges a little crisper, without halos.
    private static func careful(_ image: CGImage, by times: Int) -> CGImage {
        let source = CIImage(cgImage: image), big = source.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: times, kCIInputAspectRatioKey: 1])
        let crisp = big.applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.55, kCIInputRadiusKey: Double(times) * 0.9])
        let box = CGRect(x: 0, y: 0, width: image.width * times, height: image.height * times)
        return PictureTools.paints.brush.createCGImage(crisp, from: box, format: .RGBA8, colorSpace: PictureTools.sRGB) ?? image
    }

    @available(macOS 26.0, *)
    private static func learned(_ image: CGImage, work: Work) throws -> CGImage {
        #if arch(arm64)
        // Tiles, as the model takes pictures of up to Full HD. They overlap, so no seams show.
        let tile = 960, overlap = 32, times = 4
        guard VTSuperResolutionScalerConfiguration.isSupported, VTSuperResolutionScalerConfiguration.supportedScaleFactors.contains(times) else { throw ConvertTrouble("No model") }
        let width = min(image.width, tile), height = min(image.height, tile)
        guard width >= 64, height >= 64,
              let setup = VTSuperResolutionScalerConfiguration(frameWidth: width, frameHeight: height, scaleFactor: times, inputType: .image, usePrecomputedFlow: false, qualityPrioritization: .normal, revision: VTSuperResolutionScalerConfiguration.defaultRevision) else { throw ConvertTrouble("No model") }
        if setup.configurationModelStatus != .ready {
            // Fetched by macOS once. If that takes long, this time goes without it.
            let ended = DispatchSemaphore(value: 0)
            setup.downloadConfigurationModel { _ in ended.signal() }
            _ = ended.wait(timeout: .now() + 90)
            guard setup.configurationModelStatus == .ready else { throw ConvertTrouble("No model") }
        }
        let processor = VTFrameProcessor()
        try processor.startSession(configuration: setup)
        defer { processor.endSession() }
        func buffer(_ w: Int, _ h: Int, _ attributes: [String: Any]) throws -> CVPixelBuffer {
            var made: CVPixelBuffer?
            let format = (attributes[kCVPixelBufferPixelFormatTypeKey as String] as? [OSType])?.first ?? (attributes[kCVPixelBufferPixelFormatTypeKey as String] as? OSType) ?? kCVPixelFormatType_64RGBAHalf
            guard CVPixelBufferCreate(nil, w, h, format, attributes.merging([kCVPixelBufferIOSurfacePropertiesKey as String: [:]]) { a, _ in a } as CFDictionary, &made) == kCVReturnSuccess, let made else { throw ConvertTrouble("No room") }
            return made
        }
        let whole = CIImage(cgImage: image)
        guard let canvas = CGContext(data: nil, width: image.width * times, height: image.height * times, bitsPerComponent: 8, bytesPerRow: 0, space: PictureTools.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw ConvertTrouble("The picture is too big") }
        func starts(_ size: Int, _ part: Int) -> [Int] { size <= part ? [0] : Array(stride(from: 0, to: size - part, by: part - overlap)) + [size - part] }
        let across = starts(image.width, width), up = starts(image.height, height)
        var n = 0
        for y in up {
            for x in across {
                try work.check()
                let from = try buffer(width, height, setup.sourcePixelBufferAttributes), to = try buffer(width * times, height * times, setup.destinationPixelBufferAttributes)
                PictureTools.paints.brush.render(whole.transformed(by: CGAffineTransform(translationX: -CGFloat(x), y: -CGFloat(y))), to: from, bounds: CGRect(x: 0, y: 0, width: width, height: height), colorSpace: PictureTools.sRGB)
                guard let source = VTFrameProcessorFrame(buffer: from, presentationTimeStamp: CMTime(value: CMTimeValue(n), timescale: 1)), let destination = VTFrameProcessorFrame(buffer: to, presentationTimeStamp: CMTime(value: CMTimeValue(n), timescale: 1)),
                      let task = VTSuperResolutionScalerParameters(sourceFrame: source, previousFrame: nil, previousOutputFrame: nil, opticalFlow: nil, submissionMode: .random, destinationFrame: destination) else { throw ConvertTrouble("No model") }
                let ended = DispatchSemaphore(value: 0)
                var trouble: Error?
                processor.process(parameters: task) { _, error in trouble = error; ended.signal() }
                ended.wait()
                if let trouble { throw trouble }
                let result = CIImage(cvPixelBuffer: to)
                guard let part = PictureTools.paints.brush.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: PictureTools.sRGB) else { throw ConvertTrouble("No result") }
                // The half of the overlap that belongs to the neighbour is left to it.
                let left = x == 0 ? 0 : overlap / 2, bottom = y == 0 ? 0 : overlap / 2, box = CGRect(x: x * times, y: y * times, width: width * times, height: height * times)
                canvas.saveGState()
                canvas.clip(to: CGRect(x: (x + left) * times, y: (y + bottom) * times, width: (width - left) * times, height: (height - bottom) * times))
                canvas.draw(part, in: box)
                canvas.restoreGState()
                n += 1
                work.step(Double(n) / Double(across.count * up.count))
            }
        }
        guard let result = canvas.makeImage() else { throw ConvertTrouble("No result") }
        return result
        #else
        throw ConvertTrouble("No model")
        #endif
    }
}
