import AppKit
import Darwin
import Foundation
import IOKit

/// One row in the "Top Apps" lists.
struct ProcessUsage: Identifiable, Equatable {
    let id: Int32          // process ID
    let name: String
    let value: Double      // CPU/GPU: fraction of one core / the GPU (can exceed 1 for CPU); memory: bytes
    let icon: NSImage?

    static func == (a: ProcessUsage, b: ProcessUsage) -> Bool {
        a.id == b.id && a.name == b.name && abs(a.value - b.value) < 0.0005
    }
}

/// CPU, GPU, memory and network usage. Sampled only while the System tab is on screen.
final class SystemStats: ObservableObject {
    @Published private(set) var cpu: Double = 0          // 0...1
    @Published private(set) var gpu: Double?             // 0...1
    @Published private(set) var memoryUsed: Double = 0   // bytes
    @Published private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    @Published private(set) var downBytesPerSec: Double = 0
    @Published private(set) var upBytesPerSec: Double = 0
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var thermal: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published private(set) var cpuTemperature: Double?
    @Published private(set) var gpuTemperature: Double?
    /// Bytes on the startup disk.
    @Published private(set) var diskFree: Double = 0
    @Published private(set) var diskTotal: Double = 0
    @Published private(set) var topCPU: [ProcessUsage] = []
    @Published private(set) var topGPU: [ProcessUsage] = []
    @Published private(set) var topMemory: [ProcessUsage] = []

    /// Per-app lists cost a little more to gather, so they're only sampled while they're on screen.
    var processesVisible = false {
        didSet { if processesVisible && !oldValue && timer != nil { sample() } }
    }

    private let sensors = TemperatureSensors()
    private var lastGPUTimes: [Int32: UInt64] = [:]
    private var lastGPUSample: Date?
    private var appInfo: [Int32: (name: String, icon: NSImage?)] = [:]

