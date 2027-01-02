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

/// Calm background sound made on the spot (no recordings, nothing to download): soft noise shaped into rain, waves, a fire…
/// As many at once as you like, each as loud as you like.
final class FocusSounds: ObservableObject {
    enum Sound: String, CaseIterable, Identifiable {
        case rain, waves, wind, fire, night, pink, brown
        var id: Self { self }

        var title: String {
            switch self {
            case .brown: return "Deep Noise"
            case .pink: return "Soft Noise"
            case .rain: return "Rain"
            case .waves: return "Waves"
            case .wind: return "Wind"
            case .fire: return "Fireplace"
            case .night: return "Night"
            }
        }

        var symbol: String {
            switch self {
            case .brown: return "waveform.path"
            case .pink: return "waveform"
            case .rain: return "cloud.rain.fill"
            case .waves: return "water.waves"
            case .wind: return "wind"
            case .fire: return "flame.fill"
            case .night: return "moon.stars.fill"
            }
        }
    }

    /// Those that are on, and how loud each is.
    @Published private(set) var levels: [Sound: Double] = [:]
    /// Whether there's anything to hear. (What the rest of the app goes by.)
    @Published private(set) var isOn = false
    private var engine: AVAudioEngine?
    private var end: DispatchWorkItem?
    private var moved: NSObjectProtocol?
    private let mix = Mix()
    private static let usual = 0.55

    /// How loud each is meant to be. Written here and read by the audio thread, which glides there.
    private final class Mix {
        let wanted = UnsafeMutablePointer<Float>.allocate(capacity: Sound.allCases.count)
        init() { wanted.initialize(repeating: 0, count: Sound.allCases.count) }
        deinit { wanted.deallocate() }
    }

    /// Headphones connected or unplugged: macOS stops the engine, so it starts again on the new output.
    private func follow(_ engine: AVAudioEngine) {
        if let moved { NotificationCenter.default.removeObserver(moved) }
        moved = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self, weak engine] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let self, let engine, self.engine === engine, !engine.isRunning, self.isOn else { return }
                self.engine = nil
                self.start()
            }
        }
    }

    func toggle(_ sound: Sound) { set(sound, levels[sound] == nil ? memory[sound] ?? Self.usual : 0) }
    /// How loud it was the last time.
    private var memory: [Sound: Double] = [:]

    func set(_ sound: Sound, _ level: Double) {
        let level = min(max(level, 0), 1)
        levels[sound] = level > 0.01 ? level : nil
        if level > 0.01 { memory[sound] = level }
        // (Ears don't hear evenly: half the way is half as loud, not half the power.)
        mix.wanted[Sound.allCases.firstIndex(of: sound)!] = level > 0.01 ? Float(level * level * 1.9) : 0
        let on = !levels.isEmpty
        if isOn != on { isOn = on }
        end?.cancel()
        if on { start() } else {
            let work = DispatchWorkItem { [weak self] in self?.engine?.stop(); self?.engine = nil }
            end = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
        }
    }

    func stop() { for sound in levels.keys { set(sound, 0) } }

    private func start() {
        guard engine == nil else { return }
        let engine = AVAudioEngine(), rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let all = Sound.allCases, count = all.count, mix = mix
        let left = all.map { Generator(sound: $0, seed: 0x9E37_79B9, rate: rate) }, right = all.map { Generator(sound: $0, seed: 0x7F4A_7C15, rate: rate) }
        let glide = Float(1 - exp(-1 / (rate * 0.35)))
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            for (channel, buffer) in list.enumerated() {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
                for i in 0..<Int(frames) { data[i] = 0 }
                for k in 0..<count {
                    let one = channel == 0 ? left[k] : right[k], wanted = mix.wanted[k]
                    guard wanted > 0 || one.level > 0.0001 else { continue }
                    for i in 0..<Int(frames) { one.level += (wanted - one.level) * glide; data[i] += one.next() * one.level }
                }
                // (Several at once add up. This keeps them from ever crackling.)
                for i in 0..<Int(frames) { let x = data[i]; data[i] = x / (1 + abs(x) * 0.35) }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { levels = [:]; isOn = false; return }
        self.engine = engine
        follow(engine)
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
        private var low: Float = 0, lower: Float = 0, pop: Float = 0, hum: Float = 0
        fileprivate var level: Float = 0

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
            case .wind:
                time += 1 / rate
                // Gusts: a soft noise whose brightness rises and falls with its strength.
                let gust = Float(0.5 + 0.28 * sin(time * 0.31) + 0.22 * sin(time * 0.83 + 2 * sin(time * 0.11)))
                let open = 0.012 + 0.05 * gust * gust
                low += (w - low) * open
                lower += (low - lower) * open
                return lower * (1.9 + 3.2 * gust)
            case .fire:
                brown = (brown + 0.02 * w) / 1.02
                // Small crackles all the time, and now and then a log that snaps.
                if state % 2600 == 0 { pop = 0.25 + 0.5 * abs(w) } else if state % 61_000 == 0 { pop = 1.3 }
                pop *= 0.985
                low = low * 0.45 + white() * 0.55
                return brown * 2.1 + low * pop * 0.95
            case .night:
                time += 1 / rate
                // Crickets: three short chirps and a pause, far away behind a faint breeze.
                let beat = time.truncatingRemainder(dividingBy: 1.35), chirp = beat < 0.48 ? max(sin(beat / 0.16 * 2 * .pi - .pi / 2) * 0.5 + 0.5, 0) : 0
                hum += (Float(chirp) - hum) * 0.004
                let tone = Float(sin(time * 2 * .pi * 4350) * 0.7 + sin(time * 2 * .pi * 4540) * 0.3)
                return tone * hum * 0.1 + pink(w) * 0.22
            }
        }
    }
}
