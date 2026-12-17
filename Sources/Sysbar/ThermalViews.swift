import SysbarCore
import SwiftUI

/// The Fans tab: what is warming this Mac and why, a gauge of the hottest part, every part's
/// temperature, the last minutes as a graph, and the fans with their automatic or manual control.
/// Under the notch the cards are in two columns; in the menu bar's popover, one above the other.
struct FansTabPage: View {
    let history: BoundedHistory<Snapshot>
    let unit: TemperatureUnit
    let warning: HeatWarning
    @ObservedObject var fans: FanController
    @ObservedObject var helper: HelperConnection
    let isWide: Bool

    private var reading: ThermalReading? { history.items.last?.thermal }
    private var assessment: ThermalAssessment? { ThermalAssessment.assess(history.items) }

    var body: some View {
        if isWide {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 10) { hero; sensors }
                    .frame(maxWidth: .infinity)
                VStack(spacing: 10) { graph; fanCard }
                    .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 10) { hero; sensors; graph; fanCard }
        }
    }

    // MARK: Summary

    /// The hottest part's temperature on a gauge, coloured by how hot it is, and beside it the cause
    /// in a few words, what it means, and which way the temperature is going.
    private var hero: some View {
        let hottest = assessment?.celsius ?? reading?.temperatures.values.max()
        let level = assessment?.level ?? hottest.map(ThermalAssessment.heatLevel(celsius:)) ?? .low
        return HStack(alignment: .center, spacing: 14) {
            TemperatureGauge(celsius: hottest, level: level, unit: unit)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(assessment?.cause.title ?? L("Temperature and fans")).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(assessment?.cause.detail ?? L("This Mac's temperature sensors cannot be read."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                // The chips wrap under each other when the column is too narrow for them in a row.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { chips }
                    VStack(alignment: .leading, spacing: 4) { chips }
                }
            }
        }
        .tabCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var chips: some View {
        let level = assessment?.level ?? .low
        if let trend = assessment?.trendPerMinute, abs(trend) >= 0.5 { trendChip(trend) }
        if let assessment {
            Chip(symbol: assessment.source.symbol, text: L("%@ is the warmest", assessment.source.title))
        }
        if assessment?.needsAttention(warning) == true {
            Chip(symbol: "exclamationmark.triangle.fill", text: L("Heat warning"), tint: level.color)
        }
    }

    private func trendChip(_ perMinute: Double) -> some View {
        let degrees = unit == .celsius ? perMinute : perMinute * 9 / 5
        return Chip(
            symbol: degrees > 0 ? "arrow.up.right" : "arrow.down.right",
            text: L("%@°/min", Format.decimal(abs(degrees), digits: 1)),
            tint: degrees > 0 ? LoadLevel.high.color : LoadLevel.low.color
        )
    }

    // MARK: Sensors

    /// A tile per part: its temperature and a bar of how hot that is, the warmest part marked. In a
    /// row of four in the popover; two by two under the notch, which balances the two columns.
    private var sensors: some View {
        let sources = ThermalSource.allCases.filter { reading?.celsius($0) != nil }
        let columns = max(min(sources.count, isWide ? 2 : 4), 1)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
            ForEach(sources, id: \.self) { source in
                if let celsius = reading?.celsius(source) { sensorTile(source, celsius: celsius) }
            }
        }
    }

    private func sensorTile(_ source: ThermalSource, celsius: Double) -> some View {
        let level = ThermalAssessment.heatLevel(celsius: celsius)
        let isWarmest = source == assessment?.source
        return VStack(alignment: .leading, spacing: 5) {
            Text(source.title)
                .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(unit.format(celsius: celsius))
                .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                .contentTransition(.numericText())
                .motion(value: unit.format(celsius: celsius))
            FillBar(fraction: TemperatureGauge.fraction(celsius), color: level.color)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(isWarmest ? 0.1 : 0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(level.color.opacity(isWarmest ? 0.45 : 0), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }

    // MARK: Graph

    /// The warmest part over the samples kept, with the highest and lowest of them.
    private var graph: some View {
        let values = history.items.compactMap { $0.thermal?.temperatures.values.max() }
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let level = ThermalAssessment.heatLevel(celsius: values.last ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "chart.xyaxis.line").font(.caption).foregroundStyle(.secondary)
                Text(L("Warmest part")).font(.callout.weight(.semibold))
                Spacer(minLength: 0)
                if !values.isEmpty {
                    Text(L("%1$@ – %2$@", unit.format(celsius: low), unit.format(celsius: high)))
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if values.count > 1 {
                Sparkline(
                    values: values, capacity: history.capacity,
                    range: (low - 4)...(max(high, low + 1) + 4), color: level.color, height: 52
                )
            } else {
                Text(L("The graph fills in as readings come in."))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
        }
        .tabCard()
    }

    // MARK: Fans

    @ViewBuilder
    private var fanCard: some View {
        if let reading, !reading.fans.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(L("Fans")).font(.callout.weight(.semibold))
                    Spacer(minLength: 0)
                    ModeSwitch(isManual: modeBinding(reading))
                        .disabled(helper.state != .ready)
                }
                ForEach(reading.fans, id: \.index) { fanRow($0, count: reading.fans.count) }
                if helper.state == .ready, case .manual(let fraction) = fans.mode { manualControls(fraction) }
                helperNotes
            }
            .tabCard()
        } else {
            HStack(spacing: 8) {
                Image(systemName: "fan.slash").foregroundStyle(.secondary)
                Text(L("This Mac has no fans; it cools itself by slowing down when it must."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .tabCard()
        }
    }

    /// A fan turning at a pace that follows its speed, its speed, and where that is between its
    /// slowest and fastest.
    private func fanRow(_ fan: FanReading, count: Int) -> some View {
        let stopped = FanReading.isStopped(rpm: fan.rpm)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                SpinningFan(pace: stopped ? 0 : 0.4 + fan.fraction * 1.6, isManual: fans.mode.isManual)
                    .frame(width: 18, height: 18)
                Text(count > 1 ? L("Fan %@", "\(fan.index + 1)") : L("Fan"))
                    .font(.caption.weight(.medium))
                Spacer(minLength: 0)
                Text(stopped ? L("Stopped") : L("%@ rpm", "\(Int(fan.rpm.rounded()))"))
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .motion(value: Int(fan.rpm.rounded()))
            }
            FillBar(fraction: stopped ? 0 : fan.fraction, color: fans.mode.isManual ? .accentColor : LoadLevel(fraction: fan.fraction).cardColor)
        }
        .accessibilityElement(children: .combine)
    }

    /// The speed while it is set by hand: a slider and three steps that set it at once.
    private func manualControls(_ fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Slider(value: Binding(get: { fraction }, set: { fans.setManual($0) }), in: 0...1)
                    .controlSize(.small)
                    .accessibilityLabel(L("Fan speed"))
                    .accessibilityValue(Format.percent(fraction))
                Text(Format.percent(fraction)).font(.caption).monospacedDigit().frame(minWidth: 34, alignment: .trailing)
                    .contentTransition(.numericText())
                    .motion(value: Format.percent(fraction))
            }
            CapsulePicker(
                options: Self.presets.map { ($0.title, $0.fraction) },
                selected: Self.presets.first { abs($0.fraction - fraction) < 0.01 }?.fraction,
                onSelect: { fans.setManual($0) }
            )
            Text(L("Back to automatic when Sysbar quits or the Mac sleeps."))
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private static var presets: [(title: String, fraction: Double)] {
        [(L("Quiet"), 0.3), (L("Balanced"), 0.6), (L("Full"), 1)]
    }

    /// What fan control needs, and the last error.
    @ViewBuilder
    private var helperNotes: some View {
        switch helper.state {
        case .ready:
            EmptyView()
        case .needsApproval:
            HelperNote(text: L("Allow Sysbar in System Settings → General → Login Items to control the fans.")) {
                Button(L("Open System Settings")) { helper.openApprovalSettings() }
            }
        case .notInstalled:
            HelperNote(text: L("Fan control needs a small helper, set up once with your administrator approval.")) {
                Button(L("Set up…")) { helper.install() }
            }
        case .unavailable:
            let message = AppIdentity.isBeta
                ? "Sysbar Beta · \(L("Fan speed")) · \(L("Not available"))"
                : L("Fan control needs a signed copy of Sysbar.")
            HelperNote(text: message) { EmptyView() }
        }
        if let error = fans.lastError ?? helper.setupError {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(error).font(.caption).foregroundStyle(LoadLevel.high.color)
                Spacer(minLength: 0)
                if helper.isUnresponsive {
                    Button(L("Set up again")) { Task { await helper.reinstall() } }.controlSize(.small)
                }
            }
        }
    }

    /// Switching to manual starts from the fans' current speed, so nothing jumps.
    private func modeBinding(_ reading: ThermalReading) -> Binding<Bool> {
        Binding(
            get: { fans.mode.isManual },
            set: { manual in manual ? fans.setManual(reading.fanFraction ?? 0) : fans.setAutomatic() }
        )
    }
}

