import SwiftUI
import SysbarCore

extension Preferences {
    /// Whether the item has anything to show: a feature only while it is turned on, on its own page,
    /// and the Monitoring item only while monitoring is on.
    func isAvailable(_ item: NotchItem) -> Bool {
        switch item {
        case .system: monitoringEnabled
        case .stash: shelfEnabled
        case .clipboard: clipboardHistoryEnabled
        case .timer: timerEnabled
        case .temperature: showsFanButton
        case .keepAwake: showsKeepAwakeButton
        case .dictation: dictationEnabled
        case .meetings: meetingsEnabled
        case .switcher: switcherEnabled
        case .commandBar: commandBarEnabled
        case .arrange: arrangeEnabled
        case .agentUsage: agentUsageEnabled
        case .keyboardLight: keyboardLightEnabled && KeyboardLightController.isAvailableHere
        case .extensions: ExtensionManager.shared.hasSurface
        }
    }

    /// Every item that is available, for the preview and the ears.
    var availableNotchItems: Set<NotchItem> { Set(NotchItem.allCases.filter(isAvailable)) }
}

extension NotchItem {
    /// Why the item is not offered, as a sentence for its row.
    var unavailableReason: String {
        switch self {
        case .system: L("Monitoring is off")
        case .stash: L("Stash is off")
        case .clipboard: L("Clipboard history is off")
        case .timer: L("Timers are off")
        case .temperature: L("Temperature and fans is off")
        case .keepAwake: L("Keep awake is off")
        case .dictation: L("Dictation is off")
        case .meetings: L("Meetings is off")
        case .switcher: L("Switcher is off")
        case .commandBar: L("Command Bar is off")
        case .arrange: L("Arrange is off")
        case .agentUsage: L("Agent usage is off")
        case .keyboardLight: L("Keyboard light is off")
        case .extensions: L("No extension shows anything here yet")
        }
    }

    /// What the item's visibility choices mean for it, under its name.
    var visibilityNote: String? {
        switch self {
        case .system, .clipboard: nil
        case .timer: L("Shows while a timer runs")
        case .stash: L("Shows while the stash holds something")
        case .temperature: L("Shows while the Mac is hot or the fans are set by hand")
        case .keepAwake: L("Shows while the Mac is kept awake")
        case .dictation: L("Shows while you dictate")
        case .meetings: L("Shows while a call is recorded or written down")
        case .switcher: L("Opens the switcher")
        case .commandBar: L("Opens the Command Bar")
        case .arrange: L("Arranges the front window")
        case .agentUsage: L("An icon for each coding tool, with a ring for its most used limit")
        case .keyboardLight: L("Shows while the keyboard light is on")
        case .extensions: L("Where your extensions sit; each one's page in Settings says when it shows")
        }
    }
}

extension NotchEar {
    var title: String { self == .left ? L("Left of the notch") : L("Right of the notch") }
    /// The command that sends an item here.
    var moveTitle: String { self == .left ? L("Move to the left of the notch") : L("Move to the right of the notch") }
}

extension NotchVisibility {
    var title: String {
        switch self {
        case .always: L("Always")
        case .activeOrOpen: L("While on, and when open")
        case .whileActive: L("While on")
        case .whenOpen: L("Only when open")
        case .hidden: L("Never")
        }
    }
}

