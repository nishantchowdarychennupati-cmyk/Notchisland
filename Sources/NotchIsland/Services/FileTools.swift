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

    private static func contentType(of url: URL) -> UTType? {
        (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension)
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

    /// Share services (AirDrop, Messages, Mail, Notes…) that accept these files.
    static func shareServices(for urls: [URL]) -> [NSSharingService] {
        NSSharingService.sharingServices(forItems: urls)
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
}
