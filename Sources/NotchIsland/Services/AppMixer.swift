import AppKit
import AudioToolbox
import CoreAudio
import Foundation
import os

/// A volume slider for each app that's making sound.
///
/// macOS has no such control, but since 14.2 an app may tap another's sound: the original is silenced and
/// played again here at the level you chose. That happens only for apps you've actually turned down; leave
/// a slider at the top and nothing touches that app. (While one is turned down, macOS shows its
/// audio-recording dot. Nothing is recorded or kept.)
final class AppMixer: ObservableObject {
    struct App: Identifiable, Equatable {
        /// The app's bundle identifier.
        let id: String
        let name: String
        fileprivate let objects: [AudioObjectID]
        var isPlaying: Bool
    }

    @Published private(set) var apps: [App] = []
    /// Levels below full, by app.
    @Published private(set) var levels: [String: Float] = [:]
    /// macOS refused (the permission was turned down).
    @Published private(set) var problem: String?

    private var taps: [String: AnyObject] = [:] {
        didSet {
            guard #available(macOS 14.2, *) else { return }
            EqualiserKeeper.shared.leaveOut(taps.values.compactMap { $0 as? VolumeTap }.flatMap(\.objects))
        }
    }
    private let queue = DispatchQueue(label: "notchisland.mixer", qos: .userInitiated)
    private var watching = false
    private var visible = false

    var isAvailable: Bool { if #available(macOS 14.2, *) { return true } else { return false } }

    func level(of app: App) -> Float { levels[app.id] ?? 1 }

    /// Follows which apps are playing while the mixer is on screen.
    func setVisible(_ on: Bool) {
        visible = on
        guard on, #available(macOS 14.2, *) else { return }
        // Permission may have been given since.
        problem = nil
        watch()
        refresh()
    }

    func set(_ level: Float, for app: App) {
        let value = min(max(level, 0), 1)
        levels[app.id] = value >= 0.995 ? nil : value
        guard #available(macOS 14.2, *) else { return }
        if value >= 0.995 {
            if let tap = taps.removeValue(forKey: app.id) as? VolumeTap { queue.async { tap.stop() } }
        } else if let tap = taps[app.id] as? VolumeTap {
            tap.gain = value
        } else {
            let tap = VolumeTap(objects: app.objects, gain: value)
            taps[app.id] = tap
            queue.async { [weak self] in
                guard !tap.start() else { return }
                tap.stop()
                DispatchQueue.main.async {
                    self?.taps[app.id] = nil
                    self?.levels[app.id] = nil
                    self?.problem = "macOS has to allow NotchIsland to handle the sound of other apps."
                }
            }
        }
    }

    func refresh() {
        guard #available(macOS 14.2, *) else { return }
        queue.async { [weak self] in
            let processes = Self.processes()
            DispatchQueue.main.async { self?.show(processes) }
        }
    }

    // MARK: Which apps

    private struct Process {
        let object: AudioObjectID
        let pid: pid_t
        let bundleID: String
        let playing: Bool
    }

    private func show(_ processes: [Process]) {
        let running = NSWorkspace.shared.runningApplications
        var found: [String: App] = [:]
        for process in processes where process.pid != ProcessInfo.processInfo.processIdentifier {
            guard let owner = Self.owner(of: process, among: running), let id = owner.bundleIdentifier else { continue }
            let known = found[id]
            found[id] = App(id: id, name: owner.localizedName ?? id, objects: (known?.objects ?? []) + [process.object],
                            isPlaying: (known?.isPlaying ?? false) || process.playing)
        }
        let list = found.values.filter { $0.isPlaying || levels[$0.id] != nil }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
        if apps != list { apps = list }
        guard #available(macOS 14.2, *) else { return }
        for (id, tap) in taps {
            guard let tap = tap as? VolumeTap else { continue }
            if let app = found[id] {
                // Browsers start new helpers as you go; the level you chose has to cover those too.
                if Set(app.objects) != Set(tap.objects) {
                    taps[id] = nil
                    queue.async { tap.stop() }
                    set(tap.gain, for: app)
                }
            } else {
                // An app that quit takes its tap with it.
                taps[id] = nil
                levels[id] = nil
                queue.async { tap.stop() }
            }
        }
    }

    /// Browsers play sound from helper processes; credit it to the app you know.
    private static func owner(of process: Process, among running: [NSRunningApplication]) -> NSRunningApplication? {
        if process.bundleID.hasPrefix("com.apple.WebKit") {
            return running.first { $0.bundleIdentifier == "com.apple.Safari" }
        }
        if let app = running.first(where: { $0.processIdentifier == process.pid }), app.activationPolicy != .prohibited { return app }
        return running.filter { $0.activationPolicy == .regular }
            .first { app in app.bundleIdentifier.map { process.bundleID.hasPrefix($0) } ?? false }
    }

    @available(macOS 14.2, *)
    private static func processes() -> [Process] {
        var address = property(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var pid: pid_t = 0, playing: UInt32 = 0
            var pidAddress = property(kAudioProcessPropertyPID), playingAddress = property(kAudioProcessPropertyIsRunningOutput)
            var pidSize = UInt32(MemoryLayout<pid_t>.size), playingSize = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &pidAddress, 0, nil, &pidSize, &pid) == noErr else { return nil }
            AudioObjectGetPropertyData(id, &playingAddress, 0, nil, &playingSize, &playing)
            return Process(object: id, pid: pid, bundleID: text(id, kAudioProcessPropertyBundleID) ?? "", playing: playing != 0)
        }
    }

