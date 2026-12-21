import SysbarCore
import SwiftUI

/// A plain, single-colour symbol in a fixed square, so rows and headers line up.
struct IconTile: View {
    let symbol: String
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.68, weight: .regular))
            .foregroundStyle(.secondary)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A settings page: a back button on a page opened from a list, a header with a symbol, title, one
/// line of description and an optional control at the right, then content. A row made with
/// `SubpageRow` replaces the content with its own page, with a back button to this one.
struct SettingsPageScaffold<Content: View, Accessory: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    /// The page the back button returns to; nil for a page of the sidebar.
    var back: SettingsPage?
    /// Whatever, when it changes, reshapes the page (rows appearing, a group replaced), so that
    /// change is animated.
    var animating: AnyHashable = 0
    let accessory: Accessory
    let content: Content

    @State private var subpage: Subpage?
    @Environment(\.openSettingsPage) private var openPage

    init(
        symbol: String, title: String, subtitle: String, back: SettingsPage? = nil, animating: AnyHashable = 0,
        @ViewBuilder accessory: () -> Accessory, @ViewBuilder content: () -> Content
    ) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.back = back
        self.animating = animating
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let subpage {
                    BackButton(title: title) { self.subpage = nil }
                    SettingsHeader(symbol: nil, title: subpage.title, subtitle: subpage.subtitle) { EmptyView() }
                    subpage.content
                } else {
                    if let back {
                        BackButton(title: back.backTitle) { openPage(back) }
                    }
                    SettingsHeader(symbol: symbol, title: title, subtitle: subtitle) { accessory }
                    content
                }
            }
            .motion(.snappy(duration: 0.25), value: animating)
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .environment(\.openSubpage) { subpage = $0 }
        .environment(\.dismissSubpage) { subpage = nil }
    }
}

extension SettingsPageScaffold where Accessory == EmptyView {
    /// A fixed page, with the page's own title, description and symbol, and a back button to the
    /// list it is opened from.
    init(page: SettingsPage, animating: AnyHashable = 0, @ViewBuilder content: () -> Content) {
        self.init(
            symbol: page.symbol, title: page.title, subtitle: page.subtitle, back: page.parent, animating: animating,
            accessory: { EmptyView() }, content: content
        )
    }
}

/// The header of a page or a subpage: symbol, title, description and a control at the right.
struct SettingsHeader<Accessory: View>: View {
    let symbol: String?
    let title: String
    let subtitle: String
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 14) {
            if let symbol { IconTile(symbol: symbol, size: 36) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.weight(.semibold)).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory
        }
    }
}

/// "‹ Extensions": back to the list a page was opened from.
struct BackButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: "chevron.left")
                .font(.callout)
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Back to %@", title))
        .keyboardShortcut("[", modifiers: .command)
        .padding(.bottom, -8)
    }
}

/// A page inside a page, for a list too long to sit in a group: ignored apps, a vocabulary, shortcuts.
struct Subpage {
    let title: String
    var subtitle = ""
    let content: AnyView
}

/// A row that opens a list or an editor as a page of its own, with a value or count beside its chevron.
struct SubpageRow<Destination: View>: View {
    let title: String
    var subtitle: String?
    /// What is in it now, shown at the right: "3", "Detected automatically".
    var value: String?
    /// The subpage's description, under its title.
    var description = ""
    @ViewBuilder let destination: () -> Destination
    @Environment(\.openSubpage) private var open

    var body: some View {
        Button {
            open(Subpage(title: title, subtitle: description, content: AnyView(destination())))
        } label: {
            SettingsRow(title: title, subtitle: subtitle) {
                if let value { Text(value).foregroundStyle(.secondary).lineLimit(1) }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(value ?? "")
    }
}

/// One orange card at the top of a page, for what the feature needs and lacks: a permission, the
/// helper. It is the only place a page asks for one; it goes away once given.
struct SettingsNotice<Action: View>: View {
    let message: String
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(message).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            action
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.orange.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(0.35)))
        .accessibilityElement(children: .combine)
    }
}

/// A titled card of rows, with an optional line of explanation under it.
struct SettingsGroup<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0) { content }
                .settingsCard()
            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One line in a group: a title, an optional subtitle, and one control at the right. Rows carry no
/// symbol; the page's header has the only one.
struct SettingsRow<Accessory: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            accessory.environment(\.settingsRowTitle, title)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

