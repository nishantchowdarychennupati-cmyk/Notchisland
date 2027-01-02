import AppKit
import AVFoundation
import ScreenCaptureKit
import Vision

/// Screenshots, screen recordings, text grabbing (OCR) and the colour picker.
///
/// • Screenshots use macOS's own `screencapture` tool (selection, window or the screen under the pointer).
/// • Recordings use ScreenCaptureKit on macOS 15+ (whole screen, a dragged area, or one window/app,
///   with system audio, microphone, cursor and click highlights). On macOS 14 the built-in recorder is used.
/// The first capture asks for Screen Recording permission.
final class ScreenCaptureService: NSObject, ObservableObject {
    enum Shot: String { case selection, window, screen }

    enum Source: String, CaseIterable, Identifiable {
        case display, area, window
        var id: Self { self }
        var title: String {
            switch self {
            case .display: return "Screen"
            case .area: return "Area"
            case .window: return "Window"
            }
        }
        var symbol: String {
            switch self {
            case .display: return "display"
            case .area: return "rectangle.dashed"
            case .window: return "macwindow"
            }
        }
    }

    static let formats = ["png", "jpg", "heic", "pdf", "tiff"]

    @Published private(set) var isRecording = false
    @Published private(set) var recordingStartedAt: Date?
    /// Choosing an area/window or counting down before a recording.
    @Published private(set) var isPreparing = false

    /// (file, isVideo)
    var onCaptured: ((URL, Bool) -> Void)?
    /// (SF Symbol, short text) shown briefly in the island.
    var onMessage: ((String, String) -> Void)?
    /// A QR code was in the part you dragged over.
    var onCode: ((ScannedCode) -> Void)?

