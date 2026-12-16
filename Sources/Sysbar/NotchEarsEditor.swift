import SwiftUI
import SysbarCore

extension Preferences {
    /// Whether the item has anything to show: the System item always does, a feature only while it
    /// is turned on, on its own page.
    func isAvailable(_ item: NotchItem) -> Bool {
        switch item {
        case .system: true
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
        case .system: ""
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
        case .system, .stash, .clipboard, .timer: nil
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

/// One ear's items as rows: each with its icon, its name and whether it shows on the closed island.
/// A row is dragged by its handle to a place in this ear or the other; the menu on every row does the
/// same without dragging, and the accessibility actions mirror it.
struct NotchEarRows: View {
    @ObservedObject var preferences: Preferences
    let ear: NotchEar

    private static let dragPrefix = "notchItem:"

    var body: some View {
        let items = preferences.notchEars.items(on: ear)
        Group {
            if items.isEmpty {
                SettingsRow(title: L("Nothing here"), subtitle: L("Drag an item here, or use an item's menu.")) { EmptyView() }
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                if index > 0 { RowDivider() }
                row(item, index: index, count: items.count)
                if item == .agentUsage, preferences.isAvailable(item) { agentUsageRows }
            }
        }
        .contentShape(Rectangle())
        // Dropped anywhere else in the ear, an item goes last.
        .dropDestination(for: String.self) { dropped, _ in
            guard let item = Self.item(in: dropped) else { return false }
            update { $0.moving(item, to: ear) }
            return true
        }
    }

    private func row(_ item: NotchItem, index: Int, count: Int) -> some View {
        let available = preferences.isAvailable(item)
        return SettingsRow(
            symbol: item.symbol, title: item.title, subtitle: available ? item.visibilityNote : item.unavailableReason
        ) {
            Picker(L("Visibility of %@", item.title), selection: visibility(item)) {
                ForEach(item.visibilities, id: \.self) { Text($0.title(for: item)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(!available)
            Menu {
                Button(L("Move up")) { update { $0.shifting(item, by: -1) } }.disabled(index == 0)
                Button(L("Move down")) { update { $0.shifting(item, by: 1) } }.disabled(index == count - 1)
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
        .dropDestination(for: String.self) { dropped, _ in
            guard let moved = Self.item(in: dropped) else { return false }
            update { $0.moving(moved, before: item) }
            return true
        }
        .contextMenu {
            Button(L("Move up")) { update { $0.shifting(item, by: -1) } }.disabled(index == 0)
            Button(L("Move down")) { update { $0.shifting(item, by: 1) } }.disabled(index == count - 1)
            Button(ear.opposite.moveTitle) { update { $0.moving(item, to: ear.opposite) } }
        }
        .accessibilityAction(named: L("Move up")) { update { $0.shifting(item, by: -1) } }
        .accessibilityAction(named: L("Move down")) { update { $0.shifting(item, by: 1) } }
        .accessibilityAction(named: ear.opposite.moveTitle) { update { $0.moving(item, to: ear.opposite) } }
    }

    // MARK: Agent usage

    /// Under the Agent usage row, what its visibility choice needs: the percent a limit runs high from
    /// when the icons show for that. The value is Agent usage's own setting; this is the one place it is
    /// chosen. Which tools get an icon is chosen on the extension's own page.
    @ViewBuilder
    private var agentUsageRows: some View {
        let shown = preferences.notchEars.visibility(of: .agentUsage)
        if shown.usesAlertThreshold(for: .agentUsage) {
            RowDivider()
            SettingsRow(title: L("A limit runs high from")) {
                Picker(L("A limit runs high from"), selection: $preferences.agentUsage.alertPercent) {
                    ForEach(AgentUsageSettings.alertChoices, id: \.self) { Text("\($0)%").tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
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
