/// Turns the cumulative per-process counters of successive samples into each app's GPU share and
/// network rates. Deltas are taken per process id, so a process that exits does not make its app's
/// total go backwards. A process seen for the first time is a baseline, as on this Mac.
struct RemoteProcessRates {
    private var previous: (sample: RemoteRawSample, nanos: UInt64)?

    mutating func apply(to raw: RemoteRawSample, atNanos nanos: UInt64) -> [RemoteProcess] {
        let last = previous
        previous = (raw, nanos)
        guard let last else { return raw.processes }
        // Replies take a varying time to arrive, so the machine's own clock times the counters best.
        let remote = Self.both(last.sample.processClock, raw.processClock)
        let (start, end) = remote ?? (last.nanos, nanos)
        guard end > start else { return raw.processes }
        let seconds = Double(end - start) / 1e9

        let inbound = Self.rates(last.sample.processNetwork, raw.processNetwork) {
            CounterRate.perSecond(previous: $0.received, current: $1.received, seconds: seconds)
        }
        let outbound = Self.rates(last.sample.processNetwork, raw.processNetwork) {
            CounterRate.perSecond(previous: $0.sent, current: $1.sent, seconds: seconds)
        }
        // GPU counters are nanoseconds, so their rate per second over 1e9 is the share of time.
        let gpu = Self.rates(last.sample.processGPU, raw.processGPU) {
            CounterRate.perSecond(previous: $0, current: $1, seconds: seconds) / 1e9
        }
        let hasNetwork = !raw.processNetwork.isEmpty && !last.sample.processNetwork.isEmpty

        return raw.processes.map { process in
            var process = process
            process.gpu = min(gpu[process.name] ?? 0, 1)
            if hasNetwork {
                process.networkInbound = inbound[process.name] ?? 0
                process.networkOutbound = outbound[process.name] ?? 0
            }
            return process
        }
    }

    private static func both(_ first: UInt64?, _ second: UInt64?) -> (UInt64, UInt64)? {
        guard let first, let second else { return nil }
        return (first, second)
    }

    private static func rates<Value>(
        _ before: [Int32: RemoteProcessCounter<Value>], _ now: [Int32: RemoteProcessCounter<Value>],
        _ rate: (Value, Value) -> Double
    ) -> [String: Double] {
        var totals: [String: Double] = [:]
        for (pid, counter) in now {
            guard let old = before[pid], old.name == counter.name else { continue }
            totals[counter.name, default: 0] += rate(old.value, counter.value)
        }
        return totals
    }
}