    private var timer: Timer?
    private var lastTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private var lastNet: (down: UInt64, up: UInt64, time: Date)?
    private let queue = DispatchQueue(label: "notchisland.stats", qos: .utility)

    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }

    func start(interval: Double) {
        stop()
        sample()
        readDisk()
        let t = Timer(timeInterval: max(interval, 1), repeats: true) { [weak self] _ in self?.sample() }
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        lastNet = nil
    }

    /// Free space changes slowly, so once each time the tab opens is enough.
    private func readDisk() {
        queue.async { [weak self] in
            let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
            guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys), let total = values.volumeTotalCapacity else { return }
            let free = Double(values.volumeAvailableCapacityForImportantUsage ?? 0)
            DispatchQueue.main.async {
                self?.diskTotal = Double(total)
                self?.diskFree = free
            }
        }
    }

    private func sample() {
        queue.async { [weak self] in
            guard let self else { return }
            let cpu = self.readCPU()
            let mem = Self.readMemory()
            let net = Self.readNetwork()
            let gpu = Self.readGPU()
            let temps = self.sensors.read()
            let processes = self.processesVisible ? self.readProcesses() : nil
            let gpuApps = self.processesVisible ? self.readGPUApps() : nil
            DispatchQueue.main.async {
                self.cpuTemperature = temps.cpu
                self.gpuTemperature = temps.gpu
                if let processes {
                    self.topCPU = processes.cpu
                    self.topMemory = processes.memory
                }
                if let gpuApps { self.topGPU = gpuApps }
                if let cpu {
                    self.cpu = cpu
                    self.cpuHistory = Array((self.cpuHistory + [cpu]).suffix(30))
                }
                if let mem { self.memoryUsed = mem }
                self.gpu = gpu
                let now = Date()
                if let last = self.lastNet, net.down >= last.down, net.up >= last.up {
                    let dt = max(now.timeIntervalSince(last.time), 0.1)
                    self.downBytesPerSec = Double(net.down - last.down) / dt
                    self.upBytesPerSec = Double(net.up - last.up) / dt
                }
                self.lastNet = (net.down, net.up, now)
                self.thermal = ProcessInfo.processInfo.thermalState
            }
        }
    }

    // MARK: - Top apps

    /// CPU and memory per process, from `ps` (the same figures Activity Monitor's columns are based on).
    private func readProcesses() -> (cpu: [ProcessUsage], memory: [ProcessUsage]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        guard (try? process.run()) != nil else { return ([], []) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8) else { return ([], []) }

        var rows: [(pid: Int32, cpu: Double, rss: Double, comm: String)] = []
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int32(parts[0]), pid > 0,
                  let cpu = Double(parts[1].replacingOccurrences(of: ",", with: ".")),
                  let rss = Double(parts[2]) else { continue }
            rows.append((pid, cpu, rss * 1024, String(parts[3])))
        }
        let cpu = rows.sorted { $0.cpu > $1.cpu }.prefix(3).map {
            usage(pid: $0.pid, fallback: $0.comm, value: $0.cpu / 100)
        }
        let memory = rows.sorted { $0.rss > $1.rss }.prefix(3).map {
            usage(pid: $0.pid, fallback: $0.comm, value: $0.rss)
        }
        return (cpu, memory)
    }

    /// GPU time per app, from the GPU driver's per-client counters.
    private func readGPUApps() -> [ProcessUsage] {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AGXDeviceUserClient"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var totals: [Int32: (time: UInt64, name: String)] = [:]
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let creator = dict["IOUserClientCreator"] as? String,
               let usage = dict["AppUsage"] as? [[String: Any]] {
                // "pid 512, Safari"
                let pieces = creator.components(separatedBy: ", ")
                if let pidText = pieces.first?.replacingOccurrences(of: "pid ", with: ""), let pid = Int32(pidText) {
                    let time = usage.reduce(UInt64(0)) { $0 + ((($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value) ?? 0) }
                    let name = pieces.dropFirst().joined(separator: ", ")
                    totals[pid] = ((totals[pid]?.time ?? 0) + time, name)
                }
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }

        let now = Date()
        defer {
            lastGPUTimes = totals.mapValues(\.time)
            lastGPUSample = now
        }
        guard let last = lastGPUSample else { return [] }
        let elapsed = max(now.timeIntervalSince(last), 0.1) * 1_000_000_000
        return totals.compactMap { pid, entry -> ProcessUsage? in
            guard let previous = lastGPUTimes[pid], entry.time > previous else { return nil }
            return usage(pid: pid, fallback: entry.name, value: min(Double(entry.time - previous) / elapsed, 1))
        }
        .sorted { $0.value > $1.value }
        .prefix(3)
        .map { $0 }
    }

    /// Uses the app's real name and icon when the process is an app.
    private func usage(pid: Int32, fallback: String, value: Double) -> ProcessUsage {
        if let cached = appInfo[pid] {
            return ProcessUsage(id: pid, name: cached.name, value: value, icon: cached.icon)
        }
        let app = NSRunningApplication(processIdentifier: pid)
        let info = (name: app?.localizedName ?? fallback, icon: app?.icon.flatMap { ReadyIcon.ready($0, points: 20) })
        if appInfo.count > 300 { appInfo.removeAll() }
        appInfo[pid] = info
        return ProcessUsage(id: pid, name: info.name, value: value, icon: info.icon)
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = (user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1),
                     idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
        defer { lastTicks = ticks }
        guard let last = lastTicks else { return nil }
        let used = Double((ticks.user &- last.user) &+ (ticks.system &- last.system) &+ (ticks.nice &- last.nice))
        let total = used + Double(ticks.idle &- last.idle)
        return total > 0 ? used / total : nil
    }

    private static func readMemory() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(getpagesize())
        let appMemory = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        return (appMemory + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private static func readNetwork() -> (down: UInt64, up: UInt64) {
        var down: UInt64 = 0
        var up: UInt64 = 0
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0 else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var pointer = addresses
        while let entry = pointer {
            let name = String(cString: entry.pointee.ifa_name)
            if name.hasPrefix("en"),
               let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               let data = entry.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) {
                down += UInt64(data.pointee.ifi_ibytes)
                up += UInt64(data.pointee.ifi_obytes)
            }
            pointer = entry.pointee.ifa_next
        }
        return (down, up)
    }

    private static func readGPU() -> Double? {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var result: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any],
               let perf = dict["PerformanceStatistics"] as? [String: Any],
               let utilization = perf["Device Utilization %"] as? Int {
                result = Double(utilization) / 100
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return result
    }
}

private let memoryFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .memory
    f.allowedUnits = [.useKB, .useMB, .useGB]
    f.allowsNonnumericFormatting = false
    return f
}()

private let speedFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .binary
    f.allowedUnits = [.useKB, .useMB, .useGB]
    f.allowsNonnumericFormatting = false
    return f
}()

func formatBytes(_ bytes: Double, perSecond: Bool = false) -> String {
    let count = Int64(max(bytes, 0))
    return perSecond ? speedFormatter.string(fromByteCount: count) + "/s" : memoryFormatter.string(fromByteCount: count)
}
