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
        if isPretend { return }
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
            // In hundredths of a degree; volts and amperes in thousandths, the latter below zero while it's draining.
            let heat = number("Temperature").map { Double($0) / 100 }.flatMap { (5...70).contains($0) ? $0 : nil }
            let amps = number("InstantAmperage") ?? number("Amperage"), volts = number("Voltage")
            var flow: Double?
            if let amps, let volts { flow = Double(amps) * Double(volts) / 1e6 }
            if let watts = flow, abs(watts) >= 200 { flow = nil }
            DispatchQueue.main.async { [health, flow] in
                guard let self else { return }
                if self.health != health { self.health = health }
                if self.cycles != cycles { self.cycles = cycles }
                if self.celsius != heat { self.celsius = heat }
                if self.watts != flow { self.watts = flow }
            }
        }
    }

    /// Its temperature, and the watts that go in (above zero) or out.
    @Published private(set) var celsius: Double?
    @Published private(set) var watts: Double?

    /// How full it was, one entry for each change, for two days back.
    struct Reading: Codable, Equatable {
        let at: Date
        let level: Int
        let isCharging: Bool
    }
    @Published private(set) var history: [Reading] = UserDefaults.standard.data(forKey: "batteryHistory").flatMap { try? JSONDecoder().decode([Reading].self, from: $0) } ?? []

    private func note() {
        let now = Date()
        if let last = history.last, last.level == level, last.isCharging == (isCharging || isPluggedIn), now.timeIntervalSince(last.at) < 1800 { return }
        history = history.filter { now.timeIntervalSince($0.at) < 48 * 3600 } + [Reading(at: now, level: level, isCharging: isCharging || isPluggedIn)]
        if let data = try? JSONEncoder().encode(history) { UserDefaults.standard.set(data, forKey: "batteryHistory") }
    }

    /// The flow changes by the second, but it's only worth asking for while somebody is looking.
    var isWatched = false {
        didSet {
            guard isWatched != oldValue else { return }
            pulse?.invalidate()
            pulse = nil
            guard isWatched else { return }
            readHealth()
            let timer = Timer(timeInterval: 4, repeats: true) { [weak self] _ in self?.readHealth() }
            timer.tolerance = 1
            RunLoop.main.add(timer, forMode: .common)
            pulse = timer
        }
    }
    private var pulse: Timer?

    /// (For pictures and tests on a Mac without one: defaults write local.notchisland.app pretendBattery -bool YES)
    private let isPretend = UserDefaults.standard.bool(forKey: "pretendBattery")

    private func pretend() {
        hasBattery = true
        (level, isPluggedIn, isCharging, minutesRemaining, health, cycles, celsius, watts) = (64, false, false, 312, 91, 214, 31.4, -11.8)
        var full = 82.0
        history = stride(from: 24.0, through: 0, by: -0.25).map { hour -> Reading in
            let charges = hour < 9 && hour > 7
            full = min(max(full + (charges ? 7.5 : hour > 9 && hour < 17 ? -0.15 : -1.1), 21), 100)
            return Reading(at: Date().addingTimeInterval(-hour * 3600), level: hour == 0 ? 64 : Int(full), isCharging: charges)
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

    static let symbols = ["battery.100", "battery.75", "battery.50", "battery.25", "battery.0"]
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
        if isPretend { return pretend() }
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
            note()
        }
        isFirstRead = false
    }
}
