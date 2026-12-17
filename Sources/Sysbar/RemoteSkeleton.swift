import SysbarCore
import SwiftUI

/// One card waiting for its first reading: titled, with its figure and graph still blank.
struct SkeletonCard: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(title: title, icon: { Image(systemName: symbol) }) { EmptyView() }
            Placeholder(width: 64, height: 18).padding(.vertical, 4)
            Placeholder(height: 32)
        }
        .cardChrome(fillsHeight: true)
    }
}

/// A remote device's page while its first sample is on its way: the cards it will show, titled but
/// with their values and graphs still blank, and the process table's rows, so the panel already has
/// its final shape and nothing jumps when the numbers arrive. Every chosen card is drawn;
/// one the machine turns out not to report becomes a No data card once its first sample arrives.
struct RemoteSkeleton: View {
    let cards: [RemoteCard]
    let layout: CardLayoutMode
    var isWide = false
    let rowLimit: Int

    private static let rows = 3

    var body: some View {
        let shown = cards
        VStack(alignment: .leading, spacing: 12) {
            if !shown.isEmpty {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: 8),
                        count: CardLayout.columns(forCount: shown.count, mode: layout, isWide: isWide)
                    ),
                    spacing: 8
                ) {
                    ForEach(shown, id: \.self) { SkeletonCard(title: $0.panelTitle, symbol: $0.panelSymbol) }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L("Top processes")).font(.headline)
                ForEach(0..<min(rowLimit, Self.rows), id: \.self) { index in
                    HStack(spacing: 12) {
                        Placeholder(width: [120, 90, 106][index % 3], height: 10)
                        Spacer(minLength: 8)
                        Placeholder(width: 34, height: 10)
                        Placeholder(width: 40, height: 10)
                    }
                }
            }
        }
        // The status row above says what is happening; the blanks are only a picture of it.
        .accessibilityHidden(true)
    }
}

/// A rounded blank where a value will be, with a soft light passing over it. Still when motion is
/// reduced.
private struct Placeholder: View {
    var width: CGFloat?
    let height: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeping = false

    var body: some View {
        RoundedRectangle(cornerRadius: min(height / 2, 6), style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        LinearGradient(colors: [.clear, Color.primary.opacity(0.10), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geometry.size.width * 0.8)
                            .offset(x: sweeping ? geometry.size.width : -geometry.size.width * 0.8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: min(height / 2, 6), style: .continuous))
                    // Only the light moves; a transaction started here would reach other views.
                    .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: false), value: sweeping)
                }
            }
            .onAppear { sweeping = true }
    }
}

extension RemoteCard {
    /// The title and symbol its card has in the panel.
    var panelTitle: String {
        switch self {
        case .cpu: L("CPU")
        case .memory: L("Memory")
        case .load: L("Load")
        case .network: L("Network")
        case .disk: L("Disk")
        case .gpu: L("GPU")
        case .power: L("Power")
        }
    }

    var panelSymbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .load: "gauge.with.dots.needle.33percent"
        case .network: "arrow.up.arrow.down"
        case .disk: "internaldrive"
        case .gpu: "display"
        case .power: "bolt"
        }
    }
}