/// Both ears side by side, each a short scrolling list a row can be dragged out of and into the other.
/// An item set to Never is not listed; the + menu puts it back.
struct NotchEarColumns: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 12) {
                ForEach([NotchEar.left, .right], id: \.self) { ear in
                    VStack(alignment: .leading, spacing: 6) {
                        header(ear)
                        NotchEarRows(preferences: preferences, ear: ear)
                            .frame(height: NotchEarRows.listHeight)
                            .settingsCard()
                    }
                }
            }
            Text(L("Drag a row to reorder it or move it to the other side."))
                .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    private func header(_ ear: NotchEar) -> some View {
        let hidden = preferences.notchEars.items(on: ear).filter { preferences.notchEars.visibility(of: $0) == .hidden }
        return HStack {
            Text(ear.title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !hidden.isEmpty {
                Menu {
                    ForEach(hidden, id: \.self) { item in
                        Button(item.title) {
                            withAnimation(.snappy) {
                                preferences.notchEars = preferences.notchEars.setting(item, to: item.shownVisibility)
                            }
                        }
                    }
                } label: {
                    Image(systemName: "plus.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(L("Add"))
                .accessibilityLabel(L("Add"))
            }
        }
        .padding(.horizontal, 4)
    }
}

/// One ear's items as rows: each with its name and when it shows on the closed island. A row is
/// dragged by its handle to a place in this ear or the other; the menu on every row sets its
/// visibility and does the same without dragging, and the accessibility actions mirror it.
struct NotchEarRows: View {
    @ObservedObject var preferences: Preferences
    let ear: NotchEar

    private static let dragPrefix = "notchItem:"
    /// Four rows with their subtitles; more scroll.
    static let listHeight: CGFloat = 196

    /// The row a drag is over, which the dropped item will go in front of; `endTargeted` is the drop area
    /// below the last row.
    @State private var targeted: NotchItem?
    @State private var endTargeted = false

    var body: some View {
        // An item set to Never is left out; the + menu above the list brings it back.
        let items = preferences.notchEars.items(on: ear).filter { preferences.notchEars.visibility(of: $0) != .hidden }
        ScrollView {
            VStack(spacing: 0) {
                if items.isEmpty {
                    SettingsRow(title: L("Nothing here")) { EmptyView() }
                        .foregroundStyle(.secondary)
                }
                ForEach(Array(items.enumerated()), id: \.element) { index, item in
                    if index > 0 { RowDivider() }
                    row(item, index: index, items: items)
                }
                // Dropped here, an item goes last.
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 24)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) { if endTargeted { DropLine() } }
                    .dropDestination(for: String.self) { dropped, _ in
                        guard let item = Self.item(in: dropped) else { return false }
                        update { $0.moving(item, to: ear) }
                        return true
                    } isTargeted: { endTargeted = $0 }
            }
        }
        .scrollIndicators(.automatic)
    }

    private func row(_ item: NotchItem, index: Int, items: [NotchItem]) -> some View {
        let count = items.count
        let available = preferences.isAvailable(item)
        let shown = preferences.notchEars.visibility(of: item)
        return SettingsRow(title: item.title, subtitle: available ? shown.title(for: item) : item.unavailableReason
        ) {
            Menu {
                Picker(L("Visibility of %@", item.title), selection: visibility(item)) {
                    ForEach(item.visibilities, id: \.self) { Text($0.title(for: item)).tag($0) }
                }
                .pickerStyle(.inline)
                .disabled(!available)
                Divider()
                Button(L("Move up")) { if index > 0 { update { $0.moving(item, before: items[index - 1]) } } }.disabled(index == 0)
                Button(L("Move down")) { if index < count - 1 { update { $0.moving(items[index + 1], before: item) } } }.disabled(index == count - 1)
                Button(ear.opposite.moveTitle) { update { $0.moving(item, to: ear.opposite) } }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(L("Arrange %@", item.title))
            .accessibilityLabel(L("Arrange %@", item.title))
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .help(L("Drag to change the order"))
                .accessibilityHidden(true)
        }
        .opacity(available ? 1 : 0.55)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .draggable(Self.dragPrefix + item.rawValue) {
            Text(item.title).padding(.horizontal, 10).padding(.vertical, 6)
        }
        .overlay(alignment: .top) { if targeted == item { DropLine() } }
        .dropDestination(for: String.self) { dropped, _ in
            guard let moved = Self.item(in: dropped) else { return false }
            update { $0.moving(moved, before: item) }
            return true
        } isTargeted: { inside in
            if inside { targeted = item } else if targeted == item { targeted = nil }
        }
        .contextMenu {
            Button(L("Move up")) { if index > 0 { update { $0.moving(item, before: items[index - 1]) } } }.disabled(index == 0)
            Button(L("Move down")) { if index < count - 1 { update { $0.moving(items[index + 1], before: item) } } }.disabled(index == count - 1)
            Button(ear.opposite.moveTitle) { update { $0.moving(item, to: ear.opposite) } }
        }
        .accessibilityAction(named: L("Move up")) { if index > 0 { update { $0.moving(item, before: items[index - 1]) } } }
        .accessibilityAction(named: L("Move down")) { if index < count - 1 { update { $0.moving(items[index + 1], before: item) } } }
        .accessibilityAction(named: ear.opposite.moveTitle) { update { $0.moving(item, to: ear.opposite) } }
    }

    private func visibility(_ item: NotchItem) -> Binding<NotchVisibility> {
        Binding(
            get: { preferences.notchEars.visibility(of: item) },
            set: { new in update { $0.setting(item, to: new) } }
        )
    }

    private func update(_ change: (NotchEarLayout) -> NotchEarLayout) {
        withAnimation(.snappy) { preferences.notchEars = change(preferences.notchEars) }
    }

    private static func item(in dropped: [String]) -> NotchItem? {
        dropped.first.flatMap { $0.hasPrefix(dragPrefix) ? String($0.dropFirst(dragPrefix.count)) : nil }
            .flatMap(NotchItem.init(rawValue:))
    }
}

/// The blue line that shows where a dragged row will land.
private struct DropLine: View {
    var body: some View {
        Capsule().fill(Color.accentColor).frame(height: 3).padding(.horizontal, 8).offset(y: -1.5)
            .allowsHitTesting(false)
    }
}
