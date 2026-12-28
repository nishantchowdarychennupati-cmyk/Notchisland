import AppKit
import AVFoundation
import CoreImage

/// Films and sound, with AVFoundation, and with ffmpeg for what macOS doesn't know, if you've installed it.
enum MovieTools {
    /// What's known about a film or recording.
    struct Facts {
        var seconds = 0.0
        var size = CGSize.zero
        var hasPicture = false
        var hasSound = false
        var bitsPerSecond = 0.0
    }

    /// Waits for async work on a queue of our own. (Never the main one.)
    static func wait<T>(_ work: @escaping () async throws -> T) throws -> T {
        precondition(!Thread.isMainThread)
        let ended = DispatchSemaphore(value: 0), box = Box<Result<T, Error>>()
        Task.detached(priority: .userInitiated) {
            do { box.value = .success(try await work()) } catch { box.value = .failure(error) }
            ended.signal()
        }
        ended.wait()
        return try box.value!.get()
    }
    private final class Box<T>: @unchecked Sendable { var value: T? }

    static func facts(_ url: URL) -> Facts? {
        try? wait {
            let asset = AVURLAsset(url: url), tracks = try await asset.load(.tracks), length = try await asset.load(.duration)
            var facts = Facts(seconds: length.seconds.isFinite ? length.seconds : 0)
            for track in tracks {
                if track.mediaType == .video, !facts.hasPicture {
                    let (size, turn, rate) = try await track.load(.naturalSize, .preferredTransform, .estimatedDataRate), box = CGRect(origin: .zero, size: size).applying(turn)
                    (facts.hasPicture, facts.size, facts.bitsPerSecond) = (true, CGSize(width: abs(box.width), height: abs(box.height)), Double(rate))
                }
                if track.mediaType == .audio { facts.hasSound = true }
            }
            return tracks.isEmpty ? nil : facts
        } ?? nil
    }

    // MARK: Films

