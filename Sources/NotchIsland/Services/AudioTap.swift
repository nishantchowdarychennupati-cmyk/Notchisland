import Accelerate
import AudioToolbox
import Combine
import CoreAudio
import Foundation

/// Listens to what the Mac is playing so the visualizer moves with the actual music.
///
/// Uses Core Audio's system-audio tap (macOS 14.2+), which asks once for "System Audio Recording"
/// permission. Nothing is recorded or stored: each slice of sound is turned into six loudness levels
/// (bass → treble) and thrown away. It only runs while music is playing and the visualizer is on screen.
final class AudioTap: ObservableObject {
    static let bandCount = 6

    /// 0…1 per band, bass first, about 30 times a second. A plain stream rather than a published value,
    /// so the bars can follow it without SwiftUI re-evaluating any views.
    let levels = PassthroughSubject<[Float], Never>()
    @Published private(set) var isActive = false
    /// True when the tap couldn't start (older macOS, or permission declined): the visualizer animates on its own.
    @Published private(set) var unavailable = false
    /// True while sound is actually coming through. (Without permission macOS hands the tap silence,
    /// so the visualizer falls back to its own animation instead of sitting flat.)
    @Published private(set) var hasSignal = false
    private var lastSignal = Date.distantPast

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "notchisland.audiotap", qos: .userInteractive)

    private let fftSize = 1024
    private var setup: vDSP_DFT_Setup?
    private var window: [Float]
    private var samples: [Float] = []
    private var sampleRate: Double = 48_000
    private var peaks = [Float](repeating: 0.05, count: AudioTap.bandCount)
    private var smoothed = [Float](repeating: 0, count: AudioTap.bandCount)
    private var lastPublish = Date.distantPast

    init() {
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: fftSize, isHalfWindow: false)
        setup = vDSP_DFT_zrop_CreateSetup(nil, vDSP_Length(fftSize), .FORWARD)
        watchOutputDevice()
    }

    /// Switching output (AirPods connecting, plugging in headphones) needs a fresh tap on the new device.
    private func watchOutputDevice() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            guard let self else { return }
            // Another output may well work where the last one didn't.
            self.failures = 0
            self.unavailable = false
            guard self.isActive else { return }
            self.stop()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.start() }
        }
    }

    deinit {
        teardown()
        if let setup { vDSP_DFT_DestroySetup(setup) }
    }

    func setRunning(_ run: Bool) {
        if run { start() } else { stop() }
    }

    /// Creating the tap can block for as long as the permission prompt is on screen (and stopping can take
    /// a moment too), so both happen here. On the main thread they froze the whole island.
    private let setupQueue = DispatchQueue(label: "notchisland.audiotap.setup", qos: .userInitiated)
    private var wantsRunning = false
    private var isStarting = false
    private var failures = 0

    func start() {
        wantsRunning = true
        guard !isActive, !isStarting, !unavailable else { return }
        guard #available(macOS 14.2, *) else { unavailable = true; return }
        isStarting = true
        setupQueue.async { [weak self] in
            guard let self else { return }
            let ok = self.startTap()
            if !ok { self.teardown() }
            DispatchQueue.main.async {
                self.isStarting = false
                guard ok else {
                    // Often just a moment without a sound output. Try again later, a few times.
                    self.unavailable = true
                    self.failures += 1
                    if self.failures < 5 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(self.failures) * 15) { [weak self] in self?.unavailable = false } }
                    return
                }
                self.failures = 0
                self.isActive = true
                // The music stopped while the tap was starting.
                if !self.wantsRunning { self.stop() }
            }
        }
    }

    func stop() {
        wantsRunning = false
        guard isActive else { return }
        isActive = false
        if hasSignal { hasSignal = false }
        levels.send(Array(repeating: 0, count: Self.bandCount))
        setupQueue.async { [weak self] in self?.teardown() }
    }

    private func teardown() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown, #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Lets the user retry after granting permission.
    func resetAvailability() {
        unavailable = false
    }

    // MARK: Setting up the tap

    @available(macOS 14.2, *)
    private func startTap() -> Bool {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "NotchIsland visualizer"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tap = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr, tap != kAudioObjectUnknown else { return false }
        tapID = tap
        readSampleRate()

        guard let outputUID = Self.defaultOutputUID() else { return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchIsland Visualizer",
            kAudioAggregateDeviceUIDKey: "NotchIsland-Visualizer-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: description.uuid.uuidString]]
        ]
        var device = AudioObjectID(kAudioObjectUnknown)
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else { return false }
        aggregateID = device

        var proc: AudioDeviceIOProcID?
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }
        guard status == noErr, let proc else { return false }
        procID = proc
        return AudioDeviceStart(device, proc) == noErr
    }

    @available(macOS 14.2, *)
    private func readSampleRate() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        if AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 {
            sampleRate = format.mSampleRate
        }
    }

    private static func defaultOutputUID() -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return nil }
        var uidAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                                    mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &uid) { AudioObjectGetPropertyData(device, &uidAddress, 0, nil, &size, $0) }
        guard status == noErr, let value = uid?.takeRetainedValue() else { return nil }
        return value as String
    }

    // MARK: Turning sound into levels

    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let buffer = list.first, let data = buffer.mData else { return }
        let channels = Int(max(buffer.mNumberChannels, 1))
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        let pointer = data.assumingMemoryBound(to: Float.self)
        var i = 0
        while i < count {
            var sum: Float = 0
            for c in 0..<channels where i + c < count { sum += pointer[i + c] }
            samples.append(sum / Float(channels))
            i += channels
        }
        guard samples.count >= fftSize else { return }
        let frame = Array(samples.suffix(fftSize))
        samples.removeAll(keepingCapacity: true)

        let now = Date()
        guard now.timeIntervalSince(lastPublish) >= 1.0 / 30.0 else { return }
        lastPublish = now
        analyze(frame)
    }

    private func analyze(_ frame: [Float]) {
        guard let setup else { return }
        let half = fftSize / 2
        let windowed = vDSP.multiply(frame, window)
        var realIn = [Float](repeating: 0, count: half)
        var imagIn = [Float](repeating: 0, count: half)
        for k in 0..<half {
            realIn[k] = windowed[2 * k]
            imagIn[k] = windowed[2 * k + 1]
        }
        var realOut = [Float](repeating: 0, count: half)
        var imagOut = [Float](repeating: 0, count: half)
        vDSP_DFT_Execute(setup, realIn, imagIn, &realOut, &imagOut)

        var magnitudes = [Float](repeating: 0, count: half)
        for k in 0..<half { magnitudes[k] = sqrt(realOut[k] * realOut[k] + imagOut[k] * imagOut[k]) }

        // Bass, low-mid, mid, upper-mid, presence, treble.
        let edges: [Double] = [30, 120, 350, 900, 2_200, 5_500, 14_000]
        let binWidth = sampleRate / Double(fftSize)
        var bands = [Float](repeating: 0, count: Self.bandCount)
        for b in 0..<Self.bandCount {
            let lo = max(1, Int(edges[b] / binWidth))
            let hi = min(half - 1, max(lo + 1, Int(edges[b + 1] / binWidth)))
            var total: Float = 0
            for k in lo..<hi { total += magnitudes[k] }
            bands[b] = log10(1 + total / Float(hi - lo))
        }

        for b in 0..<Self.bandCount {
            // Adaptive ceiling per band so quiet and loud songs both fill the bars.
            peaks[b] = max(bands[b], peaks[b] * 0.995, 0.02)
            let target = min(bands[b] / peaks[b], 1)
            // Jump up quickly on beats, fall back gently.
            smoothed[b] = target > smoothed[b] ? smoothed[b] + (target - smoothed[b]) * 0.75
                                               : smoothed[b] + (target - smoothed[b]) * 0.25
        }
        let now = Date()
        if bands.reduce(0, +) > 0.0004 { lastSignal = now }
        let signal = now.timeIntervalSince(lastSignal) < 1.5
        let values = smoothed
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive else { return }
            self.levels.send(values)
            if self.hasSignal != signal { self.hasSignal = signal }
        }
    }
}
