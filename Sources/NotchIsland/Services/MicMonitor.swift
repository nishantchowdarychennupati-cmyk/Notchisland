import AudioToolbox
import CoreAudio
import CoreMediaIO
import Foundation

/// Knows when any app is using the microphone (calls, recordings) and can mute it for everyone.
/// Driven by CoreAudio listeners, so it costs nothing while idle.
final class MicMonitor: ObservableObject {
    @Published private(set) var isInUse = false
    @Published private(set) var isMuted = false
    /// When the current call or recording began.
    private(set) var startedAt: Date?

    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var runningListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var volumeBeforeMute: Float32?

    private var defaultInputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var runningAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeInput,
        mElement: kAudioObjectPropertyElementMain
    )
    private var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyVolumeScalar,
        mScope: kAudioDevicePropertyScopeInput,
        mElement: kAudioObjectPropertyElementMain
    )

    init() {
        attach()
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, DispatchQueue.main) { [weak self] _, _ in
            self?.attach()
        }
    }

    func toggleMute() {
        setMuted(!isMuted)
    }

    func setMuted(_ mute: Bool) {
        var settable: DarwinBoolean = false
        if AudioObjectIsPropertySettable(deviceID, &muteAddress, &settable) == noErr, settable.boolValue {
            var value: UInt32 = mute ? 1 : 0
            AudioObjectSetPropertyData(deviceID, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        } else {
            // Some microphones have no mute switch: turn the input level down instead.
            var size = UInt32(MemoryLayout<Float32>.size)
            if mute {
                var current: Float32 = 0
                AudioObjectGetPropertyData(deviceID, &volumeAddress, 0, nil, &size, &current)
                volumeBeforeMute = current
                var zero: Float32 = 0
                AudioObjectSetPropertyData(deviceID, &volumeAddress, 0, nil, size, &zero)
            } else {
                var restore = volumeBeforeMute ?? 0.75
                AudioObjectSetPropertyData(deviceID, &volumeAddress, 0, nil, size, &restore)
                volumeBeforeMute = nil
            }
            isMuted = mute
        }
        readState()
    }

    private func attach() {
        if deviceID != kAudioObjectUnknown {
            if let block = runningListener { AudioObjectRemovePropertyListenerBlock(deviceID, &runningAddress, DispatchQueue.main, block) }
            if let block = muteListener { AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddress, DispatchQueue.main, block) }
        }
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return }
        deviceID = id
        let running: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readState() }
        let mute: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readState() }
        AudioObjectAddPropertyListenerBlock(id, &runningAddress, DispatchQueue.main, running)
        AudioObjectAddPropertyListenerBlock(id, &muteAddress, DispatchQueue.main, mute)
        runningListener = running
        muteListener = mute
        readState()
    }

    private func readState() {
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &runningAddress, 0, nil, &size, &running) == noErr {
            if isInUse != (running != 0) {
                startedAt = running != 0 ? Date() : nil
                isInUse = running != 0
            }
        }
        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &muteAddress, 0, nil, &size, &muted) == noErr {
            let value = muted != 0 || volumeBeforeMute != nil
            if isMuted != value { isMuted = value }
        }
    }
}

/// Knows when any app is using a camera. Event-driven, like the microphone.
final class CameraWatch: ObservableObject {
    @Published private(set) var isInUse = false

    /// Finding cameras loads their drivers, which can take a while, so it all happens here.
    private let queue = DispatchQueue(label: "notchisland.camerawatch", qos: .utility)
    private var devices = Set<CMIOObjectID>()
    private static let any = CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard)
    private static let every = CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard)

    init() {
        queue.async { [weak self, queue] in
            self?.attach()
            var list = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), mScope: Self.any, mElement: Self.every)
            CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &list, queue) { [weak self] _, _ in
                self?.attach()
            }
        }
    }

    private func attach() {
        var address = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices), mScope: Self.any, mElement: Self.every)
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &address, 0, nil, &size) == 0, size > 0 else { return }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &address, 0, nil, size, &used, &ids) == 0 else { return }
        for id in ids where !devices.contains(id) {
            devices.insert(id)
            var running = Self.running
            CMIOObjectAddPropertyListenerBlock(id, &running, queue) { [weak self] _, _ in self?.read() }
        }
        devices.formIntersection(ids)
        read()
    }

    private static var running: CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere), mScope: any, mElement: every)
    }

    private func read() {
        let on = devices.contains { id in
            var address = Self.running, value: UInt32 = 0, used: UInt32 = 0
            return CMIOObjectGetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == 0 && value != 0
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isInUse != on else { return }
            self.isInUse = on
        }
    }
}
