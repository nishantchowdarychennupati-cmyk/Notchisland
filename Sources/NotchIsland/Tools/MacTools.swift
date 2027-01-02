import AppKit
import CoreImage
import CoreWLAN
import IOKit
import SwiftUI

// MARK: - Drives

final class Drives: ObservableObject {
    struct Drive: Identifiable, Equatable { let id: URL; let name: String; let free: Int64; let total: Int64; let isImage: Bool }
    static let shared = Drives()
    @Published private(set) var all: [Drive] = []
    @Published private(set) var leaving = Set<URL>()
    private var tokens: [NSObjectProtocol] = []

    func setVisible(_ on: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        tokens.forEach(center.removeObserver)
        tokens = []
        guard on else { return }
        tokens = [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification].map { center.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in self?.read() } }
        read()
    }

    static func list() -> [Drive] {
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedNameKey, .volumeAvailableCapacityKey, .volumeTotalCapacityKey, .volumeIsLocalKey, .volumeIsReadOnlyKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []).compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), url.path != "/", v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal != true else { return nil }
            return Drive(id: url, name: v.volumeLocalizedName ?? url.lastPathComponent, free: Int64(v.volumeAvailableCapacity ?? 0), total: Int64(v.volumeTotalCapacity ?? 0), isImage: v.volumeIsReadOnly == true && v.volumeIsLocal == true)
        }
    }
    private func read() { DispatchQueue.global(qos: .userInitiated).async { let list = Self.list(); DispatchQueue.main.async { if self.all != list { self.all = list } } } }

    func eject(_ drives: [Drive]) {
        guard !drives.isEmpty else { return }
        leaving.formUnion(drives.map(\.id))
        DispatchQueue.global(qos: .userInitiated).async {
            var stuck: [String] = [], why = ""
            for drive in drives {
                do {
                    // (A drive that has just been plugged in is often still being indexed for a moment.)
                    for _ in 0..<3 { if (try? NSWorkspace.shared.unmountAndEjectDevice(at: drive.id)) != nil || !FileManager.default.fileExists(atPath: drive.id.path) { break }; Thread.sleep(forTimeInterval: 0.8) }
                    if FileManager.default.fileExists(atPath: drive.id.path) { try NSWorkspace.shared.unmountAndEjectDevice(at: drive.id) }
                } catch {
                    // (Another part of the same stick has already taken this one along.)
                    guard FileManager.default.fileExists(atPath: drive.id.path) else { continue }
                    stuck.append(drive.name)
                    let users = Toolbox.run("/usr/sbin/lsof", ["-F", "c", "+f", "--", drive.id.path]).text.split(separator: "\n").filter { $0.hasPrefix("c") }.map { String($0.dropFirst()) }
                    why = users.isEmpty ? error.localizedDescription : "Still in use by " + Array(Set(users)).sorted().prefix(3).joined(separator: ", ")
                }
            }
            DispatchQueue.main.async {
                self.leaving.subtract(drives.map(\.id))
                self.read()
                if stuck.isEmpty { Toolbox.shared.say("eject.fill", drives.count == 1 ? "\(drives[0].name) can be unplugged" : "All drives can be unplugged", for: 4) }
                else { Toolbox.shared.card("eject", "eject.fill", .orange, "\(stuck.joined(separator: ", ")) couldn’t be ejected", why, for: 9) }
            }
        }
    }
    func ejectAll() { DispatchQueue.global(qos: .userInitiated).async { let list = Self.list(); DispatchQueue.main.async { list.isEmpty ? Toolbox.shared.say("externaldrive", "No drives to eject") : self.eject(list) } } }
}

// MARK: - Resolution

enum Resolution {
    struct Mode: Identifiable, Equatable { let id: Int32; let width: Int; let height: Int; let isSharp: Bool; let rate: Double; let isCurrent: Bool; fileprivate let mode: CGDisplayMode
        var title: String { "\(width) × \(height)" }
        static func == (a: Mode, b: Mode) -> Bool { a.id == b.id && a.isCurrent == b.isCurrent }
    }

