import AppKit
import AVFoundation
import CoreImage
import Speech
import UniformTypeIdentifiers
import Vision

/// Per-file actions for the shelf and the floating basket: Quick Look, Share, Rename, Copy Text (OCR),
/// Remove Background, Convert, Unzip, Compress Video. Results land next to the original (or in the
/// shelf's folder) and are added to the shelf.
enum FileTools {
    static func isImage(_ url: URL) -> Bool { contentType(of: url)?.conforms(to: .image) ?? false }
    static func isVideo(_ url: URL) -> Bool { contentType(of: url)?.conforms(to: .movie) ?? false }
    static func isArchive(_ url: URL) -> Bool { url.pathExtension.lowercased() == "zip" }
    static func isAudio(_ url: URL) -> Bool { contentType(of: url)?.conforms(to: .audio) ?? false }

    /// From the file's extension when it has one: menus ask this for every file on each redraw, which is
    /// too often to read the disk.
    private static func contentType(of url: URL) -> UTType? {
        if !url.pathExtension.isEmpty { return UTType(filenameExtension: url.pathExtension) }
        return url.hasDirectoryPath ? .folder : (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
    }

    // MARK: Look & share

    /// Opens the system Quick Look preview (space-bar preview) for the files.
    static func quickLook(_ urls: [URL]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        p.arguments = ["-p"] + urls.map(\.path)
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        // qlmanage opens its window behind other apps; bring it forward.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.quicklook.qlmanage").first?.activate()
        }
    }

    /// The system share menu, opened at the pointer. The list of services is only looked up here, on
    /// click: asking for it while drawing a file's right-click menu held up the whole shelf.
    static func share(_ urls: [URL]) {
        let mouse = NSEvent.mouseLocation
        guard !urls.isEmpty,
              let window = NSApp.windows.first(where: { $0.isVisible && $0.alphaValue > 0 && !$0.ignoresMouseEvents && $0.frame.contains(mouse) })
                ?? NSApp.windows.first(where: \.isVisible),
              let view = window.contentView else { return }
        let local = view.convert(window.convertPoint(fromScreen: mouse), from: nil)
        let picker = NSSharingServicePicker(items: urls)
        // Let the right-click menu finish closing first.
        DispatchQueue.main.async {
            picker.show(relativeTo: NSRect(x: local.x, y: local.y, width: 1, height: 1), of: view, preferredEdge: .minY)
        }
    }

    // MARK: Rename

