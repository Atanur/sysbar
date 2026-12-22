/// The cards of this Mac's panel: the menu bar's metrics, stored under the same names.
public enum LocalCard: String, CaseIterable, Sendable {
    case cpu, gpu, memory, power, disk, network

    /// The metric this card shows.
    public var metric: MenuBarMetric? { MenuBarMetric(rawValue: rawValue) }

    public var title: String { metric?.title ?? rawValue }
}