    static func export(_ asset: AVAsset, preset: String, as type: AVFileType, to result: URL, work: Work) throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw ConvertTrouble("macOS can't convert this film") }
        session.outputURL = result
        session.outputFileType = type
        session.shouldOptimizeForNetworkUse = true
        let ended = DispatchSemaphore(value: 0)
        session.exportAsynchronously { ended.signal() }
        while ended.wait(timeout: .now() + 0.15) == .timedOut { work.step(Double(session.progress)); if work.isCancelled { session.cancelExport() } }
        try work.check()
        guard session.status == .completed else { throw ConvertTrouble(session.error?.localizedDescription ?? "macOS can't convert this film") }
    }

    /// Into another container. What fits as it is gets copied, in seconds and without loss.
    static func film(_ url: URL, to format: String, result: URL, work: Work) throws {
        if ["webm", "mkv", "avi", "flv"].contains(format) { return try helper(url, filmArguments(format), to: result, work: work) }
        let asset = AVURLAsset(url: url), type: AVFileType = format == "mov" ? .mov : .mp4
        guard facts(url)?.hasPicture == true else { return try helper(url, filmArguments(format), to: result, work: work) }
        // (Old codecs in a .mov don't belong in an MP4: there it's encoded again.)
        let codecs: Set<FourCharCode> = ["avc1", "avc3", "hvc1", "hev1", "mp4v"].reduce(into: []) { $0.insert(code($1)) }
        let fits = (try? wait { try await asset.loadTracks(withMediaType: .video).first?.load(.formatDescriptions).allSatisfy { codecs.contains(CMFormatDescriptionGetMediaSubType($0)) } ?? false }) ?? false
        if fits || type == .mov, (try? export(asset, preset: AVAssetExportPresetPassthrough, as: type, to: result, work: work)) != nil { return }
        try work.check()
        try? FileManager.default.removeItem(at: result)
        try export(asset, preset: AVAssetExportPresetHighestQuality, as: type, to: result, work: work)
    }

    private static func code(_ s: String) -> FourCharCode { s.utf8.reduce(0) { $0 << 8 | FourCharCode($1) } }

    static func mute(_ url: URL, to result: URL, work: Work) throws {
        let silent: AVMutableComposition = try wait {
            let asset = AVURLAsset(url: url), made = AVMutableComposition()
            guard let track = try await asset.loadTracks(withMediaType: .video).first, let new = made.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ConvertTrouble("There's no picture in it") }
            let (range, turn) = try await track.load(.timeRange, .preferredTransform)
            try new.insertTimeRange(range, of: track, at: .zero)
            new.preferredTransform = turn
            return made
        }
        try export(silent, preset: AVAssetExportPresetPassthrough, as: result.pathExtension.lowercased() == "mov" ? .mov : .mp4, to: result, work: work)
    }

    /// At most Full HD or HD. A smaller film stays the size it is.
    static func resize(_ url: URL, tall: Int, to result: URL, work: Work) throws {
        guard let facts = facts(url), facts.hasPicture else { return try helper(url, ["-vf", "scale=-2:'min(\(tall),ih)'", "-c:v", "h264_videotoolbox", "-q:v", "62", "-c:a", "aac", "-b:a", "160k"], to: result, work: work) }
        let bits: Double = tall > 720 ? 8_000_000 : 4_000_000
        try FilmEncoder(url, short: tall, bits: facts.bitsPerSecond > 0 ? min(bits, facts.bitsPerSecond) : bits, soundBits: 160_000, isMono: false, to: result, work: work).run()
    }

    /// (tallest, most kilobits, share of what it has now, sound) for every level, as in flipfile.
    static func plan(_ level: String, bits: Double) -> (short: Int, bits: Double, sound: Double, isMono: Bool) {
        let (short, most, share, sound, mono): (Int, Double, Double, Double, Bool) = ["squeeze.light": (1080, 8000, 0.7, 160, false), "squeeze.balanced": (1080, 4000, 0.45, 128, false), "squeeze.strong": (720, 1800, 0.25, 96, false)][level] ?? (480, 700, 0.12, 64, true)
        return (short, max(bits > 0 ? min(most * 1000, bits * share) : most * 1000, 150_000), sound * 1000, mono)
    }

    static func squeeze(_ url: URL, level: String, to result: URL, work: Work) throws {
        guard let facts = facts(url), facts.hasPicture else {
            let plan = plan(level, bits: 0)
            return try helper(url, ["-vf", "scale=-2:'min(\(plan.short),ih)'", "-c:v", "h264_videotoolbox", "-b:v", "\(Int(plan.bits))", "-c:a", "aac", "-b:a", "\(Int(plan.sound))"], to: result, work: work)
        }
        let plan = plan(level, bits: facts.bitsPerSecond)
        try FilmEncoder(url, short: plan.short, bits: plan.bits, soundBits: plan.sound, isMono: plan.isMono, to: result, work: work).run()
    }

    // MARK: Moving pictures

    /// The film as a GIF: twelve pictures a second, half a minute at most.
    static func gif(_ url: URL, to result: URL, work: Work) throws {
        guard let facts = facts(url), facts.hasPicture, facts.seconds > 0 else { return try helper(url, ["-t", "30", "-vf", "fps=12,scale='min(480,iw)':-2:flags=lanczos,split[a][b];[a]palettegen[p];[b][p]paletteuse"], to: result, work: work) }
        let asset = AVURLAsset(url: url), maker = AVAssetImageGenerator(asset: asset), length = min(facts.seconds, 30), count = max(Int(length * 12), 1)
        maker.appliesPreferredTrackTransform = true
        maker.maximumSize = CGSize(width: 480, height: 480)
        maker.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 60)
        maker.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 60)
        var frames = PictureTools.Frames(images: [], seconds: [])
        for i in 0..<count {
            try work.check()
            autoreleasepool {
                if let image = try? maker.copyCGImage(at: CMTime(seconds: Double(i) / 12, preferredTimescale: 600), actualTime: nil) { frames.images.append(image); frames.seconds.append(1 / 12.0) }
            }
            work.step(Double(i) / Double(count) * 0.7)
        }
        guard !frames.images.isEmpty else { throw ConvertTrouble("The film can't be read") }
        try PictureTools.moving(frames, as: "gif").write(to: result)
    }

    /// A moving picture as a film.
    static func film(of frames: PictureTools.Frames, to result: URL, work: Work) throws {
        let first = frames.images[0], width = first.width / 2 * 2, height = first.height / 2 * 2
        guard width > 0, height > 0 else { throw ConvertTrouble("The picture is too small") }
        let writer = try AVAssetWriter(outputURL: result, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
        writer.add(input)
        guard writer.startWriting() else { throw ConvertTrouble("The film can't be written") }
        writer.startSession(atSourceTime: .zero)
        var time = 0.0
        // (Short loops play three times: a second is over too quickly.)
        let total = frames.seconds.reduce(0, +), rounds = total < 3 ? 3 : 1, all = frames.images.count * rounds
        for n in 0..<all {
            try work.check()
            let i = n % frames.images.count
            try autoreleasepool {
                while !input.isReadyForMoreMediaData {
                    // (It never will be again once the writer has given up: a full disk, for instance.)
                    guard writer.status == .writing else { throw ConvertTrouble("The film can't be written") }
                    try work.check()
                    Thread.sleep(forTimeInterval: 0.005)
                }
                var buffer: CVPixelBuffer?
                guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else { throw ConvertTrouble("The film can't be written") }
                CVPixelBufferLockBaseAddress(buffer, [])
                defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
                if let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: PictureTools.sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                    let box = CGRect(x: 0, y: 0, width: width, height: height)
                    context.setFillColor(.white)
                    context.fill(box)
                    context.draw(frames.images[i], in: box)
                }
                guard adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 600)) else { throw ConvertTrouble("The film can't be written") }
            }
            time += frames.seconds[i]
            work.step(Double(n) / Double(all))
        }
        writer.endSession(atSourceTime: CMTime(seconds: time, preferredTimescale: 600))
        input.markAsFinished()
        let ended = DispatchSemaphore(value: 0)
        writer.finishWriting { ended.signal() }
        ended.wait()
        guard writer.status == .completed else { throw ConvertTrouble("The film can't be written") }
    }

    // MARK: Sound

    private static let sounds: [String: [String]] = [
        "m4a": ["-f", "m4af", "-d", "aac", "-b", "256000", "-q", "127", "-s", "2"], "alac": ["-f", "m4af", "-d", "alac"], "flac": ["-f", "flac", "-d", "flac"], "wav": ["-f", "WAVE", "-d", "LEI16"],
        "aiff": ["-f", "AIFF", "-d", "BEI16"], "caf": ["-f", "caff", "-d", "LEI16"], "aac": ["-f", "adts", "-d", "aac", "-b", "256000"]
    ]

    static func sound(_ url: URL, to format: String, result: URL, work: Work) throws {
        if ["ogg", "opus", "wma"].contains(format) { return try helper(url, soundArguments(format), to: result, work: work) }
        let folder = try DocumentTools.temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // Tags and cover come along where macOS writes them.
        if format == "m4a", FileKind(url) == .video || ["m4a", "mp3", "aac", "m4b"].contains(url.pathExtension.lowercased()),
           (try? export(AVURLAsset(url: url), preset: AVAssetExportPresetAppleM4A, as: .m4a, to: result, work: work)) != nil { return }
        try work.check()
        try? FileManager.default.removeItem(at: result)
        var source = url
        if format == "mp3" || FileKind(url) == .video || !convert(url, sounds[format] ?? [], to: result) {
            source = folder.appendingPathComponent("sound.wav")
            do { try plain(url, to: source, isForMP3: format == "mp3", work: work) } catch {
                try work.check()
                return try helper(url, soundArguments(format), to: result, work: work)
            }
            if format == "mp3" {
                let wave = try Data(contentsOf: source, options: .alwaysMapped)
                guard let (rate, channels, range) = WaveFile.read(wave), let sound = MP3Encoder.encode(wave.subdata(in: range), rate: rate, channels: channels, step: { work.step(0.5 + $0 / 2); return !work.isCancelled }) else { try work.check(); throw ConvertTrouble("The sound can't be written as MP3") }
                try sound.write(to: result)
                return try Tags(url).write(intoMP3: result)
            }
            guard convert(source, sounds[format] ?? [], to: result) else { throw ConvertTrouble("The sound can't be written as \(format.uppercased())") }
        }
        if format == "flac" { try Tags(url).write(intoFLAC: result) }
    }

    private static func convert(_ url: URL, _ arguments: [String], to result: URL) -> Bool {
        guard !arguments.isEmpty, Shell.run("/usr/bin/afconvert", arguments + [url.path, result.path], limit: 1800) else { try? FileManager.default.removeItem(at: result); return false }
        return true
    }

    /// The bare sound of anything macOS can play, as 16-bit WAV.
    static func plain(_ url: URL, to result: URL, rate: Double? = nil, channels: Int? = nil, isForMP3: Bool = false, work: Work) throws {
        let asset = AVURLAsset(url: url)
        let (track, length): (AVAssetTrack, Double) = try wait {
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw ConvertTrouble("There's no sound in it") }
            return (track, try await asset.load(.duration).seconds)
        }
        let reader = try AVAssetReader(asset: asset)
        var settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        let format = try wait { try await track.load(.formatDescriptions).first }.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
        // (More than two channels are mixed into two: that's what players expect.)
        var hertz = rate ?? format.map(\.mSampleRate).flatMap { $0 > 0 ? $0 : nil } ?? 44_100
        if isForMP3, !MP3Encoder.supports(Int(hertz)) { hertz = hertz.truncatingRemainder(dividingBy: 11_025) == 0 ? 44_100 : 48_000 }
        let wide = channels ?? min(Int(format?.mChannelsPerFrame ?? 2), 2)
        settings[AVSampleRateKey] = hertz
        settings[AVNumberOfChannelsKey] = max(wide, 1)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ConvertTrouble("The sound can't be read") }
        reader.add(output)
        guard reader.startReading() else { throw ConvertTrouble("The sound can't be read") }
        FileManager.default.createFile(atPath: result.path, contents: Data(count: 44))
        let file = try FileHandle(forWritingTo: result)
        defer { try? file.close() }
        try file.seekToEnd()
        var bytes = 0
        while let buffer = output.copyNextSampleBuffer() {
            if work.isCancelled { reader.cancelReading() }
            try work.check()
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            var data = Data(count: CMBlockBufferGetDataLength(block))
            let count = data.count
            _ = data.withUnsafeMutableBytes { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count, destination: $0.baseAddress!) }
            try file.write(contentsOf: data)
            bytes += count
            if length > 0 { work.step(CMSampleBufferGetPresentationTimeStamp(buffer).seconds / length * 0.5) }
        }
        guard reader.status == .completed, bytes > 0 else { throw ConvertTrouble("The sound can't be read") }
        try file.seek(toOffset: 0)
        try file.write(contentsOf: WaveFile.head(bytes: bytes, rate: Int(hertz), channels: max(wide, 1)))
    }

    static func squeezeSound(_ url: URL, level: String, to result: URL, work: Work) throws {
        let (bits, isMono): (Int, Bool) = ["squeeze.light": (160, false), "squeeze.balanced": (128, false), "squeeze.strong": (96, false)][level] ?? (48, true)
        let folder = try DocumentTools.temporaryFolder(), wave = folder.appendingPathComponent("sound.wav")
        defer { try? FileManager.default.removeItem(at: folder) }
        do { try plain(url, to: wave, channels: isMono ? 1 : nil, work: work) } catch {
            try work.check()
            return try helper(url, ["-vn", "-c:a", "aac", "-b:a", "\(bits)k"] + (isMono ? ["-ac", "1"] : []), to: result, work: work)
        }
        guard convert(wave, ["-f", "m4af", "-d", "aac", "-b", "\(bits * 1000)", "-q", "127", "-s", "0"], to: result) else { throw ConvertTrouble("The sound can't be written") }
    }

    // MARK: ffmpeg

    private static func filmArguments(_ format: String) -> [String] {
        switch format {
        case "webm": return ["-c:v", "libvpx-vp9", "-crf", "32", "-b:v", "0", "-row-mt", "1", "-cpu-used", "4", "-c:a", "libopus", "-b:a", "128k"]
        case "mkv": return ["-map", "0", "-c", "copy"]
        case "avi": return ["-c:v", "mpeg4", "-q:v", "4", "-c:a", "libmp3lame", "-q:a", "3"]
        case "flv": return ["-c:v", "h264_videotoolbox", "-q:v", "60", "-c:a", "aac", "-ar", "44100"]
        default: return ["-c:v", "h264_videotoolbox", "-q:v", "62", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart"]
        }
    }

    private static func soundArguments(_ format: String) -> [String] {
        ["-vn"] + (["ogg": ["-c:a", "libvorbis", "-q:a", "6"], "opus": ["-c:a", "libopus", "-b:a", "128k"], "wma": ["-c:a", "wmav2", "-b:a", "192k"], "mp3": ["-c:a", "libmp3lame", "-q:a", "2"], "flac": ["-c:a", "flac"], "wav": ["-c:a", "pcm_s16le"], "aiff": ["-c:a", "pcm_s16be"], "alac": ["-c:a", "alac"], "aac": ["-c:a", "aac", "-b:a", "256k"]][format] ?? ["-c:a", "aac", "-b:a", "256k"])
    }

    private static func helper(_ url: URL, _ arguments: [String], to result: URL, work: Work) throws {
        guard let tool = Shell.ffmpeg else { throw ConvertTrouble("macOS can't do this with \(url.pathExtension.uppercased()) files by itself. With ffmpeg installed (free), NotchIsland can") }
        var length = 0.0
        let ok = Shell.run(tool.path, ["-hide_banner", "-nostdin", "-y", "-i", url.path] + arguments + [result.path], limit: 7200, isCancelled: { work.isCancelled }) { words in
            func time(after mark: String) -> Double? { words.range(of: mark, options: .backwards).flatMap { Subtitles.seconds(String(words[$0.upperBound...].prefix(11))) } }
            if let all = time(after: "Duration: ") { length = all }
            if length > 0, let now = time(after: "time=") { work.step(now / length) }
        }
        try work.check()
        guard ok else { try? FileManager.default.removeItem(at: result); throw ConvertTrouble("ffmpeg couldn't convert it") }
    }
}