    /// Asks for a new name and renames the file in place. Returns the new URL.
    static func rename(_ url: URL) -> URL? {
        let alert = NSAlert()
        alert.messageText = "Rename"
        alert.informativeText = url.lastPathComponent
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = url.lastPathComponent
        alert.accessoryView = field
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        // Select the name without its extension, like Finder.
        DispatchQueue.main.async {
            let base = (url.lastPathComponent as NSString).deletingPathExtension
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: (base as NSString).length)
        }
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-")
        guard !name.isEmpty, name != url.lastPathComponent else { return nil }
        let destination = DropAction.unique(url.deletingLastPathComponent().appendingPathComponent(name))
        do {
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        } catch {
            NSSound.beep()
            return nil
        }
    }

    // MARK: Text from images

    /// Copies the text found in an image (Live Text) to the clipboard. Calls back with the character count.
    static func copyText(from url: URL, done: @escaping (Int) -> Void) {
        DropAction.run({ () -> String in
            guard let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }, then: { text in
            if !text.isEmpty {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            done(text.count)
        })
    }

    // MARK: Remove background

    /// Lifts the subject out of a photo (like "Copy Subject" in Photos) and saves it as a transparent PNG.
    static func removeBackground(_ url: URL, shelf: ShelfStore, done: @escaping (Bool) -> Void) {
        DropAction.run({ () -> URL? in
            guard let image = NSImage(contentsOf: url),
                  let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cg, options: [:])
            guard (try? handler.perform([request])) != nil,
                  let result = request.results?.first,
                  let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
            else { return nil }
            let ci = CIImage(cvPixelBuffer: buffer)
            let context = CIContext()
            let name = url.deletingPathExtension().lastPathComponent + " (cutout)"
            let destination = DropAction.unique(DropAction.outputFolder(for: url).appendingPathComponent(name).appendingPathExtension("png"))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  (try? context.writePNGRepresentation(of: ci, to: destination, format: .RGBA8, colorSpace: space)) != nil
            else { return nil }
            return destination
        }, then: { result in
            if let result { shelf.add([result]) }
            done(result != nil)
        })
    }

    // MARK: Convert

    enum ImageFormat: String, CaseIterable, Identifiable {
        case png, jpeg, heic, tiff, pdf
        var id: Self { self }
        var title: String { rawValue == "jpeg" ? "JPEG" : rawValue.uppercased() }
        var ext: String { self == .jpeg ? "jpg" : rawValue }
    }

    static func convert(_ urls: [URL], to format: ImageFormat, shelf: ShelfStore) {
        DropAction.run({
            urls.compactMap { url -> URL? in
                guard url.pathExtension.lowercased() != format.ext else { return nil }
                let destination = DropAction.unique(DropAction.outputFolder(for: url)
                    .appendingPathComponent(url.deletingPathExtension().lastPathComponent).appendingPathExtension(format.ext))
                return DropAction.tool("/usr/bin/sips", ["-s", "format", format.rawValue, url.path, "--out", destination.path]) ? destination : nil
            }
        }, then: { DropAction.finish($0, shelf: shelf) })
    }

    /// Shrinks images so the long side is at most `pixels` (keeps the original).
    static func resize(_ urls: [URL], maxPixels: Int, shelf: ShelfStore) {
        DropAction.run({
            urls.compactMap { url -> URL? in
                let destination = DropAction.unique(DropAction.outputFolder(for: url)
                    .appendingPathComponent(url.deletingPathExtension().lastPathComponent + " (\(maxPixels)px)")
                    .appendingPathExtension(url.pathExtension))
                return DropAction.tool("/usr/bin/sips", ["-Z", String(maxPixels), url.path, "--out", destination.path]) ? destination : nil
            }
        }, then: { DropAction.finish($0, shelf: shelf) })
    }

    // MARK: Archives

    static func unzip(_ url: URL, shelf: ShelfStore) {
        DropAction.run({ () -> URL? in
            let destination = DropAction.unique(DropAction.outputFolder(for: url).appendingPathComponent(url.deletingPathExtension().lastPathComponent))
            try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            return DropAction.tool("/usr/bin/ditto", ["-x", "-k", url.path, destination.path]) ? destination : nil
        }, then: { DropAction.finish([$0], shelf: shelf) })
    }

    // MARK: Video

    enum VideoQuality: String, CaseIterable, Identifiable {
        case p1080, p720, p540
        var id: Self { self }
        var title: String {
            switch self {
            case .p1080: return "1080p"
            case .p720: return "720p (smaller)"
            case .p540: return "540p (smallest)"
            }
        }
        var preset: String {
            switch self {
            case .p1080: return AVAssetExportPreset1920x1080
            case .p720: return AVAssetExportPreset1280x720
            case .p540: return AVAssetExportPreset960x540
            }
        }
    }

    /// Re-encodes a video to a smaller MP4 for sharing. Calls back with the new file (or nil).
    static func compressVideo(_ url: URL, quality: VideoQuality, shelf: ShelfStore, done: @escaping (URL?) -> Void) {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: quality.preset) else { return done(nil) }
        let destination = DropAction.unique(DropAction.outputFolder(for: url)
            .appendingPathComponent(url.deletingPathExtension().lastPathComponent + " (\(quality.rawValue.dropFirst())p)")
            .appendingPathExtension("mp4"))
        session.outputURL = destination
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.exportAsynchronously {
            let ok = session.status == .completed
            DispatchQueue.main.async {
                if ok { DropAction.finish([destination], shelf: shelf) }
                done(ok ? destination : nil)
            }
        }
    }

    // MARK: Transcribe

    /// Turns speech in an audio or video file into text (on-device when the Mac supports it). The text
    /// is copied and saved as a .txt next to the file, which is added to the shelf.
    static func transcribe(_ url: URL, shelf: ShelfStore, done: @escaping (Int?) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                guard status == .authorized, let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else { return done(nil) }
                let request = SFSpeechURLRecognitionRequest(url: url)
                request.shouldReportPartialResults = false
                if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
                request.addsPunctuation = true
                var finished = false
                recognizer.recognitionTask(with: request) { result, error in
                    guard !finished else { return }
                    if let result, result.isFinal {
                        finished = true
                        let text = result.bestTranscription.formattedString
                        let destination = DropAction.unique(DropAction.outputFolder(for: url)
                            .appendingPathComponent(url.deletingPathExtension().lastPathComponent + " (transcript)")
                            .appendingPathExtension("txt"))
                        try? text.write(to: destination, atomically: true, encoding: .utf8)
                        DispatchQueue.main.async {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            shelf.add([destination])
                            done(text.count)
                        }
                    } else if error != nil {
                        finished = true
                        DispatchQueue.main.async { done(nil) }
                    }
                }
            }
        }
    }

    // MARK: Target size

    /// Re-encodes a video so the result lands just under `megabytes` (for Discord, email, WhatsApp…).
    /// Picks the bitrate from the length, and a smaller frame size when the bitrate gets low.
    static func compressVideo(_ url: URL, toMegabytes megabytes: Double, shelf: ShelfStore, done: @escaping (URL?) -> Void) {
        Task.detached(priority: .userInitiated) {
            let video = await VideoFacts(url)
            // (On a thread of its own: it waits for the encoder.)
            DispatchQueue.global(qos: .userInitiated).async {
                let result = video.flatMap { TargetSizeEncoder(source: url, megabytes: megabytes, video: $0).run() }
                DispatchQueue.main.async {
                    if let result { DropAction.finish([result], shelf: shelf) }
                    done(result)
                }
            }
        }
    }

    // MARK: Quickshare

    /// Uploads a file (folders are zipped first) to 0x0.st and copies the link. The link is public:
    /// anyone who has it can download the file, so the menu asks first.
    static func quickshare(_ url: URL, done: @escaping (URL?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var upload = url
            var temp: URL?
            if ShelfStore.isFolder(url) {
                let zip = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent + ".zip")
                try? FileManager.default.removeItem(at: zip)
                guard DropAction.tool("/usr/bin/ditto", ["-c", "-k", "--keepParent", url.path, zip.path]) else {
                    return DispatchQueue.main.async { done(nil) }
                }
                upload = zip
                temp = zip
            }
            guard let data = try? Data(contentsOf: upload) else { return DispatchQueue.main.async { done(nil) } }
            let boundary = "NotchIsland-\(UUID().uuidString)"
            var body = Data()
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(upload.lastPathComponent)\"\r\n".data(using: .utf8)!)
            body.append("Content-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
            body.append(data)
            body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
            var request = URLRequest(url: URL(string: "https://0x0.st")!)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.setValue("NotchIsland", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 300
            URLSession.shared.uploadTask(with: request, from: body) { data, response, _ in
                if let temp { try? FileManager.default.removeItem(at: temp) }
                let text = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
                let ok = (response as? HTTPURLResponse)?.statusCode == 200
                let link = ok ? text.flatMap(URL.init(string:)) : nil
                DispatchQueue.main.async {
                    if let link {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.absoluteString, forType: .string)
                    }
                    done(link)
                }
            }.resume()
        }
    }

    static func confirmQuickshare(_ url: URL) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Upload “\(url.lastPathComponent)”?"
        alert.informativeText = "The file is uploaded to 0x0.st and a link is copied. Anyone with the link can download it. Files expire after 30 days to a year, depending on size."
        alert.addButton(withTitle: "Upload")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// What has to be known about a video before it can be made smaller.