    /// One for each size: the sharp one if there is one, with the highest rate.
    static func modes(_ display: CGDirectDisplayID) -> [Mode] {
        guard let all = CGDisplayCopyAllDisplayModes(display, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode], let now = CGDisplayCopyDisplayMode(display) else { return [] }
        var best: [String: CGDisplayMode] = [:]
        for mode in all where mode.isUsableForDesktopGUI() && mode.width >= 800 {
            let key = "\(mode.width)x\(mode.height)"
            guard let old = best[key] else { best[key] = mode; continue }
            if (mode.pixelWidth, mode.refreshRate) > (old.pixelWidth, old.refreshRate) { best[key] = mode }
        }
        return best.values.map { Mode(id: $0.ioDisplayModeID, width: $0.width, height: $0.height, isSharp: $0.pixelWidth > $0.width, rate: $0.refreshRate, isCurrent: $0.width == now.width && $0.height == now.height, mode: $0) }.sorted { ($0.width, $0.height) > ($1.width, $1.height) }
    }

    private static var back: DispatchWorkItem?

    /// It goes back by itself unless you say it's good: a screen that stays black can't be asked.
    static func set(_ mode: Mode, on display: CGDirectDisplayID) {
        guard let old = CGDisplayCopyDisplayMode(display), apply(mode.mode, display) else { return Toolbox.shared.say("display", "That resolution doesn’t work") }
        let work = DispatchWorkItem { _ = apply(old, display); Toolbox.shared.model?.retract("resolution"); Toolbox.shared.say("display", "Back as it was") }
        back?.cancel()
        back = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            Toolbox.shared.card("resolution", "display", .blue, "Keep \(mode.title)?", "It goes back by itself in a moment", ["Keep It", "Go Back"], for: 13.5) { pressed in
                if pressed == 0 { back?.cancel(); back = nil } else if pressed == 1 { back?.perform(); back?.cancel(); back = nil }
            }
        }
    }
    private static func apply(_ mode: CGDisplayMode, _ display: CGDirectDisplayID) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, display, mode, nil) == .success else { CGCancelDisplayConfiguration(config); return false }
        return CGCompleteDisplayConfiguration(config, .permanently) == .success
    }
}

// MARK: - Brightness, contrast and sound of external displays (DDC/CI)

/// Talks to a monitor the way its own buttons do. Works over USB-C and DisplayPort on Apple silicon; some monitors, docks
/// and HDMI ports don't pass it on.
final class MonitorDesk: ObservableObject {
    enum Knob: UInt8, CaseIterable, Identifiable {
        case brightness = 0x10, contrast = 0x12, volume = 0x62
        var id: Self { self }
        var title: String { ["Brightness", "Contrast", "Volume"][Self.allCases.firstIndex(of: self)!] }
        var symbol: String { ["sun.max.fill", "circle.lefthalf.filled", "speaker.wave.2.fill"][Self.allCases.firstIndex(of: self)!] }
    }
    struct Monitor: Identifiable { let id: CGDirectDisplayID; let name: String; var values: [Knob: Double]; var most: [Knob: Int]; fileprivate let service: CFTypeRef? }
    static let inputs: [(UInt16, String)] = [(0x0F, "DisplayPort 1"), (0x10, "DisplayPort 2"), (0x11, "HDMI 1"), (0x12, "HDMI 2"), (0x1B, "USB-C")]

    static let shared = MonitorDesk()
    @Published private(set) var monitors: [Monitor] = []
    private let queue = DispatchQueue(label: "notchisland.ddc", qos: .userInitiated)
    private let wanted = Locked([String: (CFTypeRef, UInt8, UInt16)]())

