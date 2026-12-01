import Foundation

/// Reads AirPods / Beats battery levels from System Information when they connect.
enum AirPodsBattery {
    /// Calls back with text like "L 80% · R 75% · Case 60%", or nil if unknown.
    static func read(deviceName: String, completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            process.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            guard (try? process.run()) != nil else { return DispatchQueue.main.async { completion(nil) } }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            var result: String?
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let controllers = json["SPBluetoothDataType"] as? [[String: Any]] {
                for controller in controllers {
                    for entry in (controller["device_connected"] as? [[String: Any]]) ?? [] {
                        for (name, info) in entry {
                            guard let info = info as? [String: Any],
                                  name.lowercased() == deviceName.lowercased() || deviceName.lowercased().contains(name.lowercased())
                            else { continue }
                            var parts: [String] = []
                            if let l = info["device_batteryLevelLeft"] as? String { parts.append("L \(l)") }
                            if let r = info["device_batteryLevelRight"] as? String { parts.append("R \(r)") }
                            if let c = info["device_batteryLevelCase"] as? String { parts.append("Case \(c)") }
                            if parts.isEmpty, let m = info["device_batteryLevelMain"] as? String { parts.append(m) }
                            if !parts.isEmpty { result = parts.joined(separator: " · ") }
                        }
                    }
                }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
