import SysbarCore
import SwiftUI

/// The popover content for a remote machine: connection status, cards, and its busiest processes.
struct RemoteView: View {
    @ObservedObject var monitor: RemoteMonitor
    /// The cards this device is set to show; the ones its machine cannot report are skipped.
    let cards: [RemoteCard]
    let layout: CardLayoutMode
    var isWide = false
    let temperatureUnit: TemperatureUnit
    let rowLimit: Int
    let onRetry: () -> Void

    @State private var sort: AppSortKey = .cpu

    var body: some View {
        let samples = monitor.history.items

        VStack(alignment: .leading, spacing: 12) {
            statusRow(latest: samples.last)
            if let latest = samples.last {
                // Every chosen card is drawn; one this machine cannot report says so instead of vanishing.
                let visible = cards

                if !visible.isEmpty {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(), spacing: 8),
                            count: CardLayout.columns(forCount: visible.count, mode: layout, isWide: isWide)
                        ),
                        spacing: 8
                    ) {
                        ForEach(visible, id: \.self) { chosen in
                            switch chosen.readiness(of: latest, sampleCount: samples.count) {
                            case .ready: card(for: chosen, samples, latest)
                            case .loading: SkeletonCard(title: chosen.panelTitle, symbol: chosen.panelSymbol)
                            case .noData: NoDataCard(title: chosen.panelTitle, symbol: chosen.panelSymbol)
                            }
                        }
                    }
                }
                AppsTable(
                    title: L("Top processes"),
                    apps: Self.apps(from: latest.processes, cores: latest.cores),
                    columns: latest.processColumns, rowLimit: rowLimit, sort: sort, onSort: { sort = $0 }
                )
            } else if case .connecting = monitor.state {
                RemoteSkeleton(cards: cards, layout: layout, isWide: isWide, rowLimit: rowLimit)
            }
        }
    }

    // MARK: Status

    @ViewBuilder
    private func statusRow(latest: RemoteSnapshot?) -> some View {
        switch monitor.state {
        case .idle:
            EmptyView()
        case .connecting:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Connecting…")).foregroundStyle(.secondary)
            }
            .font(.callout)
        case .live:
            EmptyView()
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(LoadLevel.high.color)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("Try again"), action: onRetry)
            }
        }
    }

    // MARK: Cards

    @ViewBuilder
    private func card(for card: RemoteCard, _ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        switch card {
        case .cpu: cpuCard(samples, latest)
        case .memory: memoryCard(samples, latest)
        case .load: loadCard(samples, latest)
        case .network: networkCard(samples, latest)
        case .disk: diskCard(samples, latest)
        case .gpu: gpuCard(samples, latest)
        case .power: powerCard(samples, latest)
        }
    }

    private func cpuCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let series = samples.compactMap(\.cpuUsage)
        return card(
            title: L("CPU"), symbol: "cpu",
            value: latest.cpuUsage.map(Format.percent) ?? "–",
            note: latest.cpuTemperature.map { temperatureUnit.format(celsius: $0) } ?? "",
            help: statsHelp(series, Format.percent),
            series: series, range: 0...1,
            load: latest.cpuUsage.map { LoadLevel(fraction: $0) }
        )
    }

    private func memoryCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        card(
            title: L("Memory"), symbol: "memorychip",
            value: latest.memory.map { Format.gigabytes($0.usedBytes) } ?? "–",
            note: latest.memory.map { Format.totalMemory($0.totalBytes) } ?? "", help: "",
            series: samples.compactMap { $0.memory?.fraction }, range: 0...1,
            load: latest.memory.map { LoadLevel(fraction: $0.fraction) }
        )
    }

    private func loadCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let content = LoadCardContent(
            samples: samples.map { LoadCardSample(load: $0.load, cores: $0.cores) }, isLinux: latest.os == .linux
        )
        return card(
            title: L("Load"), symbol: "gauge.with.dots.needle.33percent",
            value: content.value, detail: content.detail, note: content.note, help: content.help,
            series: content.series, range: content.range, load: content.load
        )
    }

    private func networkCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let flow = samples.compactMap(\.network)
        return card(
            title: L("Network"), symbol: "arrow.up.arrow.down",
            value: latest.network.map { "↓\(Format.rate($0.inbound)) ↑\(Format.rate($0.outbound))" } ?? "–", unit: "/s",
            spokenValue: latest.network.map { L("download %1$@, upload %2$@", spokenRate($0.inbound), spokenRate($0.outbound)) },
            note: "", help: L("↓ Download · ↑ Upload"),
            series: flow.map(\.inbound), secondary: flow.map(\.outbound),
            readouts: flowReadouts(latest.network), range: nil, load: nil, tint: FlowColors.inbound
        )
    }

    private func diskCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let flow = samples.compactMap(\.disk)
        let space = latest.diskSpace
        let spaceHelp = space.map {
            L("%1$@ free of %2$@", Format.diskSize($0.availableBytes), Format.diskSize($0.totalBytes))
        }
        let sourceHelp = latest.diskSpaceExcludesPurgeable ? L("Space macOS can free on its own is not counted") : nil
        return card(
            title: L("Disk"), symbol: "internaldrive",
            value: latest.disk.map { "↓\(Format.rate($0.inbound)) ↑\(Format.rate($0.outbound))" } ?? "–", unit: "/s",
            spokenValue: latest.disk.map { L("read %1$@, write %2$@", spokenRate($0.inbound), spokenRate($0.outbound)) },
            note: space.map { L("%@ free", Format.diskSize($0.availableBytes)) } ?? "",
            noteColor: space.flatMap(PopoverView.noteColor(for:)),
            help: [L("↓ Read · ↑ Write"), spaceHelp, sourceHelp].compactMap { $0 }.joined(separator: "\n"),
            series: flow.map(\.inbound), secondary: flow.map(\.outbound),
            readouts: flowReadouts(latest.disk), range: nil, load: nil, tint: FlowColors.inbound
        )
    }

    /// The two figures of a card with a direction each: in (read, download) and out (write, upload).
    private func flowReadouts(_ io: IOThroughput?) -> [Readout] {
        guard let io else { return [] }
        return [
            Readout(text: "↓" + Format.rate(io.inbound), color: FlowColors.inbound),
            Readout(text: "↑" + Format.rate(io.outbound), color: FlowColors.outbound),
        ]
    }

    private func gpuCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let series = samples.compactMap(\.gpuUsage)
        return card(
            title: L("GPU"), symbol: "display",
            value: latest.gpuUsage.map(Format.percent) ?? "–",
            note: "", help: statsHelp(series, Format.percent),
            series: series, range: 0...1,
            load: latest.gpuUsage.map { LoadLevel(fraction: $0) }
        )
    }

    private func powerCard(_ samples: [RemoteSnapshot], _ latest: RemoteSnapshot) -> some View {
        let content = PowerCardContent(
            samples: samples.map { PowerCardSample(headline: $0.headlinePower, battery: $0.battery, components: $0.power) }
        )
        return card(
            title: L("Power"), symbol: content.symbol, value: content.value,
            note: content.note, noteSymbol: content.noteSymbol, help: content.help,
            series: content.series, secondary: content.secondary, secondaryTint: FlowColors.charge,
            readouts: content.readouts, range: nil, load: content.load, tint: content.tint
        )
    }

    private func card(
        title: String, symbol: String, value: String, unit: String = "", detail: String = "", spokenValue: String? = nil,
        note: String, noteColor: Color? = nil, noteSymbol: NoteSymbol? = nil, help: String,
        series: [Double], secondary: [Double]? = nil, secondaryTint: Color = FlowColors.outbound, readouts: [Readout] = [],
        range: ClosedRange<Double>?, load: LoadLevel?, tint: Color? = nil
    ) -> some View {
        MetricCard(
            title: title, symbol: symbol, value: value, unit: unit, detail: detail, spokenValue: spokenValue, note: note,
            noteColor: noteColor, noteSymbol: noteSymbol,
            series: series, secondary: secondary, secondaryTint: secondaryTint, readouts: readouts,
            capacity: monitor.history.capacity, range: range,
            tint: tint ?? load?.cardColor ?? FlowColors.inbound, help: help
        )
    }

    // MARK: Helpers

    private func statsHelp(_ series: [Double], _ format: (Double) -> String) -> String {
        guard let stats = SeriesStats.of(series) else { return "" }
        return L("Peak %@", format(stats.max))
    }

    /// Processes with the same name (a server's many workers) fold into one row. `ps` reports a share
    /// of one core, so it is divided over the server's cores to match its CPU card.
    private static func apps(from processes: [RemoteProcess], cores: Int) -> [AppUsage] {
        Dictionary(grouping: processes, by: \.name).map { name, items in
            let inbound = items.compactMap(\.networkInbound)
            let outbound = items.compactMap(\.networkOutbound)
            return AppUsage(
                name: name,
                cpu: items.map(\.cpu).reduce(0, +) / Double(max(cores, 1)),
                memoryBytes: items.map(\.memoryBytes).reduce(0, +),
                gpu: items.map(\.gpu).reduce(0, +), powerWatts: 0,
                networkInbound: inbound.isEmpty ? nil : inbound.reduce(0, +),
                networkOutbound: outbound.isEmpty ? nil : outbound.reduce(0, +)
            )
        }
    }
}