    private typealias Make = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Move = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private static func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } }
    private static let make = find("IOAVServiceCreateWithService", Make.self), write = find("IOAVServiceWriteI2C", Move.self), read = find("IOAVServiceReadI2C", Move.self)

    func refresh() {
        let screens = NSScreen.screens.filter { CGDisplayIsBuiltin($0.number) == 0 }.map { ($0.number, $0.localizedName) }
        guard !screens.isEmpty else { if !monitors.isEmpty { monitors = [] }; return }
        queue.async {
            let services = Self.services()
            let list = screens.enumerated().map { i, screen -> Monitor in
                // (In the order macOS lists them. With one monitor there's nothing to mix up.)
                let service = services.indices.contains(i) ? services[i] : nil
                var values: [Knob: Double] = [:], most: [Knob: Int] = [:]
                if let service { for knob in Knob.allCases { if let (now, top) = Self.ask(service, knob.rawValue), top > 0 { values[knob] = Double(now) / Double(top); most[knob] = top } } }
                return Monitor(id: screen.0, name: screen.1, values: values, most: most, service: service)
            }
            DispatchQueue.main.async { self.monitors = list }
        }
    }

    func set(_ knob: Knob, _ value: Double, of id: CGDirectDisplayID) {
        guard let i = monitors.firstIndex(where: { $0.id == id }), let service = monitors[i].service, let most = monitors[i].most[knob] else { return }
        monitors[i].values[knob] = value
        send(service, knob.rawValue, UInt16((value * Double(most)).rounded()), "\(id)-\(knob.rawValue)")
    }
    func switchTo(_ input: UInt16, _ id: CGDirectDisplayID) { if let service = monitors.first(where: { $0.id == id })?.service { send(service, 0x60, input, "\(id)-input") } }

    /// A monitor takes a moment for each word, so only the newest value is sent.
    private func send(_ service: CFTypeRef, _ code: UInt8, _ value: UInt16, _ key: String) {
        let isWaiting = wanted.with { all in defer { all[key] = (service, code, value) }; return all[key] != nil }
        guard !isWaiting else { return }
        queue.async {
            guard let (service, code, value) = self.wanted.with({ $0.removeValue(forKey: key) }) else { return }
            var bytes: [UInt8] = [0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 255), 0]
            bytes[5] = bytes.prefix(5).reduce(0x6E ^ 0x51, ^)
            for _ in 0..<2 { _ = Self.write?(service, 0x37, 0x51, &bytes, 6); usleep(12_000) }
        }
    }

    private static func ask(_ service: CFTypeRef, _ code: UInt8) -> (Int, Int)? {
        guard let write, let read else { return nil }
        for _ in 0..<3 {
            var question: [UInt8] = [0x82, 0x01, code, 0], answer = [UInt8](repeating: 0, count: 11)
            question[3] = question.prefix(3).reduce(0x6E, ^)
            guard write(service, 0x37, 0x51, &question, 4) == KERN_SUCCESS else { usleep(20_000); continue }
            usleep(50_000)
            guard read(service, 0x37, 0, &answer, 11) == KERN_SUCCESS, answer[2] == 0x02, answer[3] == 0, answer[4] == code, answer.prefix(10).reduce(0x50, ^) == answer[10] else { usleep(20_000); continue }
            return (Int(answer[8]) << 8 | Int(answer[9]), Int(answer[6]) << 8 | Int(answer[7]))
        }
        return nil
    }

    private static func services() -> [CFTypeRef] {
        guard let make else { return [] }
        var list: [CFTypeRef] = [], walk: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &walk) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(walk) }
        while case let entry = IOIteratorNext(walk), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String == "External", let service = make(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
            list.append(service)
        }
        return list
    }
}

// MARK: - The network

final class NetDesk: ObservableObject {
    struct Tunnel: Identifiable, Equatable { let id: String; let name: String; var isOn: Bool }
    struct Flow: Identifiable, Equatable { let id: String; let name: String; let pid: pid_t; let down: Double; let up: Double }
    static let shared = NetDesk()
    static let servers: [(String, [String])] = [("Automatic", []), ("Cloudflare", ["1.1.1.1", "1.0.0.1"]), ("Cloudflare, no malware", ["1.1.1.2", "1.0.0.2"]), ("Google", ["8.8.8.8", "8.8.4.4"]), ("Quad9", ["9.9.9.9", "149.112.112.112"]), ("AdGuard, fewer ads", ["94.140.14.14", "94.140.15.15"])]

    @Published private(set) var tunnels: [Tunnel] = []
    @Published private(set) var service = ""
    @Published private(set) var servers: [String] = []
    @Published private(set) var place: String?
    @Published private(set) var flows: [Flow] = []
    @Published private(set) var isBusy = false
    private let queue = DispatchQueue(label: "notchisland.net", qos: .userInitiated)
    private let turn = Locked(0)

