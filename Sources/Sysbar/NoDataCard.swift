import SysbarCore
import SwiftUI

/// A card for a figure the machine does not report (a server without a GPU, a Mac that has not
/// allowed power readings), so a card the user switched on never silently disappears.
struct NoDataCard: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            CardHeader(title: title, icon: { Image(systemName: symbol) }) { EmptyView() }
            HStack(spacing: 6) {
                Image(systemName: "nosign").imageScale(.small)
                Text(L("No data"))
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
            Spacer(minLength: 0)
        }
        .cardChrome(fillsHeight: true)
        .accessibilityElement(children: .combine)
    }
}