    private let prefs: Preferences
    private var legacyRecorder: Process?
    private var modernRecorder: AnyObject?
    private var recordingURL: URL?
    private var pickerHandler: ((SCContentFilter?) -> Void)?
    private var countdownWork: [DispatchWorkItem] = []
    private let areaSelector = AreaSelector()
    private var frameWindow: NSWindow?
    private var sampler: NSColorSampler?

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
    }

    // MARK: - Screenshots

    /// Without permission macOS hands over an empty desktop, or nothing at all. Better to say so and lead the way.
    private func isAllowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        // Allowed a moment ago? Until it's opened again macOS goes on telling the app "no", but the tool that takes the
        // picture is asked afresh. So the second time, just try.
        if PermissionCenter.shared.asked.contains(.screenRecording) { return true }
        permissionProblem(nil)
        return false
    }

    /// No picture: you pressed Esc, or macOS didn't allow it after all.
    private func nothingCame() {
        if !CGPreflightScreenCaptureAccess() { onMessage?("arrow.clockwise", "Reopen NotchIsland first") }
    }

    func screenshot(_ shot: Shot) {
        guard isAllowed() else { return }
        let clipboardOnly = prefs.shotDestination == "clipboard"
        let ext = Self.formats.contains(prefs.shotFormat) ? prefs.shotFormat : "png"
        let url: URL
        if clipboardOnly {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-\(UUID().uuidString).\(ext)")
        } else {
            let folder = prefs.photoFolderURL
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            url = Self.uniqueURL(in: folder, prefix: "Screenshot", ext: ext)
        }
        var args = ["-t", ext]
        if !prefs.shotSound { args.append("-x") }
        if prefs.shotDelay > 0 { args += ["-T", "\(prefs.shotDelay)"] }
        switch shot {
        case .selection:
            args += ["-i", "-s"]
        case .window:
            args += ["-i", "-w"]
            if !prefs.shotShadow { args.append("-o") }
        case .screen:
            if prefs.shotCursor { args.append("-C") }
            args += ["-D", "\(Self.pointerDisplayNumber)"]
        }
        if prefs.shotDelay > 0 { onMessage?("timer", "Screenshot in \(prefs.shotDelay)s") }
        run(args + [url.path]) { [weak self] in
            guard let self else { return }
            guard FileManager.default.fileExists(atPath: url.path) else { return self.nothingCame() }
            self.finishScreenshot(url, clipboardOnly: clipboardOnly)
        }
    }

    private func finishScreenshot(_ url: URL, clipboardOnly: Bool) {
        let destination = prefs.shotDestination
        if clipboardOnly {
            Self.copyImage(at: url, includeFile: false) { [weak self] in
                try? FileManager.default.removeItem(at: url)
                self?.onMessage?("doc.on.clipboard.fill", "Screenshot copied")
            }
            return
        }
        if destination == "both" { Self.copyImage(at: url, includeFile: true) {} }
        onCaptured?(url, false)
        if prefs.captureOpenAfter { if FileKind(url) == .photo { PhotoEditor.open(url, .marks) } else { Front.open(url) } }
    }

    /// Puts the image on the clipboard (and the file too, so Finder and chat apps can paste it as a file).
    /// The converting happens in the background, so a big screenshot doesn't freeze the island.
    static func copyImage(at url: URL, includeFile: Bool, done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let tiff = NSImage(contentsOf: url)?.tiffRepresentation
            let png = url.pathExtension.lowercased() == "png" ? try? Data(contentsOf: url)
                : tiff.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
            DispatchQueue.main.async {
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                let item = NSPasteboardItem()
                if let png { item.setData(png, forType: .png) }
                if let tiff { item.setData(tiff, forType: .tiff) }
                if includeFile { item.setString(url.absoluteString, forType: .fileURL) }
                pasteboard.writeObjects([item])
                done()
            }
        }
    }

    /// Opens macOS's own screenshot toolbar (the one from ⇧⌘5).
    func openScreenshotToolbar() {
        let app = URL(fileURLWithPath: "/System/Applications/Utilities/Screenshot.app")
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Pinning

    /// Drag over a part of the screen, and that part stays where it is above everything else.
    func pinArea() {
        guard isAllowed() else { return }
        areaSelector.begin("Drag over the part you want to pin") { [weak self] rect, _ in
            guard let self, let rect, rect.width > 8, rect.height > 8 else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-Pin-\(UUID().uuidString).png")
            let place = rect.integral, top = (NSScreen.screens.first?.frame.maxY ?? place.maxY) - place.maxY
            // Once the selection itself is off the screen.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                self.run(["-x", "-R\(Int(place.minX)),\(Int(top)),\(Int(place.width)),\(Int(place.height))", url.path]) {
                    guard FileManager.default.fileExists(atPath: url.path) else { return self.nothingCame() }
                    PinBoard.shared.pin(url, at: place, isTemporary: true)
                }
            }
        }
    }

    // MARK: - Text from the screen (Live Text)

    /// Drag over anything on screen (an image, a video, a PDF…) and its text is copied.
    func copyTextFromScreen() {
        guard isAllowed() else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NotchIsland-OCR-\(UUID().uuidString).png")
        run(["-i", "-s", "-x", url.path]) { [weak self] in
            guard let self else { return }
            guard FileManager.default.fileExists(atPath: url.path) else { return self.nothingCame() }
            DispatchQueue.global(qos: .userInitiated).async {
                let code = Self.readCode(at: url).map(ScannedCode.init)
                let text = code == nil ? Self.recognizeText(at: url) : ""
                try? FileManager.default.removeItem(at: url)
                DispatchQueue.main.async {
                    if let code {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(code.copy, forType: .string)
                        self.onCode?(code)
                    } else if text.isEmpty {
                        self.onMessage?("text.viewfinder", "No text found")
                    } else {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        let words = text.split(whereSeparator: { $0.isWhitespace }).count
                        self.onMessage?("text.viewfinder", "Copied \(words) word\(words == 1 ? "" : "s")")
                    }
                }
            }
        }
    }

    /// What a QR code or barcode in the picture says.
    static func readCode(at url: URL) -> String? {
        let request = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(url: url, options: [:]).perform([request])
        // With more than one in the picture, the biggest.
        let found = (request.results ?? []).filter { !($0.payloadStringValue ?? "").isEmpty }
        return found.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }?.payloadStringValue
    }

    private static func recognizeText(at url: URL) -> String {
        guard let image = NSImage(contentsOf: url),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do { try handler.perform([request]) } catch { return "" }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Colour picker

    /// Magnifier over the screen; the picked colour's hex code is copied.
    func pickColor() {
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            guard let self else { return }
            self.sampler = nil
            guard let color = color?.usingColorSpace(.sRGB) else { return }
            let hex = String(format: "#%02X%02X%02X",
                             Int((color.redComponent * 255).rounded()),
                             Int((color.greenComponent * 255).rounded()),
                             Int((color.blueComponent * 255).rounded()))
            self.copyColor(hex)
        }
    }

    func copyColor(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        prefs.recentColors = Array(([hex] + prefs.recentColors.filter { $0 != hex }).prefix(8))
        onMessage?("eyedropper", "\(hex) copied")
    }

    // MARK: - Screen recording

    var source: Source { Source(rawValue: prefs.recSource) ?? .display }

    func toggleRecording() {
        if isRecording {
            stopRecording()
        } else if isPreparing {
            cancelPreparing()
        } else {
            startRecording(source: source)
        }
    }

    func startRecording(source: Source) {
        guard !isRecording, !isPreparing, isAllowed() else { return }
        isPreparing = true
        if #available(macOS 15.0, *) {
            chooseTarget(source) { [weak self] filter, rect in
                guard let self else { return }
                guard let filter else {
                    self.isPreparing = false
                    return
                }
                self.countdown { self.beginModern(filter: filter, sourceRect: rect) }
            }
        } else {
            // macOS 14: the built-in recorder handles the whole screen or a dragged area.
            if source == .area {
                areaSelector.begin("Drag over the part you want to record") { [weak self] rect, screen in
                    guard let self else { return }
                    guard let rect, let screen else {
                        self.isPreparing = false
                        return
                    }
                    self.countdown { self.beginLegacy(rect: rect, screen: screen) }
                }
            } else {
                countdown { self.beginLegacy(rect: nil, screen: nil) }
            }
        }
    }

    func stopRecording() {
        if let process = legacyRecorder {
            process.interrupt()
            return
        }
        if #available(macOS 15.0, *), let recorder = modernRecorder as? StreamRecorder {
            recorder.stop()
        }
    }

    private func cancelPreparing() {
        countdownWork.forEach { $0.cancel() }
        countdownWork = []
        isPreparing = false
        onMessage?("xmark.circle", "Recording cancelled")
    }

    /// 3-2-1 in the island, then go.
    private func countdown(then start: @escaping () -> Void) {
        countdownWork.forEach { $0.cancel() }
        countdownWork = []
        guard prefs.recCountdown else {
            start()
            return
        }
        for n in 0...3 {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isPreparing else { return }
                if n < 3 {
                    self.onMessage?("record.circle", "Recording in \(3 - n)")
                } else {
                    self.countdownWork = []
                    start()
                }
            }
            countdownWork.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(n), execute: work)
        }
    }

    private func newRecordingURL() -> URL {
        let folder = prefs.videoFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Self.uniqueURL(in: folder, prefix: "Screen Recording", ext: "mov")
    }

    private func didStartRecording(_ url: URL) {
        isPreparing = false
        isRecording = true
        recordingStartedAt = Date()
        recordingURL = url
        ZoomDesk.begin(recordedPlace)
    }
    /// What's in the film, counted from the top left of the first screen.
    private var recordedPlace: CGRect?

    private func didFinishRecording(_ url: URL, error: Error?) {
        isRecording = false
        isPreparing = false
        recordingStartedAt = nil
        recordingURL = nil
        modernRecorder = nil
        legacyRecorder = nil
        hideAreaFrame()
        // The file is finalised just after the recorder stops.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if FileManager.default.fileExists(atPath: url.path) && size > 0 {
                self.onCaptured?(url, true)
                ZoomDesk.end(url, makes: Toolbox.shared.s.zoomsFilms)
                if self.prefs.captureOpenAfter { Front.open(url) }
            } else if error != nil {
                self.onMessage?("exclamationmark.triangle.fill", "Recording failed")
            }
        }
    }

    // MARK: Choosing what to record (ScreenCaptureKit)

    private func chooseTarget(_ source: Source, completion: @escaping (SCContentFilter?, CGRect?) -> Void) {
        switch source {
        case .window:
            presentPicker { filter in completion(filter, nil) }
        case .display:
            displayFilter(for: Self.screenWithPointer) { filter in completion(filter, nil) }
        case .area:
            areaSelector.begin("Drag over the part you want to record") { [weak self] rect, screen in
                guard let self, let rect, let screen else {
                    completion(nil, nil)
                    return
                }
                // ScreenCaptureKit wants the area in the display's points, measured from its top-left.
                let local = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)
                self.displayFilter(for: screen) { filter in
                    if filter != nil { self.showAreaFrame(rect) }
                    completion(filter, local)
                }
            }
        }
    }

    /// A filter for a whole display, leaving out NotchIsland's own windows if you like.
    private func displayFilter(for screen: NSScreen?, completion: @escaping (SCContentFilter?) -> Void) {
        let displayID = screen.flatMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
        let excludeSelf = prefs.recExcludeIsland
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard let content else {
                    self.permissionProblem(error)
                    completion(nil)
                    return
                }
                guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                    completion(nil)
                    return
                }
                let mine = excludeSelf ? content.applications.filter { $0.processID == getpid() } : []
                completion(SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: []))
            }
        }
    }

    /// The system window/app picker.
    private func presentPicker(_ completion: @escaping (SCContentFilter?) -> Void) {
        pickerHandler = completion
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.allowedPickerModes = [.singleWindow, .singleApplication, .singleDisplay]
        picker.defaultConfiguration = configuration
        picker.add(self)
        picker.isActive = true
        picker.present()
    }

    private func finishPicker(_ filter: SCContentFilter?) {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        let handler = pickerHandler
        pickerHandler = nil
        handler?(filter)
    }

    private func permissionProblem(_ error: Error?) {
        onMessage?("lock.fill", "Allow Screen Recording")
        DispatchQueue.main.async { PermissionCenter.shared.ask(.screenRecording) }
    }

    @available(macOS 15.0, *)
    private func beginModern(filter: SCContentFilter, sourceRect: CGRect?) {
        recordedPlace = sourceRect.map { $0.offsetBy(dx: filter.contentRect.minX, dy: filter.contentRect.minY) } ?? filter.contentRect
        let url = newRecordingURL()
        let options = StreamRecorder.Options(
            fps: max(prefs.recFPS, 15),
            cursor: prefs.recCursor,
            clicks: prefs.screenRecordClicks,
            systemAudio: prefs.recSystemAudio,
            microphone: prefs.screenRecordAudio,
            hevc: prefs.recHEVC
        )
        let recorder = StreamRecorder(url: url)
        recorder.onFinish = { [weak self] error in
            DispatchQueue.main.async { self?.didFinishRecording(url, error: error) }
        }
        modernRecorder = recorder
        recorder.start(filter: filter, sourceRect: sourceRect, options: options) { [weak self] error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let error {
                    self.modernRecorder = nil
                    self.isPreparing = false
                    self.hideAreaFrame()
                    self.permissionProblem(error)
                } else {
                    self.didStartRecording(url)
                }
            }
        }
    }

    // MARK: Built-in recorder (macOS 14)

    private func beginLegacy(rect: NSRect?, screen: NSScreen?) {
        let url = newRecordingURL()
        recordedPlace = nil
        var args = ["-v"]
        if prefs.screenRecordClicks { args.append("-k") }
        if prefs.screenRecordAudio { args.append("-g") }
        if let rect, let screen {
            let x = Int(rect.minX - screen.frame.minX), y = Int(screen.frame.maxY - rect.maxY)
            args.append("-R\(x),\(y),\(Int(rect.width)),\(Int(rect.height))")
            if let index = NSScreen.screens.firstIndex(of: screen) { args += ["-D", "\(index + 1)"] }
            showAreaFrame(rect)
        } else {
            args += ["-D", "\(Self.pointerDisplayNumber)"]
        }
        args.append(url.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.didFinishRecording(url, error: nil) }
        }
        do {
            try process.run()
            legacyRecorder = process
            didStartRecording(url)
        } catch {
            isPreparing = false
            hideAreaFrame()
        }
    }

    // MARK: Area outline

    /// A thin red outline around the area being recorded (left out of the recording itself).
    private func showAreaFrame(_ rect: NSRect) {
        hideAreaFrame()
        let window = NSWindow(contentRect: rect.insetBy(dx: -3, dy: -3), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.stays()
        window.level = .statusBar
        window.sharingType = .none
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        let border = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        border.wantsLayer = true
        border.layer?.borderColor = NSColor.systemRed.cgColor
        border.layer?.borderWidth = 2
        border.layer?.cornerRadius = 3
        border.autoresizingMask = [.width, .height]
        window.contentView = border
        window.orderFrontRegardless()
        frameWindow = window
    }

    private func hideAreaFrame() {
        frameWindow?.orderOut(nil)
        frameWindow = nil
    }

    // MARK: - Helpers

    private static var screenWithPointer: NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    }

    /// `screencapture -D` numbering: 1 is the main display, then the others in order.
    private static var pointerDisplayNumber: Int {
        guard let screen = screenWithPointer, let index = NSScreen.screens.firstIndex(of: screen) else { return 1 }
        return index + 1
    }

    private func run(_ args: [String], completion: @escaping () -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { _ in DispatchQueue.main.async(execute: completion) }
        do { try process.run() } catch { completion() }
    }

    private static func uniqueURL(in folder: URL, prefix: String, ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let base = "\(prefix) \(formatter.string(from: Date()))"
        var url = folder.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return url
    }
}

