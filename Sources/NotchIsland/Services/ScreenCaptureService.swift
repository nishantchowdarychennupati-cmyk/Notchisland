import AppKit

/// Screenshots and screen recordings using macOS's built-in `screencapture` tool.
/// (The first capture asks for Screen Recording permission.)
final class ScreenCaptureService: ObservableObject {
    enum Shot { case selection, window, screen }

    @Published private(set) var isRecording = false
    @Published private(set) var recordingStartedAt: Date?

    /// (file, isVideo)
    var onCaptured: ((URL, Bool) -> Void)?

    private let prefs: Preferences
    private var recorder: Process?
    private var recordingURL: URL?

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func screenshot(_ shot: Shot) {
        let folder = prefs.photoFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Self.uniqueURL(in: folder, prefix: "Screenshot", ext: "png")
        var args: [String] = []
        switch shot {
        case .selection: args = ["-i", "-s"]
        case .window: args = ["-i", "-w", "-o"]
        case .screen: args = []
        }
        run(args + [url.path]) { [weak self] in
            if FileManager.default.fileExists(atPath: url.path) { self?.onCaptured?(url, false) }
        }
    }

    func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    func startRecording() {
        guard recorder == nil else { return }
        let folder = prefs.videoFolderURL
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = Self.uniqueURL(in: folder, prefix: "Screen Recording", ext: "mov")
        var args = ["-v"]
        if prefs.screenRecordClicks { args.append("-k") }
        if prefs.screenRecordAudio { args.append("-g") }
        args.append(url.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.recorder = nil
                self.isRecording = false
                self.recordingStartedAt = nil
                // The file is finalised just after the tool exits.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if FileManager.default.fileExists(atPath: url.path) { self.onCaptured?(url, true) }
                }
            }
        }
        do {
            try process.run()
            recorder = process
            recordingURL = url
            isRecording = true
            recordingStartedAt = Date()
        } catch {
            recorder = nil
        }
    }

    /// `screencapture -v` finishes and saves when interrupted (like pressing Control-C).
    func stopRecording() {
        recorder?.interrupt()
    }

    private func run(_ args: [String], completion: @escaping () -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { _ in DispatchQueue.main.async(execute: completion) }
        try? process.run()
    }

    private static func uniqueURL(in folder: URL, prefix: String, ext: String) -> URL {
        let formatter = DateFormatter()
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
