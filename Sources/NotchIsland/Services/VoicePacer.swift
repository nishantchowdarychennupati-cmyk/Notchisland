import AppKit
import AVFoundation
import Speech

/// Listens while you read and tells the teleprompter where you've got to. Recognised on this Mac when
/// possible; nothing is kept.
final class VoicePacer: ObservableObject {
    @Published private(set) var isListening = false
    @Published private(set) var problem: String?

    /// Called with the place in the script (UTF-16) of the next word to say.
    var onProgress: ((Int) -> Void)?

    // (Made on first use, so listening costs nothing until you speak.)
    private lazy var engine = AVAudioEngine()
    private lazy var recognizer = SFSpeechRecognizer()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var follower = ScriptFollower(script: "")
    private var session = 0
    /// Recognitions in a row that failed as soon as they began.
    private var failures = 0

    func start(script: String, from location: Int) {
        problem = nil
        failures = 0
        follower = ScriptFollower(script: script)
        follower.jump(toLocation: location)
        session += 1
        let mine = session
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    // Stopped again while macOS was still asking.
                    guard let self, self.session == mine else { return }
                    guard status == .authorized, granted else {
                        self.problem = "Allow the microphone and speech recognition to follow your voice."
                        return
                    }
                    self.begin()
                }
            }
        }
    }

    func stop() {
        session += 1
        guard isListening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
        isListening = false
    }

    /// The script was scrolled by hand: carry on from there.
    func jump(to location: Int) { follower.jump(toLocation: location) }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            problem = "Speech recognition isn’t available right now."
            return
        }
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            problem = "No microphone found."
            return
        }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in self?.request?.append(buffer) }
        engine.prepare()
        guard (try? engine.start()) != nil else {
            input.removeTap(onBus: 0)
            problem = "The microphone couldn’t be started."
            return
        }
        isListening = true
        listen()
    }

    /// One recognition lasts about a minute, so a long speech needs several in a row.
    private func listen() {
        guard let recognizer, isListening else { return }
        session += 1
        let mine = session, began = Date()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.session == mine else { return }
                if let result, self.follower.hear(result.bestTranscription.formattedString) {
                    let words = self.follower.words, next = self.follower.next
                    self.onProgress?(next < words.count ? words[next].location : Int.max)
                }
                if error != nil || result?.isFinal == true {
                    self.request?.endAudio()
                    // Refused again and again (the language isn't on this Mac, for one): say so instead of trying for ever.
                    self.failures = error != nil && Date().timeIntervalSince(began) < 1 ? self.failures + 1 : 0
                    guard self.failures < 6 else {
                        self.stop()
                        self.problem = error.map(SpeechWriter.isDictationOff) == true ? SpeechWriter.off + "." : "Speech recognition isn’t working right now."
                        return
                    }
                    // A pause in speaking ends a recognition too; start the next one after a breath.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if self.session == mine { self.listen() }
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 50) { [weak self] in
            guard let self, self.session == mine, self.isListening else { return }
            self.request?.endAudio()
            self.task?.cancel()
            self.listen()
        }
    }
}

/// Where each word of the script sits on screen, worked out with the same font and width the teleprompter uses.
struct ScriptLayout {
    private let lines: [(location: Int, top: CGFloat)]

    init(script: String, fontSize: CGFloat, lineSpacing: CGFloat, width: CGFloat) {
        let base = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: fontSize) } ?? base
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: script, attributes: [.font: font, .paragraphStyle: style])
        let manager = NSLayoutManager(), container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        var found: [(location: Int, top: CGFloat)] = []
        // The layout manager doesn't keep the text alive by itself.
        withExtendedLifetime(storage) {
            manager.ensureLayout(for: container)
            var glyph = 0
            while glyph < manager.numberOfGlyphs {
                var range = NSRange()
                let rect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &range)
                found.append((manager.characterIndexForGlyph(at: range.location), rect.minY))
                glyph = max(NSMaxRange(range), glyph + 1)
            }
        }
        lines = found
    }

    /// How far down the script a place in it is.
    func top(of location: Int) -> CGFloat { lines.last { $0.location <= location }?.top ?? 0 }

    /// The first place on the line that far down.
    func location(at y: CGFloat) -> Int { lines.last { $0.top <= y + 1 }?.location ?? 0 }
}
