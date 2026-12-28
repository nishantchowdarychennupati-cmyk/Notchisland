import AVFoundation
import Speech

/// Voice-to-text using Apple's speech recognizer (on-device when available).
final class DictationService: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var transcript = ""
    @Published private(set) var level: Float = 0
    @Published private(set) var errorMessage: String?
    /// What's missing when macOS doesn't let it listen.
    private(set) var missing: Permission?
    /// macOS could, but Dictation is switched off.
    private var isOff = false
    /// There's a switch for what's wrong.
    var canBePutRight: Bool { missing != nil || isOff }
    func putRight() {
        if let missing { PermissionCenter.shared.ask(missing) } else { SystemSettingsLink.openPane("com.apple.Keyboard-Settings.extension") }
    }

    var onFinished: ((String) -> Void)?
    /// Finishes by itself once you've stopped talking for this long.
    var stopsAfterSilence: TimeInterval?
    private var silence: DispatchWorkItem?

    private let prefs: Preferences
    // (Made on first use, so listening costs nothing until you speak.)
    private lazy var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private lazy var recognizer = SFSpeechRecognizer()
    private var lastLevelUpdate = Date.distantPast
    private var heard = Stretches<String>()
    /// (The last answers of one recording can come when the next has already begun.)
    private var session = 0

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    func toggle() {
        isRecording ? stop() : start()
    }

    func start() {
        errorMessage = nil
        missing = nil
        isOff = false
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == .authorized else {
                    self.missing = .speech
                    self.errorMessage = "Allow Speech Recognition in System Settings."
                    return
                }
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    DispatchQueue.main.async {
                        guard granted else {
                            self.missing = .microphone
                            self.errorMessage = "Allow Microphone access in System Settings."
                            return
                        }
                        self.begin()
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Speech recognition isn't available right now."
            return
        }
        transcript = ""
        heard = Stretches()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if prefs.dictationOnDevice && recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        if #available(macOS 13.0, *) { request.addsPunctuation = true }
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            errorMessage = "No microphone found."
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            request.append(buffer)
            self?.updateLevel(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            errorMessage = "Couldn't start the microphone."
            return
        }

        session += 1
        let mine = session
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.session == mine else { return }
                if let result, self.isRecording {
                    let said = result.bestTranscription.formattedString
                    self.heard.hear(said, text: said, isOver: result.speechRecognitionMetadata != nil)
                    let text = self.heard.all.joined(separator: " ")
                    if text != self.transcript {
                        self.transcript = text
                        self.waitForSilence(self.stopsAfterSilence)
                    }
                }
                if error != nil || result?.isFinal == true {
                    guard self.isRecording else { return }
                    self.stop()
                    if let error, self.transcript.isEmpty, SpeechWriter.isDictationOff(error) {
                        self.isOff = true
                        self.errorMessage = SpeechWriter.off
                    }
                }
            }
        }
        isRecording = true
        // Nobody said anything at all.
        waitForSilence(stopsAfterSilence.map { _ in 7 })
    }

    private func waitForSilence(_ seconds: TimeInterval?) {
        silence?.cancel()
        guard let seconds else { return }
        let work = DispatchWorkItem { [weak self] in self?.stop() }
        silence = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    /// `silently` throws away what was heard.
    func stop(silently: Bool = false) {
        silence?.cancel()
        guard isRecording else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        task = nil
        request = nil
        isRecording = false
        level = 0
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && !silently { onFinished?(text) }
    }

    func clear() {
        transcript = ""
        errorMessage = nil
    }

    private func updateLevel(_ buffer: AVAudioPCMBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastLevelUpdate) > 0.08, let data = buffer.floatChannelData?[0] else { return }
        lastLevelUpdate = now
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        var sum: Float = 0
        for i in 0..<count { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(count))
        let value = min(1, rms * 12)
        DispatchQueue.main.async { [weak self] in
            guard let self, abs(self.level - value) > 0.03 else { return }
            self.level = value
        }
    }
}
