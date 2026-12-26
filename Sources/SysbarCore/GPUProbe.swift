import Foundation
import IOKit

/// GPU readings from the IORegistry. Both are readable without elevated privileges.
public enum GPUProbe {
    /// Whole-device utilization for the interval between two readings of the per-client
    /// accumulated GPU time counters (the same counters the per-app GPU column uses). Only
    /// processes present in both readings contribute, so a closed app stops counting at once
    /// instead of leaving its last share behind, and a counter that goes backwards counts as zero.
    /// Stateful: use from one queue.
    public struct Sampler {
        private var previous: (nanos: UInt64, clients: [Int32: UInt64])?

        public init() {}

        /// Utilization 0...1 since the previous call, or nil on the first call (the baseline).
        public mutating func sample(clients: [Int32: UInt64], atNanos nanos: UInt64) -> Double? {
            let last = previous
            previous = (nanos, clients)
            guard let last else { return nil }
            guard nanos > last.nanos else { return 0 }
            return GPUProbe.utilization(
                previous: last.clients, current: clients, seconds: Double(nanos - last.nanos) / 1e9
            )
        }
    }

    /// Sums the per-process GPU time deltas over `seconds` as a 0...1 share of the interval.
    public static func utilization(previous: [Int32: UInt64], current: [Int32: UInt64], seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        let nanosecondsPerSecond = 1e9
        let busy = current.reduce(0.0) { total, item in
            guard let before = previous[item.key] else { return total }
            return total + CounterRate.perSecond(previous: before, current: item.value, seconds: seconds)
        }
        return min(max(busy / nanosecondsPerSecond, 0), 1)
    }

    /// Accumulated GPU time in nanoseconds per client process, from the accelerator's user clients.
    public static func clientGPUNanoseconds() -> [Int32: UInt64] {
        var totals: [Int32: UInt64] = [:]
        forEachAccelerator { accelerator in
            forEachChild(of: accelerator) { client in
                guard
                    let creator = property(client, "IOUserClientCreator") as? String,
                    let pid = pid(fromClientCreator: creator),
                    let usage = property(client, "AppUsage") as? [[String: Any]]
                else { return }
                let nanoseconds = usage.reduce(UInt64(0)) {
                    $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0)
                }
                totals[pid, default: 0] += nanoseconds
            }
        }
        return totals
    }

    /// Parses the process id out of `IOUserClientCreator`, which reads like "pid 373, logd".
    static func pid(fromClientCreator creator: String) -> Int32? {
        guard creator.hasPrefix("pid ") else { return nil }
        let digits = creator.dropFirst("pid ".count).prefix { $0.isNumber }
        return Int32(digits)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func forEachAccelerator(_ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var service = IOIteratorNext(iterator)
        while service != 0 {
            body(service)
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
    }

    private static func forEachChild(of parent: io_registry_entry_t, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        let options = IOOptionBits(kIORegistryIterateRecursively)
        guard IORegistryEntryCreateIterator(parent, kIOServicePlane, options, &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var child = IOIteratorNext(iterator)
        while child != 0 {
            body(child)
            IOObjectRelease(child)
            child = IOIteratorNext(iterator)
        }
    }
}