    @available(macOS 14.2, *)
    private func watch() {
        guard !watching else { return }
        watching = true
        var list = Self.property(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, .main) { [weak self] _, _ in
            guard let self, self.visible || !self.taps.isEmpty else { return }
            self.refresh()
        }
        // Another output (headphones plugged in) needs the taps set up again on it.
        var output = Self.property(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &output, .main) { [weak self] _, _ in
            guard let self else { return }
            let taps = self.taps.values.compactMap { $0 as? VolumeTap }
            self.queue.asyncAfter(deadline: .now() + 0.4) {
                for tap in taps {
                    tap.stop()
                    _ = tap.start()
                }
            }
        }
    }

    // MARK: Core Audio

    fileprivate static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    fileprivate static func text(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = property(selector), value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &address, 0, nil, &size, $0) }
        guard status == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }
}

/// Plays one app's sound again at another level, with the original silenced.
@available(macOS 14.2, *)
final class VolumeTap {
    /// Read on the audio thread; a plain aligned float, so it's never half-written.
    var gain: Float
    private var current: Float
    let objects: [AudioObjectID]
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    /// `objects` are then the ones that are left alone.
    private let isForAllOthers: Bool

    // The equaliser goes over the sound here, too. Its settings are handed over without ever holding up the audio thread.
    private static let players = NSHashTable<VolumeTap>.weakObjects()
    private static let equaliser = Locked(EqualiserSettings())
    private let next = OSAllocatedUnfairLock<EqualiserSettings?>(initialState: nil)
    private var engine = EqualiserEngine()
    private var equalises = false
    private var rate = 48_000.0
    private static let most = 8192
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: VolumeTap.most * 2)

    init(objects: [AudioObjectID], gain: Float, isForAllOthers: Bool = false) {
        self.objects = objects
        self.gain = gain
        self.isForAllOthers = isForAllOthers
        current = 1
        scratch.initialize(repeating: 0, count: Self.most * 2)
        let now = Self.equaliser.with { $0 }
        next.withLock { $0 = now }
        Self.players.add(self)
    }
    deinit { scratch.deallocate() }

    /// (On the main thread.)
    static func share(_ settings: EqualiserSettings) {
        equaliser.with { $0 = settings }
        for player in players.allObjects { player.next.withLock { $0 = settings } }
    }

    /// NotchIsland as Core Audio sees it: what it plays must never come back in.
    static func ownProcess() -> AudioObjectID? {
        var address = AppMixer.property(kAudioHardwarePropertyTranslatePIDToProcessObject), pid = ProcessInfo.processInfo.processIdentifier, id = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    func start() -> Bool {
        let description = isForAllOthers ? CATapDescription(stereoGlobalTapButExcludeProcesses: objects) : CATapDescription(stereoMixdownOfProcesses: objects)
        description.uuid = UUID()
        description.name = "NotchIsland volume"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        guard AudioHardwareCreateProcessTap(description, &tapID) == noErr, tapID != kAudioObjectUnknown else { return false }

        var output = AudioObjectID(kAudioObjectUnknown), address = AppMixer.property(kAudioHardwarePropertyDefaultOutputDevice)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &output) == noErr,
              let uid = AppMixer.text(output, kAudioDevicePropertyDeviceUID) else { return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "NotchIsland Volume",
            kAudioAggregateDeviceUIDKey: "NotchIsland-Volume-\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]]
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID) == noErr else { return false }
        var nominal = AppMixer.property(kAudioDevicePropertyNominalSampleRate), rateSize = UInt32(MemoryLayout<Double>.size), found = 0.0
        if AudioObjectGetPropertyData(deviceID, &nominal, 0, nil, &rateSize, &found) == noErr, found > 0 { rate = found }
        let status = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) { [unowned self] _, input, _, output, _ in
            self.render(input, output)
        }
        guard status == noErr, let procID else { return false }
        return AudioDeviceStart(deviceID, procID) == noErr
    }

    func stop() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        deviceID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Copies the tapped sound to the speakers, scaled. Runs on the audio thread.
    private func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) {
        let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let targets = UnsafeMutableAudioBufferListPointer(output)
        // The tap comes last, after any microphone the output device has.
        guard let source = sources.last, let from = source.mData?.assumingMemoryBound(to: Float.self), source.mNumberChannels > 0 else { return }
        let sourceChannels = Int(source.mNumberChannels)
        let sourceFrames = Int(source.mDataByteSize) / MemoryLayout<Float>.size / sourceChannels
        let goal = gain, begin = current
        if let new = next.withLockIfAvailable({ value -> EqualiserSettings? in defer { value = nil }; return value }), let new {
            equalises = new.isOn && !new.isFlat
            engine.set(new, rate: rate)
        }
        let isChanged = equalises && sourceFrames <= Self.most
        if isChanged {
            for frame in 0..<sourceFrames {
                let left = from[frame * sourceChannels], right = from[frame * sourceChannels + min(1, sourceChannels - 1)]
                (scratch[frame * 2], scratch[frame * 2 + 1]) = engine.run(left, right)
            }
        }
        var firstChannel = 0
        for target in targets {
            guard let to = target.mData?.assumingMemoryBound(to: Float.self), target.mNumberChannels > 0 else { continue }
            let channels = Int(target.mNumberChannels)
            let frames = Int(target.mDataByteSize) / MemoryLayout<Float>.size / channels
            for frame in 0..<frames {
                // Glide to a new level over the buffer, so moving the slider never clicks.
                let level = begin + (goal - begin) * Float(frame) / Float(max(frames, 1))
                for channel in 0..<channels {
                    let index = firstChannel + channel
                    guard frame < sourceFrames, index < 2 else { to[frame * channels + channel] = 0; continue }
                    to[frame * channels + channel] = (isChanged ? scratch[frame * 2 + index] : from[frame * sourceChannels + min(index, sourceChannels - 1)]) * level
                }
            }
            firstChannel += channels
        }
        current = goal
    }
}
