import AudioToolbox
import CoreAudio
import Foundation

/// Knows when any app is using the microphone (calls, recordings) and can mute it for everyone.
/// Driven by CoreAudio listeners, so it costs nothing while idle.
final class MicMonitor: ObservableObject {
    @Published private(set) var isInUse = false
    @Published private(set) var isMuted = false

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
            if isInUse != (running != 0) { isInUse = running != 0 }
        }
        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &muteAddress, 0, nil, &size, &muted) == noErr {
            let value = muted != 0 || volumeBeforeMute != nil
            if isMuted != value { isMuted = value }
        }
    }
}
