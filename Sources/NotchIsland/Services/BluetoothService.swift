import Foundation
import IOBluetooth

/// Paired Bluetooth devices: connect or disconnect with a click, and see battery levels.
/// Refreshes only while the Bluetooth module is on screen.
final class BluetoothService: ObservableObject {
    struct Device: Identifiable, Equatable {
        let id: String       // address
        let name: String
        let connected: Bool
        let symbol: String
        var battery: String?
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var busy: Set<String> = []

    private var timer: Timer?
    private var batteries: [String: String] = [:]

    func setVisible(_ visible: Bool) {
        timer?.invalidate()
        timer = nil
        guard visible else { return }
        // Asking for the paired devices holds up the main thread for a moment, so it waits until the tab is in place.
        // (It opens on what was known last time.)
        DispatchQueue.main.asyncAfter(deadline: .now() + (devices.isEmpty ? 0.05 : 0.4)) { [weak self] in if self?.timer != nil { self?.refresh() } }
        readBatteries()
        let t = Timer(timeInterval: 8, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        guard PermissionCenter.bluetooth == .allowed else { return }
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let list = paired.map { device in
            let name = device.nameOrAddress ?? "Device"
            return Device(id: device.addressString ?? name, name: name, connected: device.isConnected(),
                          symbol: Self.symbol(for: device, name: name), battery: batteries[name])
        }
        .sorted { ($0.connected ? 0 : 1, $0.name) < ($1.connected ? 0 : 1, $1.name) }
        if devices != list { devices = list }
    }

    func toggle(_ device: Device) {
        guard let target = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?
            .first(where: { ($0.addressString ?? $0.nameOrAddress) == device.id }) else { return }
        busy.insert(device.id)
        DispatchQueue.global(qos: .userInitiated).async {
            if target.isConnected() { target.closeConnection() } else { target.openConnection() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                self.busy.remove(device.id)
                self.refresh()
                self.readBatteries()
            }
        }
    }

    /// Battery levels come from System Information (works for AirPods, Magic Keyboard/Mouse/Trackpad, Beats…).
    private func readBatteries() {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            guard (try? process.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            var found: [String: String] = [:]
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let controllers = json["SPBluetoothDataType"] as? [[String: Any]] {
                for controller in controllers {
                    for entry in (controller["device_connected"] as? [[String: Any]]) ?? [] {
                        for (name, info) in entry {
                            guard let info = info as? [String: Any] else { continue }
                            var parts: [String] = []
                            if let l = info["device_batteryLevelLeft"] as? String { parts.append("L \(l)") }
                            if let r = info["device_batteryLevelRight"] as? String { parts.append("R \(r)") }
                            if let c = info["device_batteryLevelCase"] as? String { parts.append("Case \(c)") }
                            if parts.isEmpty, let m = info["device_batteryLevelMain"] as? String { parts.append(m) }
                            if !parts.isEmpty { found[name] = parts.joined(separator: " · ") }
                        }
                    }
                }
            }
            DispatchQueue.main.async {
                self.batteries = found
                self.refresh()
            }
        }
    }

    private static func symbol(for device: IOBluetoothDevice, name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return Symbol.first("airpods.max", "airpodsmax", "headphones") }
        if lower.contains("airpods pro") { return Symbol.first("airpods.pro", "airpodspro", "airpods") }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if lower.contains("mouse") { return "magicmouse" }
        if lower.contains("iphone") { return "iphone" }
        if lower.contains("ipad") { return "ipad" }
        if lower.contains("watch") { return "applewatch" }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("xbox") { return "gamecontroller" }
        switch device.deviceClassMajor {
        case 0x04: return "headphones"          // audio / video
        case 0x05: return "keyboard"            // peripheral
        case 0x02: return "iphone"              // phone
        case 0x01: return "laptopcomputer"      // computer
        default: return "dot.radiowaves.left.and.right"
        }
    }
}
