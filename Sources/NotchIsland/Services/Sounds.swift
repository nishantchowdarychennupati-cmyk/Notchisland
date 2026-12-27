import AVFoundation
import Foundation

/// Stops the music after a while, fading it out first so it doesn't wake you.
final class SleepTimer: ObservableObject {
    @Published private(set) var endsAt: Date?
    private var work: DispatchWorkItem?
    private var fade: Timer?
    /// The music is getting quieter, or has stopped and the volume isn't back yet. (No volume display meanwhile.)
    @Published private(set) var isFading = false
    /// Where the volume was before that.
    private var before: Float?
    fileprivate let audio: SystemAudio
    fileprivate let media: MediaController

    init(audio: SystemAudio, media: MediaController) {
        self.audio = audio
        self.media = media
    }

    func start(after seconds: Double) {
        cancel()
        endsAt = Date().addingTimeInterval(seconds)
        let item = DispatchWorkItem { [weak self] in self?.finish() }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    func cancel() {
        work?.cancel()
        work = nil
        fade?.invalidate()
        fade = nil
        if endsAt != nil { endsAt = nil }
        // Changed your mind halfway: as loud as before.
        if let before { audio.setVolume(before) }
        settle()
    }

    /// The volume is where it was.
    fileprivate func settle() {
        guard isFading else { return }
        before = nil
        // (The sound system reports the last change a moment later.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in if let self, self.before == nil { self.isFading = false } }
    }
    fileprivate var isWaiting: Bool { before != nil }

    private func finish() {
        endsAt = nil
        guard media.isPlaying else { return }
        let level = audio.volume
        guard level > 0.02, audio.canSetVolume else { return media.setPlaying(false) }
        before = level
        isFading = true
        var step = 0
        let steps = 40
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            step += 1
            self.audio.setVolume(level * Float(steps - step) / Float(steps))
            guard step >= steps else { return }
            timer.invalidate()
            self.fade = nil
            if self.media.isPlaying { self.media.setPlaying(false) }
            self.restore(level, tries: 5)
        }
        RunLoop.main.add(t, forMode: .common)
        fade = t
    }
}

private extension SleepTimer {
    /// Turns the volume back to where it was, but only once the player has really stopped: someone may be asleep.
    func restore(_ level: Float, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.isWaiting else { return }
            if !self.media.isPlaying { self.audio.setVolume(level); return self.settle() }
            guard tries > 0 else { return self.settle() }
            if tries == 3 { self.media.setPlaying(false) }
            self.restore(level, tries: tries - 1)
        }
    }
}

/// Calm background sound made on the spot (no recordings, nothing to download): soft noise shaped into brown
/// noise, rain or waves.
final class FocusSounds: ObservableObject {
    enum Sound: String, CaseIterable, Identifiable {
        case brown, pink, rain, waves
        var id: Self { self }

        var title: String {
            switch self {
            case .brown: return "Deep Noise"
            case .pink: return "Soft Noise"
            case .rain: return "Rain"
            case .waves: return "Waves"
            }
        }

        var symbol: String {
            switch self {
            case .brown: return "waveform.path"
            case .pink: return "waveform"
            case .rain: return "cloud.rain.fill"
            case .waves: return "water.waves"
            }
        }
    }

    @Published private(set) var playing: Sound?
    private var engine: AVAudioEngine?
    private var fade: Timer?
    private var moved: NSObjectProtocol?

    /// Headphones connected or unplugged: macOS stops the engine, so it starts again on the new output.
    private func follow(_ engine: AVAudioEngine) {
        if let moved { NotificationCenter.default.removeObserver(moved) }
        moved = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self, weak engine] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let self, let engine, self.engine === engine, !engine.isRunning, let sound = self.playing else { return }
                self.play(sound)
            }
        }
    }

    func toggle(_ sound: Sound) {
        playing == sound ? stop() : play(sound)
    }

    func play(_ sound: Sound) {
        fade?.invalidate()
        engine?.stop()
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let left = Generator(sound: sound, seed: 0x9E37_79B9, rate: rate), right = Generator(sound: sound, seed: 0x7F4A_7C15, rate: rate)
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            for (channel, buffer) in list.enumerated() {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let generator = channel == 0 ? left : right
                for i in 0..<Int(frames) { data[i] = generator.next() }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        guard (try? engine.start()) != nil else { self.engine = nil; playing = nil; return }
        self.engine = engine
        playing = sound
        follow(engine)
        glide(to: 0.55, over: 1.2)
    }

    func stop() {
        guard playing != nil else { return }
        playing = nil
        glide(to: 0, over: 0.8) { [weak self] in
            self?.engine?.stop()
            self?.engine = nil
        }
    }

    private func glide(to target: Float, over seconds: Double, then: (() -> Void)? = nil) {
        fade?.invalidate()
        guard let mixer = engine?.mainMixerNode else { return }
        let from = mixer.outputVolume, steps = 24
        var step = 0
        let t = Timer(timeInterval: seconds / Double(steps), repeats: true) { timer in
            step += 1
            mixer.outputVolume = from + (target - from) * Float(step) / Float(steps)
            if step >= steps {
                timer.invalidate()
                then?()
            }
        }
        RunLoop.main.add(t, forMode: .common)
        fade = t
    }

    /// Runs on the audio thread: plain arithmetic only, no allocation.
    private final class Generator {
        private let sound: Sound
        private let rate: Double
        private var state: UInt32
        private var brown: Float = 0
        private var b0: Float = 0, b1: Float = 0, b2: Float = 0
        private var last: Float = 0
        private var drop: Float = 0, dropTone: Float = 0
        private var time: Double = 0

        init(sound: Sound, seed: UInt32, rate: Double) {
            self.sound = sound
            self.rate = rate
            state = seed
            time = Double(seed % 7)
        }

        private func white() -> Float {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            return Float(Int32(bitPattern: state)) / Float(Int32.max)
        }

        private func pink(_ w: Float) -> Float {
            b0 = 0.99765 * b0 + w * 0.0990460
            b1 = 0.96300 * b1 + w * 0.2965164
            b2 = 0.57000 * b2 + w * 1.0526913
            return (b0 + b1 + b2 + w * 0.1848) * 0.16
        }

        func next() -> Float {
            let w = white()
            switch sound {
            case .brown:
                brown = (brown + 0.02 * w) / 1.02
                return brown * 2.6
            case .pink:
                return pink(w)
            case .rain:
                // A steady hiss with the rumble taken out, and single drops on top.
                let p = pink(w)
                let hiss = p - last
                last = p
                if state % 5200 == 0 { drop = 0.5 + 0.5 * abs(w) }
                drop *= 0.9965
                dropTone = dropTone * 0.72 + white() * 0.28
                return hiss * 1.5 + p * 0.22 + drop * dropTone * 0.55
            case .waves:
                time += 1 / rate
                // Two slow swells that never quite line up, so no two waves are the same.
                let swell = Float(0.5 + 0.5 * sin(time * 0.52) * (0.65 + 0.35 * sin(time * 0.19 + 1)))
                brown = (brown + 0.02 * w) / 1.02
                return brown * (0.7 + 1.5 * swell) + pink(w) * 0.42 * swell * swell
            }
        }
    }
}