enum WaveFile {
    static func head(bytes: Int, rate: Int, channels: Int) -> Data {
        var out = Data("RIFF".utf8)
        func put(_ value: Int, _ size: Int) { for i in 0..<size { out.append(UInt8(truncatingIfNeeded: value >> (8 * i))) } }
        put(36 + bytes, 4); out += "WAVEfmt ".utf8; put(16, 4); put(1, 2); put(channels, 2); put(rate, 4); put(rate * channels * 2, 4); put(channels * 2, 2); put(16, 2); out += "data".utf8; put(bytes, 4)
        return out
    }

    /// Rate, channels and where the sound starts and ends.
    static func read(_ data: Data) -> (rate: Int, channels: Int, range: Range<Int>)? {
        let b = data.prefix(4096)
        func number(_ i: Int, _ n: Int) -> Int { (0..<n).reduce(0) { $0 | Int(b[b.startIndex + i + $1]) << (8 * $1) } }
        guard b.count >= 44, String(decoding: b.prefix(4), as: UTF8.self) == "RIFF" else { return nil }
        var at = 12, rate = 0, channels = 0
        while at + 8 <= b.count {
            let name = String(decoding: b[(b.startIndex + at)..<(b.startIndex + at + 4)], as: UTF8.self), size = number(at + 4, 4)
            if name == "fmt ", at + 24 <= b.count { (channels, rate) = (number(at + 10, 2), number(at + 12, 4)) }
            if name == "data" { return rate > 0 && channels > 0 ? (rate, channels, (at + 8)..<min(at + 8 + size, data.count)) : nil }
            at += 8 + size + size % 2
        }
        return nil
    }
}

