import AppKit
import AVFoundation
import CoreImage
import SwiftUI

/// Camera for the Camera tab and the floating camera window: preview, photos and video.
///
/// Battery & privacy: the session runs only while something needs it (the tab on screen, the
/// floating window open, or a recording in progress) and stops the moment none do.
final class CameraController: NSObject, ObservableObject {
    @Published private(set) var status: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published private(set) var isRunning = false
    @Published private(set) var hasCamera = true
    @Published private(set) var devices: [AVCaptureDevice] = []
    @Published private(set) var currentDeviceID: String?
    @Published private(set) var isRecording = false
    @Published private(set) var recordingStartedAt: Date?
    @Published private(set) var countdown: Int?
    /// Increments on every capture so views can play the flash.
    @Published private(set) var flashCount = 0
    @Published private(set) var lastError: String?

    /// (file, isVideo)
    var onCaptured: ((URL, Bool) -> Void)?

    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    private let queue = DispatchQueue(label: "notchisland.camera")
    private var configured = false
    private var demands = Set<String>()
    private var countdownTimer: Timer?
    private let prefs: Preferences
    private let paints = PaintBox()
    private var observers: [NSObjectProtocol] = []

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
        refreshDevices()
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.refreshDevices()
                self?.cameraCameOrWent()
            })
        }
    }

    // MARK: - Running only while needed

    /// Something ("island", "window", "recording") starts or stops needing the camera.
    func setDemand(_ key: String, _ needed: Bool) {
        if needed { demands.insert(key) } else { demands.remove(key) }
        if demands.isEmpty {
            stopSession()
        } else {
            startIfAllowed()
        }
    }

    /// (Never asks by itself: swiping past the Camera tab would make macOS put its question. The button there does.)
    private func startIfAllowed() {
        status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized { run() }
    }

    /// "Try Again", when no camera was found.
    func reconnect() {
        refreshDevices()
        cameraCameOrWent()
    }

    /// The camera in use was unplugged, or one appeared: carry on with what's there.
    private func cameraCameOrWent() {
        queue.async { [weak self] in
            guard let self, self.configured, !self.movieOutput.isRecording else { return }
            let gone = self.videoInput.map { !$0.device.isConnected } ?? true
            guard gone else { return }
            self.session.beginConfiguration()
            self.attachVideoDevice(self.preferredDevice())
            self.session.commitConfiguration()
            DispatchQueue.main.async { if !self.demands.isEmpty, self.status == .authorized { self.run() } }
        }
    }

    /// Allowed (or not any more) in System Settings while the Camera tab was open.
    func permissionChanged() {
        if demands.isEmpty { status = AVCaptureDevice.authorizationStatus(for: .video) } else { startIfAllowed() }
    }

    private func stopSession() {
        cancelCountdown()
        queue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    private func run() {
        queue.async { [weak self] in
            guard let self else { return }
            if !self.configured { self.configure() } else if self.videoInput == nil {
                // There was no camera the first time; perhaps there is one now.
                self.session.beginConfiguration()
                self.attachVideoDevice(self.preferredDevice())
                self.session.commitConfiguration()
            }
            guard !self.session.isRunning, self.videoInput != nil else { return }
            self.session.startRunning()
            let isOn = self.session.isRunning
            DispatchQueue.main.async {
                self.isRunning = isOn
                // Everyone may have stopped needing it while it was starting.
                if self.demands.isEmpty { self.stopSession() }
            }
        }
    }

    private var preset: AVCaptureSession.Preset {
        prefs.cameraQuality == .hd1080 ? .hd1920x1080 : .hd1280x720
    }

    /// Runs on `queue`.
    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = session.canSetSessionPreset(preset) ? preset : .high
        attachVideoDevice(preferredDevice())
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
        session.commitConfiguration()
        configured = true
    }

    /// Runs on `queue`, inside a configuration block.
    private func attachVideoDevice(_ device: AVCaptureDevice?) {
        if let videoInput { session.removeInput(videoInput) }
        videoInput = nil
        guard let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            // (For pictures and tests on a Mac without one: defaults write local.notchisland.app pretendCamera -bool YES)
            DispatchQueue.main.async { self.hasCamera = UserDefaults.standard.bool(forKey: "pretendCamera") }
            return
        }
        session.addInput(input)
        videoInput = input
        DispatchQueue.main.async {
            self.hasCamera = true
            self.currentDeviceID = device.uniqueID
        }
    }

    private func preferredDevice() -> AVCaptureDevice? {
        let all = Self.discover()
        if !prefs.cameraDeviceID.isEmpty, let chosen = all.first(where: { $0.uniqueID == prefs.cameraDeviceID }) {
            return chosen
        }
        return AVCaptureDevice.default(for: .video) ?? all.first
    }

    // MARK: - Cameras

    private static func discover() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
            mediaType: .video,
            position: .unspecified
        ).devices
    }

    func refreshDevices() {
        queue.async { [weak self] in
            let found = Self.discover()
            DispatchQueue.main.async { if let self, self.devices != found { self.devices = found } }
        }
    }

    // MARK: - Pictures

    /// While a camera starts or stops, everything that touches the session waits, for a second or more. So the main
    /// thread never does: pictures are joined to it on the camera's own queue, once, and kept for the next time.
    private var spare: [CameraPreview.PreviewView] = []

    func borrowPreview() -> CameraPreview.PreviewView {
        if let view = spare.popLast() { return view }
        let view = CameraPreview.PreviewView(), layer = view.previewLayer
        queue.async { [session] in
            CATransaction.begin()
            layer.session = session
            CATransaction.commit()
            CATransaction.flush()
        }
        return view
    }

    func giveBack(_ view: CameraPreview.PreviewView) {
        view.removeFromSuperview()
        spare.append(view)
    }

    /// Switches to another camera (built-in, iPhone Continuity Camera or an external webcam).
    func select(_ device: AVCaptureDevice) {
        guard !isRecording else { return }
        prefs.cameraDeviceID = device.uniqueID
        queue.async { [weak self] in
            guard let self, self.configured else { return }
            self.session.beginConfiguration()
            self.attachVideoDevice(device)
            self.session.commitConfiguration()
        }
        currentDeviceID = device.uniqueID
    }

    func applyQuality() {
        queue.async { [weak self] in
            guard let self, self.configured, !self.movieOutput.isRecording else { return }
            self.session.beginConfiguration()
            if self.session.canSetSessionPreset(self.preset) { self.session.sessionPreset = self.preset }
            self.session.commitConfiguration()
        }
    }

    /// Opens macOS's Video Effects (Portrait, Studio Light, Center Stage, backgrounds, reactions).
    func showVideoEffects() {
        AVCaptureDevice.showSystemUserInterface(.videoEffects)
    }

    // MARK: - Shutter (with optional self-timer)

    /// Takes a photo or starts/stops a recording, depending on the mode.
    func shutter() {
        if countdown != nil { return cancelCountdown() }
        if prefs.cameraMode == .video && isRecording { return stopRecording() }
        let seconds = prefs.cameraTimer
        guard seconds > 0 else { return fire() }
        countdown = seconds
        tick()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] timer in
            guard let self, let current = self.countdown else { timer.invalidate(); return }
            if current <= 1 {
                timer.invalidate()
                self.countdownTimer = nil
                self.countdown = nil
                self.fire()
            } else {
                self.countdown = current - 1
                self.tick()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        countdownTimer = t
    }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdown = nil
    }

    private func fire() {
        prefs.cameraMode == .photo ? takePhoto() : startRecording()
    }

    private func tick() {
        if prefs.cameraSound { NSSound(named: "Tink")?.play() }
    }

    private func shutterSound() {
        guard prefs.cameraSound else { return }
        let candidates = [
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Shutter.aif",
            "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Grab.aif"
        ]
        if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }),
           let sound = NSSound(contentsOfFile: path, byReference: true) {
            sound.play()
        } else {
            NSSound(named: "Pop")?.play()
        }
    }

    // MARK: - Photos

    func takePhoto() {
        guard isRunning else { return }
        flashCount += 1
        shutterSound()
        queue.async { [weak self] in
            // (Asking for a picture with no camera connected would end the app.)
            guard let self, self.photoOutput.connection(with: .video)?.isActive == true else { return }
            let settings = AVCapturePhotoSettings()
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    /// Applies the same look as the preview (mirroring, zoom, brightness, filter) and saves the file.
    fileprivate func savePhoto(_ data: Data) {
        guard var image = CIImage(data: data) else { return report("Couldn't read the photo.") }
        if prefs.mirrorFlip { image = image.oriented(.upMirrored) }
        let zoom = CGFloat(prefs.mirrorZoom)
        if zoom > 1.01 {
            let e = image.extent
            let w = e.width / zoom, h = e.height / zoom
            image = image.cropped(to: CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h))
        }
        if abs(prefs.mirrorExposure) > 0.01 {
            image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: prefs.mirrorExposure])
        }
        if let name = prefs.mirrorFilter.ciName {
            image = image.applyingFilter(name)
        }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))

        let folder = prefs.photoFolderURL
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = Self.uniqueURL(in: folder, prefix: "Photo", ext: prefs.photoFormat.fileExtension)
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            if prefs.photoFormat == .heic {
                try paints.brush.writeHEIFRepresentation(of: image, to: url, format: .RGBA8, colorSpace: colorSpace)
            } else {
                try paints.brush.writeJPEGRepresentation(of: image, to: url, colorSpace: colorSpace)
            }
            DispatchQueue.main.async {
                if self.prefs.photoCopyToClipboard, let picture = NSImage(contentsOf: url) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.writeObjects([picture])
                }
                self.onCaptured?(url, false)
            }
        } catch {
            report("Couldn't save the photo: \(error.localizedDescription)")
        }
    }

    // MARK: - Video

    func startRecording() {
        guard isRunning, !isRecording else { return }
        let begin = { [weak self] (withAudio: Bool) in
            guard let self else { return }
            self.queue.async {
                self.session.beginConfiguration()
                if withAudio, self.audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
                   let input = try? AVCaptureDeviceInput(device: mic), self.session.canAddInput(input) {
                    self.session.addInput(input)
                    self.audioInput = input
                } else if !withAudio, let input = self.audioInput {
                    self.session.removeInput(input)
                    self.audioInput = nil
                }
                self.session.commitConfiguration()

                if let connection = self.movieOutput.connection(with: .video), connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = self.prefs.mirrorFlip
                }
                guard self.movieOutput.connection(with: .video)?.isActive == true else { return self.report("The camera isn’t ready.") }
                let folder = self.prefs.videoFolderURL
                do {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                } catch {
                    return self.report("Couldn't create the video folder.")
                }
                let url = Self.uniqueURL(in: folder, prefix: "Video", ext: "mov")
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
                DispatchQueue.main.async {
                    self.isRecording = true
                    self.recordingStartedAt = Date()
                    self.setDemand("recording", true)
                    if self.prefs.cameraSound { NSSound(named: "Tink")?.play() }
                }
            }
        }
        if prefs.recordAudio {
            AVCaptureDevice.requestAccess(for: .audio) { granted in begin(granted) }
        } else {
            begin(false)
        }
    }

    func stopRecording() {
        queue.async { [weak self] in
            guard let self, self.movieOutput.isRecording else { return }
            self.movieOutput.stopRecording()
        }
    }

    fileprivate func recordingFinished(_ url: URL, error: Error?) {
        DispatchQueue.main.async {
            self.isRecording = false
            self.recordingStartedAt = nil
            self.setDemand("recording", false)
            if self.prefs.cameraSound { NSSound(named: "Pop")?.play() }
            let finished = (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? (error == nil)
            if finished, FileManager.default.fileExists(atPath: url.path) {
                self.onCaptured?(url, true)
            } else {
                self.lastError = "The recording couldn't be saved."
            }
        }
    }

    // MARK: - Helpers

    private func report(_ message: String) {
        DispatchQueue.main.async { self.lastError = message }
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

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else {
            return report("The photo couldn't be taken.")
        }
        savePhoto(data)
    }
}

