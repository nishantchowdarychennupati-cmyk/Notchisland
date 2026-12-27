import AVFoundation
import IOKit.hid

/// The angle of a MacBook's lid. The sensor isn't documented by Apple, so everything here copes with it not being there.
final class LidSensor: ObservableObject {
    static let shared = LidSensor()
    /// In degrees, or nil when this Mac doesn't say.
    @Published private(set) var angle: Double?
    /// Called once each time the lid goes back past the limit.
    var limit: Double?
    var onTilt: (() -> Void)?

    private var device: IOHIDDevice?
    private var manager: IOHIDManager?
    private var timer: Timer?
    private var users = 0
    private var wasPast: Bool?
    private let queue = DispatchQueue(label: "notchisland.lid")

    func start() {
        users += 1
        guard timer == nil else { return }
        queue.async { [weak self] in self?.find() }
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.read() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        users = max(users - 1, 0)
        guard users == 0 else { return }
        timer?.invalidate()
        timer = nil
        wasPast = nil
    }

    private func find() {
        guard device == nil else { return }
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x05AC, kIOHIDDeviceUsagePageKey: 0x20, kIOHIDDeviceUsageKey: 0x8A] as CFDictionary)
        guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess,
              let found = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return }
        self.manager = manager
        device = found.first { IOHIDDeviceOpen($0, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess && Self.value($0) != nil }
    }

    private static func value(_ device: IOHIDDevice) -> Double? {
        var report = [UInt8](repeating: 0, count: 8), length = CFIndex(8)
        guard IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 1, &report, &length) == kIOReturnSuccess, length >= 3 else { return nil }
        let degrees = Double(UInt16(report[1]) | UInt16(report[2]) << 8)
        return (0...360).contains(degrees) ? degrees : nil
    }

    private func read() {
        queue.async { [weak self] in
            guard let self, let device = self.device, let now = Self.value(device) else { return }
            DispatchQueue.main.async {
                if self.angle != now { self.angle = now }
                guard let limit = self.limit else { return self.wasPast = nil }
                // It has to be brought forward a little before it counts again.
                let past = now >= limit
                if past, self.wasPast == false { self.onTilt?() }
                if past || now < limit - 6 || self.wasPast == nil { self.wasPast = past }
            }
        }
    }
}

/// Small sounds, made here rather than played from files.
enum Chime {
    case done, needs, failed, bowl, tick, clear

    private static let engine = AVAudioEngine()
    private static let player = AVAudioPlayerNode()
    private static var isWired = false
    private static var rest: DispatchWorkItem?
    private static var made: [String: AVAudioPCMBuffer] = [:]
    private static let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!

    static func play(_ chime: Chime, volume: Double) {
        guard volume > 0.01 else { return }
        let sound = made["\(chime)"] ?? make(chime)
        made["\(chime)"] = sound
        guard let sound else { return }
        if !isWired {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            isWired = true
        }
        do { if !engine.isRunning { try engine.start() } } catch { return }
        player.volume = Float(volume)
        player.scheduleBuffer(sound, at: nil, options: .interrupts)
        player.play()
        // Sound hardware is only kept awake while something is ringing.
        rest?.cancel()
        let work = DispatchWorkItem { engine.stop() }
        rest = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(sound.frameLength) / 44100 + 1, execute: work)
    }

    /// Notes: when, pitch, how long it rings, loudness, and the overtones that give it its material.
    private static func make(_ chime: Chime) -> AVAudioPCMBuffer? {
        typealias Note = (at: Double, pitch: Double, ring: Double, level: Double, tones: [(Double, Double, Double)])
        let wood: [(Double, Double, Double)] = [(1, 1, 1), (3.93, 0.32, 0.28), (9.2, 0.08, 0.12)]
        let brass: [(Double, Double, Double)] = [(1, 1, 1), (2, 0.6, 0.8), (3, 0.42, 0.6), (4, 0.22, 0.45), (5, 0.1, 0.3)]
        let bowlTones: [(Double, Double, Double)] = [(1, 1, 1), (1.006, 0.7, 1), (2.71, 0.5, 0.6), (5.15, 0.22, 0.3), (8.4, 0.07, 0.15)]
        let notes: [Note]
        let length: Double
        switch chime {
        case .done: notes = [(0, 523.25, 0.5, 0.5, wood), (0.13, 659.25, 0.5, 0.5, wood), (0.26, 783.99, 0.9, 0.6, wood)]; length = 1.6
        case .needs: notes = [(0, 880, 0.3, 0.34, brass), (0.22, 1174.66, 0.55, 0.4, brass)]; length = 1.3
        case .failed: notes = [(0, 116.54, 0.34, 0.9, [(1, 1, 1), (1.5, 0.4, 0.4)]), (0.2, 87.31, 0.5, 0.9, [(1, 1, 1), (1.5, 0.3, 0.4)])]; length = 1.0
        case .bowl: notes = [(0, 220, 3.4, 0.55, bowlTones)]; length = 6
        case .tick: notes = [(0, 1900, 0.012, 0.25, [(1, 1, 1), (2.3, 0.6, 0.6)]), (0.045, 1300, 0.016, 0.22, [(1, 1, 1), (2.1, 0.5, 0.5)])]; length = 0.14
        case .clear: notes = [(0, 1046.5, 0.5, 0.3, wood)]; length = 0.8
        }
        let count = Int(length * 44100)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)), let out = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        for i in 0..<count {
            let t = Double(i) / 44100
            var sum = 0.0
            for note in notes where t >= note.at {
                let u = t - note.at, attack = min(u / (chime == .bowl ? 0.03 : 0.004), 1)
                for tone in note.tones { sum += sin(2 * .pi * note.pitch * tone.0 * u) * tone.1 * exp(-u / (note.ring * tone.2 * 0.45)) * note.level * attack }
            }
            out[i] = Float(tanh(sum * 0.55) * min((length - t) / 0.05, 1))
        }
        return buffer
    }
}