/// Encodes a film again: H.264 and AAC, at a size and data rate of your choosing. The Mac's own encoder does the work.
final class FilmEncoder {
    private let url: URL, short: Int, bits: Double, soundBits: Double, isMono: Bool, result: URL, work: Work

    /// `short`: the most pixels the shorter side may have, so upright films stay upright.
    init(_ url: URL, short: Int, bits: Double, soundBits: Double, isMono: Bool, to result: URL, work: Work) {
        (self.url, self.short, self.bits, self.soundBits, self.isMono, self.result, self.work) = (url, short, bits, soundBits, isMono, result, work)
    }

    func run() throws {
        let asset = AVURLAsset(url: url)
        let (picture, sound, length, size, turn, isHDR): (AVAssetTrack, AVAssetTrack?, Double, CGSize, CGAffineTransform, Bool) = try MovieTools.wait {
            guard let picture = try await asset.loadTracks(withMediaType: .video).first else { throw ConvertTrouble("There's no picture in it") }
            let (size, turn, kinds) = try await picture.load(.naturalSize, .preferredTransform, .mediaCharacteristics)
            return (picture, try? await asset.loadTracks(withMediaType: .audio).first, try await asset.load(.duration).seconds, size, turn, kinds.contains(.containsHDRVideo))
        }
        let reader = try AVAssetReader(asset: asset), writer = try AVAssetWriter(outputURL: result, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let pixels = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        let from: AVAssetReaderOutput, shown: CGSize
        if isHDR {
            // Films in HDR, as iPhones make them, get ordinary colours here. Without that they'd look grey.
            let plain = try MovieTools.wait { try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset) }
            (plain.colorPrimaries, plain.colorTransferFunction, plain.colorYCbCrMatrix) = (AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrix_ITU_R_709_2)
            let output = AVAssetReaderVideoCompositionOutput(videoTracks: [picture], videoSettings: pixels)
            output.videoComposition = plain
            // (It comes out the right way up already.)
            (from, shown) = (output, plain.renderSize)
        } else { (from, shown) = (AVAssetReaderTrackOutput(track: picture, outputSettings: pixels), size) }
        from.alwaysCopiesSampleData = false
        let scale = min(1, Double(short) / Double(max(min(shown.width, shown.height), 1))), width = max(Int((shown.width * scale / 2).rounded()) * 2, 2), height = max(Int((shown.height * scale / 2).rounded()) * 2, 2)
        let to = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height, AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(bits), AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel, AVVideoMaxKeyFrameIntervalDurationKey: 4]
        ])
        if !isHDR { to.transform = turn }
        guard reader.canAdd(from), writer.canAdd(to) else { throw ConvertTrouble("macOS can't convert this film") }
        reader.add(from)
        writer.add(to)
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(from, to)]
        if let sound {
            // (Surround sound is mixed while it's read.)
            let out = AVAssetReaderTrackOutput(track: sound, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: isMono ? 1 : 2, AVSampleRateKey: 44_100, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: isMono ? 1 : 2, AVSampleRateKey: 44_100, AVEncoderBitRateKey: Int(soundBits)])
            if reader.canAdd(out), writer.canAdd(input) { reader.add(out); writer.add(input); pairs.append((out, input)) }
        }
        guard reader.startReading(), writer.startWriting() else { throw ConvertTrouble("macOS can't convert this film") }
        writer.startSession(atSourceTime: .zero)
        let group = DispatchGroup(), ends = Ends(pairs.count, group)
        for (i, (out, input)) in pairs.enumerated() {
            group.enter()
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "notchisland.film.\(i)")) { [work] in
                while input.isReadyForMoreMediaData, !ends.isOver(i) {
                    guard !work.isCancelled, let buffer = out.copyNextSampleBuffer(), input.append(buffer) else {
                        if writer.status == .writing { input.markAsFinished() }
                        return ends.end(i)
                    }
                    if i == 0, length > 0 { work.step(CMSampleBufferGetPresentationTimeStamp(buffer).seconds / length) }
                }
            }
        }
        // A writer that has given up never asks for more, so somebody has to look.
        while group.wait(timeout: .now() + 0.3) == .timedOut {
            if writer.status != .writing || reader.status == .failed || work.isCancelled { pairs.indices.forEach(ends.end) }
        }
        if work.isCancelled || reader.status == .failed || writer.status != .writing {
            reader.cancelReading()
            writer.cancelWriting()
            try work.check()
            throw ConvertTrouble(writer.status == .failed ? writer.error?.localizedDescription ?? "The film can't be written" : "The film can't be read to its end")
        }
        let ended = DispatchSemaphore(value: 0)
        writer.finishWriting { ended.signal() }
        ended.wait()
        guard writer.status == .completed else { throw ConvertTrouble("The film can't be written") }
    }

    /// Picture and sound each come to their end once, whoever says so first.
    private final class Ends {
        private let lock = NSLock(), group: DispatchGroup
        private var over: [Bool]
        init(_ count: Int, _ group: DispatchGroup) { (over, self.group) = (Array(repeating: false, count: count), group) }
        func isOver(_ i: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return over[i] }
        func end(_ i: Int) {
            lock.lock()
            let was = over[i]
            over[i] = true
            lock.unlock()
            if !was { group.leave() }
        }
    }
}