extension ScreenCaptureService: SCContentSharingPickerObserver {
    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        DispatchQueue.main.async { self.finishPicker(nil) }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        DispatchQueue.main.async { self.finishPicker(filter) }
    }

    func contentSharingPickerStartDidFailWithError(_ error: Error) {
        DispatchQueue.main.async { self.finishPicker(nil) }
    }
}

// MARK: - ScreenCaptureKit recorder (macOS 15+)

@available(macOS 15.0, *)
private final class StreamRecorder: NSObject, SCStreamOutput, SCStreamDelegate, SCRecordingOutputDelegate {
    struct Options {
        var fps: Int
        var cursor: Bool
        var clicks: Bool
        var systemAudio: Bool
        var microphone: Bool
        var hevc: Bool
    }

    let url: URL
    var onFinish: ((Error?) -> Void)?
    private var stream: SCStream?
    private var finished = false
    private let queue = DispatchQueue(label: "notchisland.screenrecorder", qos: .userInitiated)

    init(url: URL) {
        self.url = url
    }

    func start(filter: SCContentFilter, sourceRect: CGRect?, options: Options, completion: @escaping (Error?) -> Void) {
        let config = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        let area = sourceRect ?? filter.contentRect
        // Even pixel sizes keep the video encoder happy.
        config.width = max(2, Int(area.width * scale) / 2 * 2)
        config.height = max(2, Int(area.height * scale) / 2 * 2)
        if let sourceRect { config.sourceRect = sourceRect }
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(options.fps))
        config.queueDepth = 6
        config.showsCursor = options.cursor
        config.showMouseClicks = options.clicks
        config.capturesAudio = options.systemAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = options.microphone

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            if options.systemAudio { try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue) }
            if options.microphone { try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue) }

            let recording = SCRecordingOutputConfiguration()
            recording.outputURL = url
            recording.outputFileType = .mov
            recording.videoCodecType = options.hevc ? .hevc : .h264
            let output = SCRecordingOutput(configuration: recording, delegate: self)
            try stream.addRecordingOutput(output)
        } catch {
            completion(error)
            return
        }
        self.stream = stream
        stream.startCapture { error in completion(error) }
    }

    func stop() {
        guard let stream else {
            finish(nil)
            return
        }
        stream.stopCapture { [weak self] error in
            // Give the file writer a moment, in case the "finished" callback doesn't arrive.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self?.finish(error) }
        }
    }

    private func finish(_ error: Error?) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.stream = nil
            self.onFinish?(error)
        }
    }

    // Frames go straight to the file through the recording output; nothing to do with them here.
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {}

    /// Stopped from outside (e.g. "Stop Sharing" in the menu bar, or the window closed).
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.finish(error) }
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        finish(nil)
    }

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        finish(error)
    }
}