private struct VideoFacts {
    let asset: AVURLAsset
    let seconds: Double
    let track: AVAssetTrack
    let sound: AVAssetTrack?
    let size: CGSize
    let transform: CGAffineTransform

    init?(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        guard let length = try? await asset.load(.duration), length.seconds > 0,
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        self.asset = asset
        seconds = length.seconds
        self.track = track
        sound = try? await asset.loadTracks(withMediaType: .audio).first
        self.size = size
        self.transform = transform
    }
}

/// Reads a video and writes an H.264/AAC MP4 at a computed average bitrate.
private final class TargetSizeEncoder {
    let source: URL
    let megabytes: Double
    let video: VideoFacts

    init(source: URL, megabytes: Double, video: VideoFacts) {
        self.source = source
        self.megabytes = megabytes
        self.video = video
    }

    func run() -> URL? {
        let asset = video.asset, duration = video.seconds, videoTrack = video.track, audioTrack = video.sound

        let audioBitrate: Double = audioTrack == nil ? 0 : 96_000
        let totalBits = megabytes * 8 * 1_000_000 * 0.94   // leave room for the container
        let videoBitrate = max(120_000, totalBits / duration - audioBitrate)

        // Smaller frames keep low bitrates looking clean.
        let natural = video.size
        let longSide = max(natural.width, natural.height)
        let cap: CGFloat = videoBitrate < 500_000 ? 640 : videoBitrate < 1_200_000 ? 960 : videoBitrate < 3_000_000 ? 1280 : 1920
        let scale = min(1, cap / max(longSide, 1))
        let width = Int((natural.width * scale / 2).rounded()) * 2
        let height = Int((natural.height * scale / 2).rounded()) * 2

        let destination = DropAction.unique(DropAction.outputFolder(for: source)
            .appendingPathComponent(source.deletingPathExtension().lastPathComponent + " (\(Int(megabytes)) MB)")
            .appendingPathExtension("mp4"))

        guard let reader = try? AVAssetReader(asset: asset),
              let writer = try? AVAssetWriter(outputURL: destination, fileType: .mp4) else { return nil }
        writer.shouldOptimizeForNetworkUse = true

        let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        ])
        videoOut.alwaysCopiesSampleData = false
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(videoBitrate),
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 90
            ]
        ])
        videoIn.transform = video.transform
        videoIn.expectsMediaDataInRealTime = false
        guard reader.canAdd(videoOut), writer.canAdd(videoIn) else { return nil }
        reader.add(videoOut)
        writer.add(videoIn)

        var audioOut: AVAssetReaderTrackOutput?
        var audioIn: AVAssetWriterInput?
        if let audioTrack {
            let out = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: 44_100,
                AVEncoderBitRateKey: Int(audioBitrate)
            ])
            input.expectsMediaDataInRealTime = false
            if reader.canAdd(out), writer.canAdd(input) {
                reader.add(out)
                writer.add(input)
                audioOut = out
                audioIn = input
            }
        }

        guard reader.startReading(), writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)

        let group = DispatchGroup()
        func pump(_ output: AVAssetReaderTrackOutput, into input: AVAssetWriterInput, label: String) {
            group.enter()
            let queue = DispatchQueue(label: "notchisland.encode.\(label)")
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData {
                    if let buffer = output.copyNextSampleBuffer() {
                        if !input.append(buffer) {
                            input.markAsFinished()
                            group.leave()
                            return
                        }
                    } else {
                        input.markAsFinished()
                        group.leave()
                        return
                    }
                }
            }
        }
        pump(videoOut, into: videoIn, label: "video")
        if let audioOut, let audioIn { pump(audioOut, into: audioIn, label: "audio") }
        group.wait()

        if reader.status == .failed {
            writer.cancelWriting()
            return nil
        }
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        finished.wait()
        return writer.status == .completed ? destination : nil
    }
}