/// A three-quarter ring that fills, in the heat's colour, as the temperature climbs from cool to
/// very hot, with the temperature in its middle.
struct TemperatureGauge: View {
    let celsius: Double?
    let level: LoadLevel
    let unit: TemperatureUnit

    /// The range the ring spans.
    private static let coolest = 25.0
    private static let hottest = 105.0

    static func fraction(_ celsius: Double) -> Double {
        min(max((celsius - coolest) / (hottest - coolest), 0), 1)
    }

    var body: some View {
        let arc = 0.75
        ZStack {
            Circle().trim(from: 0, to: arc)
                .stroke(Color.primary.opacity(0.1), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: arc * Self.fraction(celsius ?? Self.coolest))
                .stroke(level.color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(135))
                .motion(.easeOut(duration: 0.4), value: celsius)
            Text(celsius.map { unit.format(celsius: $0) } ?? "–")
                .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
                .motion(value: celsius.map { unit.format(celsius: $0) })
        }
        .padding(3)
        .accessibilityHidden(true)
    }
}

/// A fan symbol that turns, `pace` turns a second; still when the pace is zero or motion is reduced.
private struct SpinningFan: View {
    let pace: Double
    let isManual: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: pace == 0 || reduceMotion)) { context in
            let turns = context.date.timeIntervalSinceReferenceDate * pace
            Image(systemName: isManual ? "fan.fill" : "fan")
                .font(.system(size: 14))
                .foregroundStyle(isManual ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .rotationEffect(.degrees(reduceMotion ? 0 : turns.truncatingRemainder(dividingBy: 1) * 360))
        }
        .accessibilityHidden(true)
    }
}

