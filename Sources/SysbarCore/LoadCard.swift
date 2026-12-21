import Foundation

/// The cards of this Mac's panel: the menu bar's metrics, stored under the same names, and load,
/// which has no menu bar readout.
public enum LocalCard: String, CaseIterable, Sendable {
    case cpu, gpu, memory, power, disk, network, load

    /// The cards shown until the user chooses. Load is left to be switched on, so a panel nobody
    /// arranged looks as it did.
    public static let defaults: [LocalCard] = allCases.filter { $0 != .load }

    /// The metric this card shows; nil for load.
    public var metric: MenuBarMetric? { MenuBarMetric(rawValue: rawValue) }

    public var title: String { metric?.title ?? L("Load") }
}

extension LoadAverage {
    /// This Mac's load averages.
    public static func current() -> LoadAverage? {
        var values = [Double](repeating: 0, count: 3)
        guard getloadavg(&values, 3) == 3 else { return nil }
        return LoadAverage(one: values[0], five: values[1], fifteen: values[2])
    }
}

/// Load averages read against the number of cores: 1 means every core was busy on average, and
/// more than 1 that work was waiting.
public enum LoadPercent {
    /// Nil when the core count is unknown.
    public static func fraction(_ load: Double, cores: Int) -> Double? {
        cores > 0 ? load / Double(cores) : nil
    }

    /// 0 to 100%, stretched only when a sample is higher.
    public static func graphRange(_ fractions: [Double]) -> ClosedRange<Double> {
        0...max(1, fractions.max() ?? 1)
    }
}

/// One reading of a machine's load, from this Mac or a remote device.
public struct LoadCardSample: Equatable, Sendable {
    public let load: LoadAverage?
    public let cores: Int

    public init(load: LoadAverage?, cores: Int) {
        self.load = load
        self.cores = cores
    }
}

/// What the Load card says, the same for this Mac and a remote device.
public struct LoadCardContent: Equatable, Sendable {
    /// The 1 minute load as a share of the cores.
    public let value: String
    /// The 1, 5 and 15 minute shares.
    public let detail: String
    /// The core count, for the card's header.
    public let note: String
    /// The raw values and what they mean.
    public let help: String
    public let series: [Double]
    public let range: ClosedRange<Double>
    public let load: LoadLevel?

    public init(samples: [LoadCardSample], isLinux: Bool) {
        let latest = samples.last
        let cores = latest?.cores ?? 0
        let average = latest?.load
        let shares = average.map { [$0.one, $0.five, $0.fifteen].compactMap { LoadPercent.fraction($0, cores: cores) } } ?? []

        series = samples.compactMap { sample in
            sample.load.flatMap { LoadPercent.fraction($0.one, cores: sample.cores) }
        }
        range = LoadPercent.graphRange(series)
        value = shares.first.map(Format.percent) ?? "–"
        detail = shares.map(Format.percent).joined(separator: " · ")
        load = shares.first.map { LoadLevel(fraction: $0) }
        let coreCount = cores > 0 ? L("Cores: %@", "\(cores)") : ""
        note = coreCount
        help = average.map { average in
            let raw = [average.one, average.five, average.fifteen].map { Format.decimal($0, digits: 2) }
            return [
                L("Load average: %1$@ · %2$@ · %3$@ (1, 5 and 15 min)", raw[0], raw[1], raw[2]),
                coreCount,
                L("Above 100% work is waiting for a core."),
                isLinux ? L("On Linux, load also counts waiting for disks.") : "",
            ].filter { !$0.isEmpty }.joined(separator: "\n")
        } ?? ""
    }
}
