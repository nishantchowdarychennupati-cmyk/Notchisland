import AppKit
import IOKit
import Network

/// Notices the small things worth telling you about: a mouse running low, the network dropping, a drive
/// plugged in, which desktop you've switched to, and that you've been at it for a while.
///
/// Nearly all of it is event-driven. Only accessory batteries and the break timer look at a clock, every few
/// minutes and with plenty of slack.
final class SystemWatch: ObservableObject {
    struct Accessory: Identifiable, Equatable {
        let id: String
        let name: String
        let symbol: String
        let level: Int
    }

    struct Drive: Equatable {
        let url: URL
        let name: String
        /// Free space in bytes.
        let free: Int64
    }

    /// Mice, keyboards and trackpads with their own battery.
    @Published private(set) var accessories: [Accessory] = []

    var onAccessoryLow: ((Accessory) -> Void)?
    /// (online, "Wi-Fi" / "Ethernet" / …)
    var onNetworkChange: ((Bool, String) -> Void)?
    var onDrive: ((Drive) -> Void)?
    /// (which desktop, how many there are)
    var onDesktop: ((Int, Int) -> Void)?
    var onBreakDue: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var accessoryTimer: Timer?
    private var warned = Set<String>()

    // MARK: Accessories

    func watchAccessories(_ on: Bool) {
        accessoryTimer?.invalidate()
        accessoryTimer = nil
        guard on else { return }
        readAccessories()
        let t = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in self?.readAccessories() }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        accessoryTimer = t
    }

    func readAccessories() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Self.accessories()
            DispatchQueue.main.async {
                guard let self else { return }
                if self.accessories != found { self.accessories = found }
                for item in found {
                    if item.level > 25 { self.warned.remove(item.id) }
                    if item.level <= 15, !self.warned.contains(item.id) {
                        self.warned.insert(item.id)
                        self.onAccessoryLow?(item)
                    }
                }
            }
        }
    }

    private static func accessories() -> [Accessory] {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var list: [Accessory] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func value(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            guard let level = (value("BatteryPercent") as? NSNumber)?.intValue, level > 0 else { continue }
            let name = value("Product") as? String ?? "Accessory"
            let lower = name.lowercased()
            let symbol = lower.contains("mouse") ? "magicmouse.fill" : (lower.contains("trackpad") ? "rectangle.and.hand.point.up.left.fill" : "keyboard.fill")
            let id = value("DeviceAddress") as? String ?? value("SerialNumber") as? String ?? name
            if !list.contains(where: { $0.id == id }) { list.append(Accessory(id: id, name: name, symbol: symbol, level: level)) }
        }
        return list.sorted { $0.name < $1.name }
    }

    // MARK: Network

    private var monitor: NWPathMonitor?
    private var online: Bool?
    private var networkWork: DispatchWorkItem?

    func watchNetwork(_ on: Bool) {
        guard on != (monitor != nil) else { return }
        guard on else {
            monitor?.cancel()
            monitor = nil
            online = nil
            return
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let satisfied = path.status == .satisfied
            let name = path.usesInterfaceType(.wifi) ? "Wi-Fi" : (path.usesInterfaceType(.wiredEthernet) ? "Ethernet" : "Network")
            DispatchQueue.main.async { self?.network(satisfied, name) }
        }
        monitor.start(queue: DispatchQueue(label: "notchisland.network", qos: .utility))
        self.monitor = monitor
    }

    private func network(_ satisfied: Bool, _ name: String) {
        // Settle first: switching networks drops the connection for a second or two.
        networkWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let first = self.online == nil
            guard self.online != satisfied else { return }
            self.online = satisfied
            if !first { self.onNetworkChange?(satisfied, name) }
        }
        networkWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (satisfied ? 0.6 : 2.5), execute: work)
    }

    // MARK: Drives and desktops

    init() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            DispatchQueue.global(qos: .utility).async {
                let keys: Set<URLResourceKey> = [.volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsBrowsableKey, .volumeLocalizedNameKey,
                                                 .volumeAvailableCapacityKey]
                guard let values = try? url.resourceValues(forKeys: keys), values.volumeIsBrowsable == true,
                      values.volumeIsEjectable == true || values.volumeIsInternal == false else { return }
                let drive = Drive(url: url, name: values.volumeLocalizedName ?? url.lastPathComponent, free: Int64(values.volumeAvailableCapacity ?? 0))
                DispatchQueue.main.async { self?.onDrive?(drive) }
            }
        })
        observers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.onDesktop != nil, let spot = Self.desktop() else { return }
            self.onDesktop?(spot.index, spot.count)
        })
    }

    static func eject(_ url: URL, done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let worked = (try? NSWorkspace.shared.unmountAndEjectDevice(at: url)) != nil
            DispatchQueue.main.async { done(worked) }
        }
    }

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)

    /// Which desktop is showing on the display with the menu bar. macOS doesn't tell apps, so this asks the
    /// window server the way other desktop indicators do. Nil over a full-screen app.
    static func desktop() -> (index: Int, count: Int)? {
        guard let skyLight, let mainSymbol = dlsym(skyLight, "SLSMainConnectionID"),
              let copySymbol = dlsym(skyLight, "SLSCopyManagedDisplaySpaces") else { return nil }
        let main = unsafeBitCast(mainSymbol, to: (@convention(c) () -> Int32).self)
        let copy = unsafeBitCast(copySymbol, to: (@convention(c) (Int32) -> Unmanaged<CFArray>?).self)
        guard let displays = copy(main())?.takeRetainedValue() as? [[String: Any]] else { return nil }
        for display in displays {
            guard let spaces = display["Spaces"] as? [[String: Any]],
                  let current = (display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? NSNumber else { continue }
            let desktops = spaces.filter { ($0["type"] as? NSNumber)?.intValue == 0 }
            if let index = desktops.firstIndex(where: { ($0["ManagedSpaceID"] as? NSNumber) == current }) { return (index + 1, desktops.count) }
        }
        return nil
    }

    // MARK: Breaks

    private var breakTimer: Timer?
    private var activeSince = Date()

    /// Every `minutes` of steady use, time to look away for a moment. Being away for two minutes counts as a break.
    func remindOfBreaks(every minutes: Int?) {
        breakTimer?.invalidate()
        breakTimer = nil
        guard let minutes else { return }
        activeSince = Date()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            guard let self else { return }
            if IdleMonitor.secondsIdle > 120 { self.activeSince = Date() }
            // Never in the middle of a film or a presentation.
            guard Date().timeIntervalSince(self.activeSince) >= Double(minutes * 60), !IdleMonitor.somethingKeepsDisplayAwake else { return }
            self.activeSince = Date()
            self.onBreakDue?()
        }
        t.tolerance = 15
        RunLoop.main.add(t, forMode: .common)
        breakTimer = t
    }
}
