import Foundation
import IOKit.ps

/// Battery state, updated by IOKit power-source notifications (no polling).
final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var isCharging = false
    @Published private(set) var isPluggedIn = false
    @Published private(set) var hasBattery = false
    /// Minutes until empty or full, if macOS has an estimate.
    @Published private(set) var minutesRemaining: Int?
    /// What the connected power adapter can give, in watts.
    @Published private(set) var adapterWatts: Int?

    /// How much of its original capacity the battery still holds (percent), and how often it's been charged.
    @Published private(set) var health: Int?
    @Published private(set) var cycles: Int?

    /// Read when the System tab opens; it changes over months.
    func readHealth() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
            guard service != 0 else { return }
            defer { IOObjectRelease(service) }
            func number(_ key: String) -> Int? {
                (IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.intValue
            }
            let cycles = number("CycleCount"), design = number("DesignCapacity")
            // Apple silicon reports the real figure under its own name; "MaxCapacity" is a percentage there.
            let now = number("NominalChargeCapacity") ?? number("AppleRawMaxCapacity")
            var health: Int?
            if let design, let now, design > 0, now > 100 { health = min(Int((Double(now) / Double(design) * 100).rounded()), 100) }
            DispatchQueue.main.async {
                guard let self else { return }
                if self.health != health { self.health = health }
                if self.cycles != cycles { self.cycles = cycles }
            }
        }
    }

    /// Called when the power adapter is connected (not on launch).
    var onPluggedIn: ((Int) -> Void)?

    private var isFirstRead = true
    private var runLoopSource: CFRunLoopSource?

    init() {
        refresh()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.refresh()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
    }

    var symbolName: String {
        switch level {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    func refresh() {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  (info[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType
            else { continue }

            let current = info[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = max(info[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
            let newLevel = Int((Double(current) / Double(maximum) * 100).rounded())
            let plugged = (info[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let charging = info[kIOPSIsChargingKey] as? Bool ?? false
            let minutesKey = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = info[minutesKey] as? Int
            let remaining = (minutes ?? -1) > 0 ? minutes : nil

            let adapter = plugged ? IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() as? [String: Any] : nil
            let watts = (adapter?[kIOPSPowerAdapterWattsKey] as? NSNumber)?.intValue
            if adapterWatts != watts { adapterWatts = watts }

            if !hasBattery { hasBattery = true }
            if level != newLevel { level = newLevel }
            if isCharging != charging { isCharging = charging }
            if minutesRemaining != remaining { minutesRemaining = remaining }
            if plugged != isPluggedIn {
                if plugged && !isFirstRead { onPluggedIn?(newLevel) }
                isPluggedIn = plugged
            }
        }
        isFirstRead = false
    }
}