// MARK: - Drag to choose an area

/// Dims every screen; drag a rectangle to choose an area. Esc or a plain click cancels.
final class AreaSelector {
    /// While you choose, the notch under it stays as it is.
    private(set) static var isChoosing = false
    private var windows: [NSWindow] = []
    private var completion: ((NSRect?, NSScreen?) -> Void)?

    /// `purpose` says what the area is for.
    func begin(_ purpose: String, completion: @escaping (NSRect?, NSScreen?) -> Void) {
        finish(nil, nil)
        self.completion = completion
        Self.isChoosing = true
        for screen in NSScreen.screens {
            // It takes the keys, for Esc, but you stay in your app: its window keeps the look it should have in the picture.
            let window = SelectionWindow(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.stays()
            window.level = .screenSaver
            // (Not in the picture itself. For tests: `defaults write local.notchisland.app pretendVisible -bool YES`.)
            window.sharingType = UserDefaults.standard.bool(forKey: "pretendVisible") ? .readOnly : .none
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isReleasedWhenClosed = false
            window.animationBehavior = .none
            // (Said out loud, it also gets the clicks where it's see-through.)
            window.ignoresMouseEvents = false
            window.setFrame(screen.frame, display: false)
            let view = SelectionView(purpose, frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onDone = { [weak self] rect in
                self?.finish(rect?.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY), rect == nil ? nil : screen)
            }
            window.contentView = view
            window.alphaValue = 0
            window.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.14
                window.animator().alphaValue = 1
            }
            windows.append(window)
        }
        let mouse = NSEvent.mouseLocation
        let target = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        target?.makeKeyAndOrderFront(nil)
        target?.makeFirstResponder(target?.contentView)
    }