    func refresh() {
        queue.async {
            let interface = Toolbox.run("/sbin/route", ["-n", "get", "default"]).text.components(separatedBy: "\n").first { $0.contains("interface:") }?.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? "en0"
            let order = Toolbox.run("/usr/sbin/networksetup", ["-listnetworkserviceorder"]).text.components(separatedBy: "\n")
            var service = ""
            // "(1) Wi-Fi", and below it "(Hardware Port: Wi-Fi, Device: en0)".
            for (i, line) in order.enumerated() where line.contains("Device: \(interface))") && i > 0 { service = String(order[i - 1].drop { $0 != ")" }.dropFirst()).trimmingCharacters(in: .whitespaces) }
            let dns = service.isEmpty ? [] : Self.dns(service), tunnels = Self.tunnels()
            DispatchQueue.main.async { (self.service, self.servers, self.tunnels) = (service, dns, tunnels) }
        }
    }
    private static func dns(_ service: String) -> [String] { Toolbox.run("/usr/sbin/networksetup", ["-getdnsservers", service]).text.components(separatedBy: "\n").filter { !$0.isEmpty && !$0.contains(" ") } }
    private static func tunnels() -> [Tunnel] {
        Toolbox.run("/usr/sbin/scutil", ["--nc", "list"]).text.components(separatedBy: "\n").compactMap { line in
            guard let id = line.range(of: #"[0-9A-F]{8}-[0-9A-F-]{27}"#, options: .regularExpression), let name = line.range(of: #""[^"]+""#, options: .regularExpression) else { return nil }
            return Tunnel(id: String(line[id]), name: String(line[name].dropFirst().dropLast()), isOn: line.contains("(Connected)") || line.contains("(Connecting)"))
        }
    }

    func setServers(_ list: [String]) {
        let service = service
        guard !service.isEmpty, !isBusy else { return }
        isBusy = true
        queue.async {
            let words = list.isEmpty ? ["Empty"] : list
            Toolbox.run("/usr/sbin/networksetup", ["-setdnsservers", service] + words)
            var now = Self.dns(service)
            // (Some Macs only let an administrator change it.)
            if now != list { _ = Toolbox.runAsAdmin("/usr/sbin/networksetup -setdnsservers \(Toolbox.quoted(service)) \(words.joined(separator: " "))"); now = Self.dns(service) }
            DispatchQueue.main.async {
                (self.servers, self.isBusy) = (now, false)
                Toolbox.shared.say("network", now == list ? (list.isEmpty ? "DNS: automatic" : "DNS changed") : "DNS wasn’t changed")
            }
        }
    }

    func toggle(_ tunnel: Tunnel) {
        if let i = tunnels.firstIndex(of: tunnel) { tunnels[i].isOn.toggle() }
        place = nil
        queue.async {
            Toolbox.run("/usr/sbin/scutil", ["--nc", tunnel.isOn ? "stop" : "start", tunnel.id])
            for _ in 0..<8 {
                usleep(700_000)
                let now = Self.tunnels()
                DispatchQueue.main.async { if self.tunnels != now { self.tunnels = now } }
                if now.first(where: { $0.id == tunnel.id })?.isOn == !tunnel.isOn { break }
            }
        }
    }

    /// Where the internet thinks you are. Asked only when you press the button.
    func findPlace(tells: Bool = false) {
        isBusy = true
        URLSession.shared.dataTask(with: URLRequest(url: URL(string: "https://ipwho.is/?fields=ip,success,country,country_code,city")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)) { data, _, _ in
            let found = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            DispatchQueue.main.async {
                self.isBusy = false
                guard let found, let ip = found["ip"] as? String else { return self.place = "No answer" }
                let flag = (found["country_code"] as? String ?? "").unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
                self.place = [flag, found["city"] as? String, ip].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                if tells { ToolWindow.copy(ip); Toolbox.shared.say("globe", "\(self.place ?? ip) copied", for: 5) }
            }
        }.resume()
    }

    // MARK: Who's using it

    func setWatching(_ on: Bool) {
        let mine = turn.with { $0 += 1; return $0 }
        guard on else { return }
        flows = []
        DispatchQueue.global(qos: .utility).async {
            var last: [String: (Double, Double)] = [:], at = Date()
            while self.turn.with({ $0 }) == mine {
                let now = Self.totals(), seconds = max(Date().timeIntervalSince(at), 0.5)
                at = Date()
                if !last.isEmpty {
                    var sums: [String: Flow] = [:]
                    for (key, total) in now {
                        guard let old = last[key], let dot = key.lastIndex(of: "."), let pid = pid_t(key[key.index(after: dot)...]) else { continue }
                        let down = max(total.0 - old.0, 0) / seconds, up = max(total.1 - old.1, 0) / seconds
                        guard down + up > 100 else { continue }
                        let app = NSRunningApplication(processIdentifier: pid), name = app?.localizedName ?? String(key[..<dot]), known = sums[name]
                        sums[name] = Flow(id: name, name: name, pid: known?.pid ?? pid, down: (known?.down ?? 0) + down, up: (known?.up ?? 0) + up)
                    }
                    let list = Array(sums.values.sorted { $0.down + $0.up > $1.down + $1.up }.prefix(12))
                    DispatchQueue.main.async { if self.turn.with({ $0 }) == mine { self.flows = list } }
                }
                last = now
                Thread.sleep(forTimeInterval: 2)
            }
        }
    }
    private static func totals() -> [String: (Double, Double)] {
        var all: [String: (Double, Double)] = [:]
        for line in Toolbox.run("/usr/bin/nettop", ["-P", "-x", "-L", "1", "-J", "bytes_in,bytes_out"]).text.split(separator: "\n") {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count >= 3, let down = Double(parts[1]), let up = Double(parts[2]) else { continue }
            all[String(parts[0])] = (down, up)
        }
        return all
    }
}

// MARK: - Wi-Fi for guests

enum WifiCard {
    static func show() {
        DispatchQueue.global(qos: .userInitiated).async {
            let port = CWWiFiClient.shared().interface()?.interfaceName ?? "en0"
            // (Without your location macOS keeps the network's name to itself. The one at the top of the list is the one you're in.)
            let known = Toolbox.run("/usr/sbin/networksetup", ["-listpreferredwirelessnetworks", port]).text.components(separatedBy: "\n").dropFirst().map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let name = CWWiFiClient.shared().interface()?.ssid() ?? known.first ?? ""
            DispatchQueue.main.async { ToolWindow.show("wifi", "Wi-Fi for Guests", NSSize(width: 480, height: 300)) { WifiView(name: name, known: Array(known.prefix(40))) } }
        }
    }
    static func code(_ text: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = filter.outputImage, let picture = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return NSImage(cgImage: picture, size: out.extent.size)
    }
}

private struct WifiView: View {
    @State var name: String
    let known: [String]
    @State private var password = ""
    @State private var isShown = false
    @State private var isAsking = false