/// Title, artist, album and cover of a song, for files macOS writes without them.
struct Tags {
    var title = "", artist = "", album = "", cover: Data?

    init(_ url: URL) {
        let items = (try? MovieTools.wait { try await AVURLAsset(url: url).load(.commonMetadata) }) ?? []
        func value(_ key: AVMetadataIdentifier) -> AVMetadataItem? { AVMetadataItem.metadataItems(from: items, filteredByIdentifier: key).first }
        func text(_ key: AVMetadataIdentifier) -> String { value(key).flatMap { item in (try? MovieTools.wait { try await item.load(.stringValue) }) ?? nil } ?? "" }
        (title, artist, album) = (text(.commonIdentifierTitle), text(.commonIdentifierArtist), text(.commonIdentifierAlbumName))
        cover = value(.commonIdentifierArtwork).flatMap { item in (try? MovieTools.wait { try await item.load(.dataValue) }) ?? nil }
    }

    init(title: String, artist: String, album: String, cover: Data?) { (self.title, self.artist, self.album, self.cover) = (title, artist, album, cover) }

    var isEmpty: Bool { title.isEmpty && artist.isEmpty && album.isEmpty && cover == nil }
    private var coverType: String { cover?.starts(with: [0x89, 0x50]) == true ? "image/png" : "image/jpeg" }