    private func finish(_ rect: NSRect?, _ screen: NSScreen?) {
        windows.forEach { $0.orderOut(nil) }
        windows = []
        Self.isChoosing = false
        let done = completion
        completion = nil
        done?(rect, screen)
    }

    private final class SelectionWindow: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class SelectionView: NSView {
        var onDone: ((NSRect?) -> Void)?
        private var start: NSPoint?
        private var current: NSPoint?
        /// Space held down while dragging moves the whole selection, as in macOS's own screenshots.
        private var isMoving = false
        /// The dark around the selection, in four pieces. Moving them costs nothing; a whole screen painted anew for every step of the pointer does.
        private let shades = (0..<4).map { _ in CALayer() }
        private let edge = CALayer()
        private let hint: Label, size = Label("", size: 11)

        init(_ purpose: String, frame: NSRect) {
            hint = Label(purpose, "Esc to cancel", size: 14)
            super.init(frame: frame)
            wantsLayer = true
            for shade in shades {
                shade.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
                layer?.addSublayer(shade)
            }
            edge.borderColor = NSColor.white.cgColor
            edge.borderWidth = 1
            layer?.addSublayer(edge)
            addSubview(hint)
            addSubview(size)
            place()
        }
        required init?(coder: NSCoder) { fatalError("Not used") }

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