extension EnvironmentValues {
    /// The title of the row a control sits in. A row's switch or slider has no visible label of its
    /// own, so it takes this one as its accessibility name: VoiceOver says "Launch at login, switch",
    /// not just "switch".
    @Entry var settingsRowTitle = ""
    /// Shows another page of the settings window, as the sidebar would.
    @Entry var openSettingsPage: @MainActor (SettingsPage) -> Void = { _ in }
    /// Opens the island or the menu bar's panel on a tab.
    @Entry var openPanelTab: @MainActor (PopoverSection) -> Void = { _ in }
    /// Shows a subpage in place of the page; set by the page's scaffold.
    @Entry var openSubpage: @MainActor (Subpage) -> Void = { _ in }
    /// Returns from a subpage to the page it was opened from; set by the page's scaffold.
    @Entry var dismissSubpage: @MainActor () -> Void = {}
}

/// Hairline between rows, lined up with their titles.
struct RowDivider: View {
    var inset: CGFloat = 12

    var body: some View {
        Divider().padding(.leading, inset)
    }
}

/// A compact switch for the right side of a row.
struct RowToggle: View {
    @Binding var isOn: Bool
    @Environment(\.settingsRowTitle) private var title

    var body: some View {
        Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
}

/// A seconds slider with its value beside it. With `debounce`, the bound value is written only after
/// the slider has rested that long, so dragging does not restart sampling at every step; the label
/// follows the thumb immediately either way.
struct IntervalSlider: View {
    @Binding var value: TimeInterval
    let range: ClosedRange<TimeInterval>
    let step: TimeInterval
    /// Cleans up a slider value (clamping, float noise) before it is stored.
    let normalize: (TimeInterval) -> TimeInterval
    var debounce: Duration?

    @State private var draft: TimeInterval?
    @State private var pending: Task<Void, Never>?
    @Environment(\.settingsRowTitle) private var title

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: Binding(get: { draft ?? value }, set: update), in: range, step: step)
                .frame(width: 180)
                .accessibilityLabel(title)
                .accessibilityValue(L("%@ s", SamplingInterval.text(draft ?? value)))
            Text(L("%@ s", SamplingInterval.text(draft ?? value)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .trailing)
        }
        .onDisappear { commitPending() }
    }

    private func update(_ raw: TimeInterval) {
        let cleaned = normalize(raw)
        guard let debounce else {
            value = cleaned
            return
        }
        draft = cleaned
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            value = cleaned
            draft = nil
        }
    }

    /// Leaving the page must not lose a value that was still waiting out the debounce.
    private func commitPending() {
        pending?.cancel()
        if let draft { value = draft }
        draft = nil
    }
}

extension View {
    /// The card surface used by groups and tiles: a raised fill with a hairline edge.
    func settingsCard() -> some View {
        background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08))
        )
    }
}

/// Something the settings list in an order the user can change: a readout, a card.
protocol ArrangedItem: Hashable, RawRepresentable where RawValue == String {
    var symbol: String { get }
    var displayName: String { get }
}

extension MenuBarMetric: ArrangedItem {}
extension RemoteCard: ArrangedItem {}
extension LocalCard: ArrangedItem {}

/// One row per item in the given order. A row is dragged by its handle onto another to take its
/// place; the context menu and the accessibility actions move it one step instead.
struct ArrangedRows<Item: ArrangedItem, Accessory: View>: View {
    let order: [Item]
    let move: (Item, Item) -> Void
    let step: (Item, Int) -> Void
    @ViewBuilder let accessory: (Item) -> Accessory

    var body: some View {
        ForEach(Array(order.enumerated()), id: \.element) { index, metric in
            if index > 0 { RowDivider() }
            SettingsRow(title: metric.displayName) {
                accessory(metric)
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .help(L("Drag to change the order"))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .contain)
            .draggable(metric.rawValue) {
                Text(metric.displayName).padding(.horizontal, 10).padding(.vertical, 6)
            }
            .dropDestination(for: String.self) { items, _ in
                guard let dropped = items.first.flatMap(Item.init(rawValue:)) else { return false }
                withAnimation(.snappy) { move(dropped, metric) }
                return true
            }
            .contextMenu {
                Button(L("Move up")) { withAnimation(.snappy) { step(metric, -1) } }
                    .disabled(index == 0)
                Button(L("Move down")) { withAnimation(.snappy) { step(metric, 1) } }
                    .disabled(index == order.count - 1)
            }
            .accessibilityAction(named: L("Move up")) { step(metric, -1) }
            .accessibilityAction(named: L("Move down")) { step(metric, 1) }
        }
    }
}

extension MenuBarMetric {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "display"
        case .memory: "memorychip"
        case .power: "bolt.fill"
        case .disk: "internaldrive"
        case .network: "arrow.up.arrow.down"
        }
    }
}

extension LocalCard {
    var symbol: String { metric?.symbol ?? "gauge.with.dots.needle.33percent" }
}

extension AppSortKey {
    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .gpu: "display"
        case .power: "bolt.fill"
        case .network: "arrow.up.arrow.down"
        }
    }
}
