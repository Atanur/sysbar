import SwiftUI
import SysbarCore

/// An extension's own tab: the sections its panel function gave, each on a card, or what it shows
/// beside the notch when it has no panel. It asks again as the tab opens, and every half minute
/// while it stays open.
struct ExtensionTabPage: View {
    @ObservedObject var extensions: ExtensionManager
    let id: String
    let isWide: Bool
    let maxHeight: CGFloat

    private static let refresh: Duration = .seconds(30)

    var body: some View {
        ScrollView {
            content
        }
        .scrollIndicators(.never)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: id) {
            while !Task.isCancelled {
                extensions.refreshPanel(id)
                try? await Task.sleep(for: Self.refresh)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !extensions.panelIDs.contains(id) {
            islandCard
        } else {
            switch extensions.panels[id] {
            case nil:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, minHeight: 60)
            case .failure(let error)?:
                Label(error.message, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .tabCard()
            case .success(let sections)?:
                let filled = sections.filter { !$0.rows.isEmpty }
                if filled.isEmpty {
                    Text(L("Nothing to show")).foregroundStyle(.secondary).tabCard()
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: isWide && filled.count > 1 ? 2 : 1),
                        spacing: 10
                    ) {
                        ForEach(filled) { section in
                            VStack(alignment: .leading, spacing: 2) {
                                if let title = section.title {
                                    Text(title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.bottom, 4)
                                }
                                ForEach(section.rows) { row in
                                    ExtensionPanelRowView(row: row) { extensions.choose(row, of: id) }
                                }
                            }
                            .tabCard()
                        }
                    }
                }
            }
        }
    }

    /// For an extension that only shows something beside the notch: that, larger.
    private var islandCard: some View {
        HStack(spacing: 10) {
            if let symbol = extensions.islands[id]?.symbol ?? extensions.manifest(for: id)?.symbol {
                Image(systemName: symbol).font(.title2).foregroundStyle(.secondary)
            }
            Text(extensions.islands[id]?.text ?? "")
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Spacer(minLength: 0)
        }
        .tabCard()
    }
}

/// One row of an extension's part: icon, title and subtitle, a value at its end and a bar under it,
/// and a highlight on hover when choosing it does something.
private struct ExtensionPanelRowView: View {
    let row: ExtensionRow
    let choose: () -> Void
    @State private var hovered = false

    private var isActionable: Bool { row.action != .none }

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if let symbol = row.symbol {
                        Image(systemName: symbol).frame(width: 16).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.title).lineLimit(1)
                        if !row.subtitle.isEmpty {
                            Text(row.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if let value = row.value {
                        Text(value).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                if let progress = row.progress {
                    ProgressView(value: progress).controlSize(.small)
                }
            }
            .font(.callout)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hovered && isActionable ? 0.08 : 0))
            )
        }
        .buttonStyle(.plain)
        .disabled(!isActionable)
        .onHover { hovered = $0 }
    }
}