        private var selection: NSRect? {
            guard let start, let current else { return nil }
            return NSRect(x: min(start.x, current.x), y: min(start.y, current.y),
                          width: abs(start.x - current.x), height: abs(start.y - current.y)).integral
        }

        override func mouseDown(with event: NSEvent) {
            start = convert(event.locationInWindow, from: nil)
            current = start
            place()
        }

        override func mouseDragged(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            if isMoving, let from = start, let last = current { start = NSPoint(x: from.x + point.x - last.x, y: from.y + point.y - last.y) }
            current = point
            place()
        }

        override func mouseUp(with event: NSEvent) {
            if let rect = selection, rect.width > 8, rect.height > 8 { onDone?(rect) } else { onDone?(nil) }
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 53: onDone?(nil)
            case 49: isMoving = true
            default: super.keyDown(with: event)
            }
        }
        override func keyUp(with event: NSEvent) { if event.keyCode == 49 { isMoving = false } }

        private func place() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            // (Nothing chosen yet: the first piece covers it all.)
            let r = selection ?? NSRect(x: 0, y: bounds.maxY, width: 0, height: 0)
            shades[0].frame = NSRect(x: 0, y: 0, width: bounds.width, height: r.minY)
            shades[1].frame = NSRect(x: 0, y: r.maxY, width: bounds.width, height: max(bounds.maxY - r.maxY, 0))
            shades[2].frame = NSRect(x: 0, y: r.minY, width: r.minX, height: r.height)
            shades[3].frame = NSRect(x: r.maxX, y: r.minY, width: max(bounds.maxX - r.maxX, 0), height: r.height)
            edge.frame = r.insetBy(dx: -1, dy: -1)
            edge.isHidden = selection == nil
            hint.isHidden = selection != nil
            size.isHidden = r.width < 1 || r.height < 1
            hint.setFrameOrigin(NSPoint(x: (bounds.midX - hint.frame.width / 2).rounded(), y: (bounds.midY - hint.frame.height / 2).rounded()))
            guard !size.isHidden else { return }
            size.show("\(Int(r.width)) × \(Int(r.height))")
            // Below the corner you're pulling, or above it at the lower edge of the screen.
            let below = r.minY - size.frame.height - 7
            size.setFrameOrigin(NSPoint(x: min(max(r.maxX - size.frame.width, 6), bounds.maxX - size.frame.width - 6), y: below < 6 ? r.minY + 7 : below))
        }
    }

    /// White words on a dark capsule, readable on anything.
    private final class Label: NSView {
        private let words = NSTextField(labelWithString: "")
        private let points: CGFloat

        init(_ text: String, _ more: String = "", size: CGFloat) {
            points = size
            super.init(frame: .zero)
            wantsLayer = true
            layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
            layer?.cornerCurve = .continuous
            addSubview(words)
            show(text, more)
        }
        required init?(coder: NSCoder) { fatalError("Not used") }

        func show(_ text: String, _ more: String = "") {
            let line = NSMutableAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: points, weight: .semibold), .foregroundColor: NSColor.white])
            if !more.isEmpty { line.append(NSAttributedString(string: "    " + more, attributes: [.font: NSFont.systemFont(ofSize: points), .foregroundColor: NSColor.white.withAlphaComponent(0.6)])) }
            words.attributedStringValue = line
            words.sizeToFit()
            let side = (points * 0.8).rounded(), top = (points * 0.42).rounded()
            words.setFrameOrigin(NSPoint(x: side, y: top))
            setFrameSize(NSSize(width: words.frame.width + side * 2, height: words.frame.height + top * 2))
            layer?.cornerRadius = frame.height / 2
        }

        /// (The drag goes through it.)
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