    func write(intoMP3 url: URL) throws { if !isEmpty { try (id3() + Data(contentsOf: url)).write(to: url) } }

    /// ID3v2.3, which every player reads.
    func id3() -> Data {
        var frames = Data()
        func put(_ name: String, _ body: Data) { frames += name.utf8; frames += [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: body.count >> $0) }; frames += [0, 0]; frames += body }
        for (name, words) in [("TIT2", title), ("TPE1", artist), ("TALB", album)] where !words.isEmpty { put(name, Data([1, 0xFF, 0xFE]) + words.utf16.reduce(into: Data()) { $0 += [UInt8($1 & 255), UInt8($1 >> 8)] }) }
        if let cover { put("APIC", Data([0]) + coverType.utf8 + [0, 3, 0] + cover) }
        // (Seven bits in every byte, so that no player takes it for sound.)
        return Data("ID3".utf8) + [3, 0, 0] + [21, 14, 7, 0].map { UInt8(truncatingIfNeeded: frames.count >> $0) & 127 } + frames
    }

    func write(intoFLAC url: URL) throws { if !isEmpty, let new = flac(try Data(contentsOf: url)) { try new.write(to: url) } }

    /// Behind the first block, which has to stay the first.
    func flac(_ data: Data) -> Data? {
        let b = [UInt8](data.prefix(8))
        guard b.count == 8, Array(b[0..<4]) == Array("fLaC".utf8) else { return nil }
        let first = 8 + (Int(b[5]) << 16 | Int(b[6]) << 8 | Int(b[7])), isLast = b[4] & 128 != 0
        guard first <= data.count else { return nil }
        func little(_ n: Int) -> Data { Data([0, 8, 16, 24].map { UInt8(truncatingIfNeeded: n >> $0) }) }
        func big(_ n: Int) -> Data { Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: n >> $0) }) }
        let named: [(String, String)] = [("TITLE", title), ("ARTIST", artist), ("ALBUM", album)]
        let words: [Data] = named.filter { !$0.1.isEmpty }.map { Data("\($0.0)=\($0.1)".utf8) }
        var notes = little(11)
        notes += Data("NotchIsland".utf8)
        notes += little(words.count)
        for word in words { notes += little(word.count); notes += word }
        var blocks: [(UInt8, Data)] = [(4, notes)]
        if let cover {
            // A front cover: its type, no words about it, and four sizes left open.
            var picture = big(3)
            picture += big(coverType.utf8.count)
            picture += Data(coverType.utf8)
            for _ in 0..<5 { picture += big(0) }
            picture += big(cover.count)
            picture += cover
            blocks.append((6, picture))
        }
        var out = data.prefix(first)
        out[out.startIndex + 4] = b[4] & 127
        for (i, block) in blocks.enumerated() where block.1.count < 1 << 24 {
            out.append(block.0 | (isLast && i == blocks.count - 1 ? 128 : 0))
            out += big(block.1.count).dropFirst()
            out += block.1
        }
        return out + data.dropFirst(first)
    }
}
