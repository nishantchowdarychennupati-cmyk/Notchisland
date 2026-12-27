import AppKit
import CoreWLAN

/// The switches from Control Centre, for the Controls tab and voice commands.
///
/// macOS has no public way to flip most of these from an app, so apart from Wi-Fi they use the same private
/// functions Control Centre itself calls. Each is looked up when needed and simply hidden if a macOS update
/// takes it away.
final class SystemSwitches: ObservableObject {
    @Published private(set) var isDark = false
    /// False until they have been read once: until then nothing is known, which isn't the same as off.
    @Published private(set) var isRead = false
    @Published private(set) var wifiOn: Bool?
    @Published private(set) var wifiName: String?
    @Published private(set) var bluetoothOn: Bool?
    @Published private(set) var nightShiftOn: Bool?
    /// 0…1, nil on Macs and keyboards without a backlight.
    @Published private(set) var keyboardLight: Float?

    private let queue = DispatchQueue(label: "notchisland.switches", qos: .userInitiated)

    /// Reads every switch in the background (some of these answer slowly).
    func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let dark = Self.readDark(), wifi = Self.readWiFi(), bluetooth = Self.readBluetooth()
            let night = Self.readNightShift(), keys = Self.readKeyboardLight()
            DispatchQueue.main.async {
                if !self.isRead { self.isRead = true }
                if self.isDark != dark { self.isDark = dark }
                if self.wifiOn != wifi.on { self.wifiOn = wifi.on }
                if self.wifiName != wifi.name { self.wifiName = wifi.name }
                if self.bluetoothOn != bluetooth { self.bluetoothOn = bluetooth }
                if self.nightShiftOn != night { self.nightShiftOn = night }
                if self.keyboardLight != keys { self.keyboardLight = keys }
            }
        }
    }

    private func change(_ work: @escaping () -> Void) {
        queue.async { [weak self] in
            work()
            // Radios take a moment to report their new state.
            Thread.sleep(forTimeInterval: 0.35)
            DispatchQueue.main.async { self?.refresh() }
        }
    }

    // MARK: Dark Mode

    func setDark(_ on: Bool) {
        isDark = on
        change {
            if let set: @convention(c) (Bool) -> Void = Self.function("SLSSetAppearanceThemeLegacy", in: Self.skyLight) {
                set(on)
            } else {
                var error: NSDictionary?
                NSAppleScript(source: "tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)")?
                    .executeAndReturnError(&error)
            }
        }
    }

    private static func readDark() -> Bool {
        if let get: @convention(c) () -> Bool = function("SLSGetAppearanceThemeLegacy", in: skyLight) { return get() }
        return UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    // MARK: Wi-Fi

    func setWiFi(_ on: Bool) {
        wifiOn = on
        change { try? CWWiFiClient.shared().interface()?.setPower(on) }
    }

    private static func readWiFi() -> (on: Bool?, name: String?) {
        guard let interface = CWWiFiClient.shared().interface() else { return (nil, nil) }
        // The network's name is only given to apps allowed to know your location.
        return (interface.powerOn(), interface.ssid())
    }

    // MARK: Bluetooth

    func setBluetooth(_ on: Bool) {
        bluetoothOn = on
        change {
            if let set: @convention(c) (Int32) -> Void = Self.function("IOBluetoothPreferenceSetControllerPowerState", in: Self.bluetooth) { set(on ? 1 : 0) }
        }
    }

    /// Nil until Bluetooth is allowed: just looking would make macOS ask, out of nowhere and right after every start.
    private static func readBluetooth() -> Bool? {
        guard PermissionCenter.bluetooth == .allowed else { return nil }
        guard let get: @convention(c) () -> Int32 = function("IOBluetoothPreferenceGetControllerPowerState", in: bluetooth) else { return nil }
        return get() != 0
    }

    // MARK: Night Shift

    func setNightShift(_ on: Bool) {
        nightShiftOn = on
        change {
            guard let client = Self.nightShift,
                  let send: @convention(c) (AnyObject, Selector, Bool) -> Bool = Self.method("setEnabled:", of: client) else { return }
            _ = send(client, NSSelectorFromString("setEnabled:"), on)
        }
    }

    private static func readNightShift() -> Bool? {
        guard let client = nightShift,
              let send: @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool = method("getBlueLightStatus:", of: client) else { return nil }
        // struct { BOOL active; BOOL enabled; … }: generously sized, only the second field is read.
        let status = UnsafeMutableRawPointer.allocate(byteCount: 128, alignment: 8)
        defer { status.deallocate() }
        status.initializeMemory(as: UInt8.self, repeating: 0, count: 128)
        guard send(client, NSSelectorFromString("getBlueLightStatus:"), status) else { return nil }
        return status.load(fromByteOffset: 1, as: UInt8.self) != 0
    }

    // MARK: Keyboard light

    func setKeyboardLight(_ level: Float) {
        let value = min(max(level, 0), 1)
        keyboardLight = value
        queue.async {
            guard let client = Self.keyboard,
                  let send: @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool = Self.method("setBrightness:forKeyboard:", of: client)
            else { return }
            _ = send(client, NSSelectorFromString("setBrightness:forKeyboard:"), value, Self.keyboardID)
        }
    }

    private static func readKeyboardLight() -> Float? {
        guard let client = keyboard, keyboardID != 0,
              let send: @convention(c) (AnyObject, Selector, UInt64) -> Float = method("brightnessForKeyboard:", of: client) else { return nil }
        let level = send(client, NSSelectorFromString("brightnessForKeyboard:"), keyboardID)
        return level.isFinite && level >= 0 && level <= 1 ? level : nil
    }

    private static let keyboardID: UInt64 = {
        guard let client = keyboard, client.responds(to: NSSelectorFromString("copyKeyboardBacklightIDs")),
              let ids = client.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?.takeRetainedValue() as? [NSNumber] else { return 0 }
        return ids.first?.uint64Value ?? 0
    }()

    // MARK: One-off actions

    static func lockScreen() {
        if let lock: @convention(c) () -> Void = function("SACLockScreenImmediate", in: login) { lock() } else { sleepDisplay() }
    }

    static func sleepDisplay() {
        _ = try? Process.run(URL(fileURLWithPath: "/usr/bin/pmset"), arguments: ["displaysleepnow"])
    }

    static func startScreenSaver() {
        open("/System/Library/CoreServices/ScreenSaverEngine.app")
    }

    static func missionControl() { open("/System/Applications/Mission Control.app") }

    static func showDesktop() {
        _ = try? Process.run(URL(fileURLWithPath: "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"), arguments: ["1"])
    }

    private static func open(_ path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: .init())
    }

    // MARK: Looking things up

    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let bluetooth = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)
    private static let login = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
    private static let coreBrightness = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY)

    private static let nightShift: NSObject? = coreBrightness == nil ? nil : (NSClassFromString("CBBlueLightClient") as? NSObject.Type)?.init()
    private static let keyboard: NSObject? = coreBrightness == nil ? nil : (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()

    private static func function<T>(_ name: String, in library: UnsafeMutableRawPointer?) -> T? {
        guard let library, let symbol = dlsym(library, name) else { return nil }
        return unsafeBitCast(symbol, to: T.self)
    }

    private static func method<T>(_ name: String, of object: NSObject) -> T? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector), let implementation = object.method(for: selector) else { return nil }
        return unsafeBitCast(implementation, to: T.self)
    }
}
