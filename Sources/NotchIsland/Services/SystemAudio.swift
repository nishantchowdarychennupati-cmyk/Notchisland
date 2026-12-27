import AudioToolbox
import CoreAudio
import Foundation

/// Output volume, mute and output device, driven by CoreAudio property listeners (no polling).
final class SystemAudio: ObservableObject {
    @Published private(set) var volume: Float = 0
    @Published private(set) var isMuted = false
    @Published private(set) var outputName = ""
    @Published private(set) var outputSymbol = "speaker.wave.2.fill"

    struct OutputDevice: Identifiable, Hashable {
        let id: AudioObjectID
        let name: String
        let symbol: String
    }
    /// Every device you can play sound through (speakers, AirPods, AirPlay, displays…).
    @Published private(set) var outputs: [OutputDevice] = []
    var currentOutputID: AudioObjectID { deviceID }

    var onVolumeChange: ((Float, Bool) -> Void)?
    var onOutputChange: ((String, String) -> Void)?
    /// The headphones that were playing are gone (their name), and sound now comes out of something everyone can hear.
    /// Returns whether that has been dealt with, so that the new output needn't be announced as well.
    var onHeadphonesGone: ((String) -> Bool)?

    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var muteListener: AudioObjectPropertyListenerBlock?
    private var ready = false

    private var defaultDeviceAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )
    private var muteAddress = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
    )

    init() {
        attachToDefaultDevice(announce: false)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, DispatchQueue.main) { [weak self] _, _ in
            self?.attachToDefaultDevice(announce: true)
        }
        var devicesAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                        mScope: kAudioObjectPropertyScopeGlobal,
                                                        mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, DispatchQueue.main) { [weak self] _, _ in
            self?.refreshOutputs()
        }
        refreshOutputs()
        // Ignore the burst of callbacks that can happen right after launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.ready = true }
    }

    func setVolume(_ value: Float) {
        var v = min(max(value, 0), 1)
        let size = UInt32(MemoryLayout<Float32>.size)
        AudioObjectSetPropertyData(deviceID, &volumeAddress, 0, nil, size, &v)
        if isMuted && v > 0 {
            var off: UInt32 = 0
            AudioObjectSetPropertyData(deviceID, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &off)
        }
    }

    /// False for outputs without a software volume (e.g. many HDMI/DisplayPort monitors).
    /// (Read when the output changes. Views ask for this each time they redraw, and asking the sound system then
    /// made the player hesitate.)
    @Published private(set) var canSetVolume = false

    func toggleMute() {
        var value: UInt32 = isMuted ? 0 : 1
        AudioObjectSetPropertyData(deviceID, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// Makes a device the Mac's sound output (and alert sound output).
    func selectOutput(_ id: AudioObjectID) {
        var device = id
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, 0, nil, size, &device)
        var systemAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                                       mScope: kAudioObjectPropertyScopeGlobal,
                                                       mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &systemAddress, 0, nil, size, &device)
    }

    func refreshOutputs() {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return }
        let list: [OutputDevice] = ids.compactMap { id in
            guard hasOutput(id) else { return nil }
            let name = deviceName(id)
            // Leave out NotchIsland's own (hidden) visualizer device and system helper devices.
            guard !name.hasPrefix("NotchIsland"), !name.hasPrefix("CADefaultDevice") else { return nil }
            return OutputDevice(id: id, name: name, symbol: symbol(for: name, transport: transportType(id)))
        }
        if list != outputs { outputs = list }
    }

    private func hasOutput(_ id: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private func attachToDefaultDevice(announce: Bool) {
        // Detach listeners from the old device.
        if deviceID != kAudioObjectUnknown {
            if let block = volumeListener { AudioObjectRemovePropertyListenerBlock(deviceID, &volumeAddress, DispatchQueue.main, block) }
            if let block = muteListener { AudioObjectRemovePropertyListenerBlock(deviceID, &muteAddress, DispatchQueue.main, block) }
        }

        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defaultDeviceAddress, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown
        else { return }
        let changed = id != deviceID
        let before = (id: deviceID, name: outputName, isPrivate: Self.isPrivate(outputSymbol))
        deviceID = id

        let volumeBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readLevels(announce: true) }
        let muteBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readLevels(announce: true) }
        AudioObjectAddPropertyListenerBlock(id, &volumeAddress, DispatchQueue.main, volumeBlock)
        AudioObjectAddPropertyListenerBlock(id, &muteAddress, DispatchQueue.main, muteBlock)
        volumeListener = volumeBlock
        muteListener = muteBlock

        readLevels(announce: false)
        let name = deviceName(id)
        outputName = name
        outputSymbol = symbol(for: name, transport: transportType(id))
        guard announce && changed && ready else { return }
        let tell = { [weak self] in
            guard let self, self.deviceID == id else { return }
            if !self.exists(before.id), self.onHeadphonesGone?(before.name) == true { return }
            self.onOutputChange?(name, self.outputSymbol)
        }
        // Picking the speakers yourself is a choice, and then the headphones are still there. But ones that have just
        // gone can stay on the list for a moment.
        if before.isPrivate, !Self.isPrivate(outputSymbol), exists(before.id) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: tell)
        } else if before.isPrivate, !Self.isPrivate(outputSymbol) {
            tell()
        } else {
            onOutputChange?(name, outputSymbol)
        }
    }

    private func readLevels(announce: Bool) {
        var settable: DarwinBoolean = false
        let can = AudioObjectIsPropertySettable(deviceID, &volumeAddress, &settable) == noErr && settable.boolValue
        if canSetVolume != can { canSetVolume = can }
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectGetPropertyData(deviceID, &volumeAddress, 0, nil, &size, &v) == noErr {
            if volume != v { volume = v }
        }
        var m: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(deviceID, &muteAddress, 0, nil, &size, &m) == noErr {
            if isMuted != (m != 0) { isMuted = m != 0 }
        }
        if announce && ready { onVolumeChange?(volume, isMuted) }
    }

    private static func isPrivate(_ symbol: String) -> Bool {
        symbol.contains("headphones") || symbol.contains("airpods") || symbol.contains("beats")
    }

    private func exists(_ id: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &alive) == noErr && alive != 0
    }

    private func deviceName(_ id: AudioObjectID) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { pointer in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value = name?.takeRetainedValue() else { return "Speakers" }
        return value as String
    }

    private func transportType(_ id: AudioObjectID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
        return value
    }

    private func symbol(for name: String, transport: UInt32) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return Symbol.first("airpods.max", "airpodsmax", "headphones") }
        if lower.contains("airpods pro") { return Symbol.first("airpods.pro", "airpodspro", "airpods") }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return Symbol.first("beats.headphones", "headphones") }
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE { return "headphones" }
        if transport == kAudioDeviceTransportTypeBuiltIn { return lower.contains("headphone") ? "headphones" : "laptopcomputer" }
        if transport == kAudioDeviceTransportTypeAirPlay { return "airplayaudio" }
        if transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort { return "tv" }
        return "hifispeaker.fill"
    }
}