    private var text: String {
        func safe(_ s: String) -> String { s.reduce(into: "") { if "\\;,:\"".contains($1) { $0.append("\\") }; $0.append($1) } }
        return "WIFI:T:\(password.isEmpty ? "nopass" : "WPA");S:\(safe(name));P:\(safe(password));;"
    }

    var body: some View {
        HStack(spacing: 22) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white).frame(width: 190, height: 190)
                .overlay { if !name.isEmpty, let image = WifiCard.code(text) { Image(nsImage: image).interpolation(.none).resizable().padding(12) } }
            VStack(alignment: .leading, spacing: 12) {
                Text("Point a phone’s camera at it").font(.headline)
                HStack {
                    TextField("Network", text: $name)
                    if !known.isEmpty { Menu("") { ForEach(known, id: \.self) { other in Button(other) { name = other; password = "" } } }.menuStyle(.borderlessButton).fixedSize() }
                }
                HStack {
                    if isShown { TextField("Password", text: $password) } else { SecureField("Password", text: $password) }
                    Button { isShown.toggle() } label: { Image(systemName: isShown ? "eye.slash" : "eye") }.buttonStyle(.borderless).help(isShown ? "Hide it" : "Show it")
                }
                HStack {
                    Button(isAsking ? "Asking…" : "From the Keychain") { ask() }.disabled(isAsking || name.isEmpty)
                    Button("Copy") { Passwords.copy(password) }.disabled(password.isEmpty)
                }
                Text("macOS asks for your Mac’s password before it hands one out.").font(.caption).foregroundStyle(.secondary)
            }
            .textFieldStyle(.roundedBorder)
        }
        .padding(24)
    }
    private func ask() {
        isAsking = true
        let name = name
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Toolbox.run("/usr/bin/security", ["find-generic-password", "-D", "AirPort network password", "-a", name, "-w"])
            DispatchQueue.main.async {
                isAsking = false
                if found.ok { password = found.text.trimmingCharacters(in: .newlines) } else { Toolbox.shared.say("wifi", "No password found. You can type it in", for: 4) }
            }
        }
    }
}