/// A thin track filled to `fraction` in `color`.
struct FillBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                if fraction > 0 {
                    Capsule().fill(color).frame(width: max(proxy.size.width * min(fraction, 1), 4))
                }
            }
        }
        .frame(height: 4)
        .motion(.easeOut(duration: 0.3), value: fraction)
        .accessibilityHidden(true)
    }
}

/// A small capsule with a symbol and a few words.
struct Chip: View {
    let symbol: String
    let text: String
    var tint: Color?

    var body: some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .foregroundStyle(tint ?? .secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill((tint ?? .primary).opacity(0.12)))
    }
}

extension View {
    /// The card every tab's blocks sit on, the same as the System page's metric cards.
    func tabCard() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.primary.opacity(0.06),
                in: RoundedRectangle(cornerRadius: MetricCardStyle.corner, style: .continuous)
            )
    }
}

/// Automatic or Manual.
private struct ModeSwitch: View {
    @Binding var isManual: Bool

    var body: some View {
        CapsulePicker(
            options: [(L("Automatic"), false), (L("Manual"), true)],
            selected: isManual,
            onSelect: { isManual = $0 }
        )
    }
}

extension ThermalSource {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "display"
        case .memory: "memorychip"
        case .battery: "battery.100"
        }
    }

    var title: String {
        switch self {
        case .cpu: L("CPU")
        case .gpu: L("GPU")
        case .memory: L("Memory")
        case .battery: L("Battery")
        }
    }
}

extension ThermalCause {
    var title: String {
        switch self {
        case .throttling: L("Slowing down to cool")
        case .cannotCool: L("Cooling at its limit")
        case .heavyWork: L("Heavy work")
        case .gpuWork: L("Graphics work")
        case .cpuWork: L("Processor work")
        case .coolingDown: L("Cooling down")
        case .warmAtRest: L("Warm at rest")
        case .normal: L("Normal")
        case .cool: L("Cool")
        }
    }

    var detail: String {
        switch self {
        case .throttling: L("macOS is lowering performance to bring the temperature down.")
        case .cannotCool: L("The fans are working hard but the heat is not going away. Check that the vents are free and the Mac is on a hard surface.")
        case .heavyWork: L("The processor and the graphics processor are both busy.")
        case .gpuWork: L("The graphics processor is busy, as when running a language model, rendering or playing a game.")
        case .cpuWork: L("The processor is busy, so its cores are the warmest part.")
        case .coolingDown: L("The load has dropped and the temperature is falling.")
        case .warmAtRest: L("Little is running but the Mac stays warm: heat from earlier work, or warm surroundings.")
        case .normal: L("Temperatures are ordinary for what is running.")
        case .cool: L("Everything is running cool.")
        }
    }
}