extension CameraController: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        recordingFinished(outputFileURL, error: error)
    }
}

// MARK: - Preview

/// Hosts an AVCaptureVideoPreviewLayer, with brightness and a Core Image filter applied on the GPU.
struct CameraPreview: NSViewRepresentable {
    let camera: CameraController
    var filter: MirrorFilter = .none
    var exposure: Double = 0

    final class PreviewView: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()
        private var applied: (MirrorFilter, Double)?

        init() {
            previewLayer.videoGravity = .resizeAspectFill
            super.init(frame: .zero)
            layerUsesCoreImageFilters = true
            layer = previewLayer
            wantsLayer = true
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layout() {
            super.layout()
            previewLayer.frame = bounds
        }

        func apply(filter: MirrorFilter, exposure: Double) {
            if let applied, applied.0 == filter, abs(applied.1 - exposure) < 0.001 { return }
            applied = (filter, exposure)
            var filters: [CIFilter] = []
            if abs(exposure) > 0.01, let ev = CIFilter(name: "CIExposureAdjust") {
                ev.setValue(exposure, forKey: kCIInputEVKey)
                filters.append(ev)
            }
            if let name = filter.ciName, let ci = CIFilter(name: name) { filters.append(ci) }
            previewLayer.filters = filters.isEmpty ? nil : filters
        }
    }

    /// Where a borrowed picture hangs for as long as this view exists.
    final class Frame: NSView {
        let picture: PreviewView
        init(_ picture: PreviewView) {
            self.picture = picture
            super.init(frame: .zero)
            addSubview(picture)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func layout() {
            super.layout()
            picture.frame = bounds
        }
    }

    func makeCoordinator() -> CameraController { camera }

    func makeNSView(context: Context) -> Frame {
        let view = Frame(camera.borrowPreview())
        view.picture.apply(filter: filter, exposure: exposure)
        return view
    }

    func updateNSView(_ view: Frame, context: Context) {
        view.picture.apply(filter: filter, exposure: exposure)
    }

    static func dismantleNSView(_ view: Frame, coordinator: CameraController) { coordinator.giveBack(view.picture) }
}
