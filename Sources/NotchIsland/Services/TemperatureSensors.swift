import Foundation

/// CPU/GPU temperatures on Apple silicon, read from the HID thermal sensors (the same source
/// monitoring apps use). These are private IOKit functions, looked up at runtime: if any are missing
/// on a future macOS, temperatures simply aren't shown.
final class TemperatureSensors {
    struct Reading {
        var cpu: Double?
        var gpu: Double?
    }

    private typealias CreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Int32
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> Unmanaged<CFArray>?
    private typealias CopyPropertyFn = @convention(c) (UnsafeRawPointer, CFString) -> Unmanaged<AnyObject>?
    private typealias CopyEventFn = @convention(c) (UnsafeRawPointer, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias GetFloatFn = @convention(c) (UnsafeRawPointer, Int32) -> Double

    private var client: UnsafeMutableRawPointer?
    private var copyServices: CopyServicesFn?
    private var copyProperty: CopyPropertyFn?
    private var copyEvent: CopyEventFn?
    private var getFloat: GetFloatFn?

    private static let temperatureEventType: Int64 = 15            // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = Int32(15 << 16)   // IOHIDEventFieldBase(kIOHIDEventTypeTemperature)

    init() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return }
        func load<T>(_ name: String, as: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let create = load("IOHIDEventSystemClientCreate", as: CreateFn.self),
              let setMatching = load("IOHIDEventSystemClientSetMatching", as: SetMatchingFn.self),
              let copyServices = load("IOHIDEventSystemClientCopyServices", as: CopyServicesFn.self),
              let copyProperty = load("IOHIDServiceClientCopyProperty", as: CopyPropertyFn.self),
              let copyEvent = load("IOHIDServiceClientCopyEvent", as: CopyEventFn.self),
              let getFloat = load("IOHIDEventGetFloatValue", as: GetFloatFn.self),
              let client = create(kCFAllocatorDefault)
        else { return }

        // Apple vendor page 0xFF00, usage 5 = temperature sensors.
        let matching = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary
        _ = setMatching(client, matching)
        self.client = client
        self.copyServices = copyServices
        self.copyProperty = copyProperty
        self.copyEvent = copyEvent
        self.getFloat = getFloat
    }

    var isAvailable: Bool { client != nil }

    /// Averages the CPU-die sensors and the GPU sensors. Values outside 10–125 °C are ignored.
    func read() -> Reading {
        guard let client, let copyServices, let copyProperty, let copyEvent, let getFloat,
              let services = copyServices(client)?.takeRetainedValue() as? [AnyObject]
        else { return Reading() }

        var cpu: [Double] = []
        var gpu: [Double] = []
        var other: [Double] = []

        for service in services {
            let pointer = UnsafeRawPointer(Unmanaged.passUnretained(service).toOpaque())
            guard let name = copyProperty(pointer, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = copyEvent(pointer, Self.temperatureEventType, 0, 0)?.takeRetainedValue()
            else { continue }
            let value = getFloat(UnsafeRawPointer(Unmanaged.passUnretained(event).toOpaque()), Self.temperatureField)
            guard value > 10, value < 125 else { continue }

            let lower = name.lowercased()
            if lower.contains("gpu") {
                gpu.append(value)
            } else if lower.contains("tdie") || lower.contains("acc mtr") || lower.contains("cpu") || lower.contains("soc") {
                cpu.append(value)
            } else {
                other.append(value)
            }
        }

        func average(_ values: [Double]) -> Double? {
            values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        return Reading(cpu: average(cpu) ?? average(other), gpu: average(gpu))
    }
}
