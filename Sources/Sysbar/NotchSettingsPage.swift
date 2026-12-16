import AppKit
import SysbarCore
import SwiftUI

/// The page of the place Sysbar lives in, named after it: Menu bar, Notch or Top of screen. It shows
/// the place, lets you change it, and has only the settings of the place in use; the other place's
/// settings are hidden and kept.
struct NotchSettingsPage: View {
    @ObservedObject var preferences: Preferences

    private var place: SysbarPlace { SysbarPlace.of(preferences.sysbarPlacement) }

    var body: some View {
        SettingsPageScaffold(
            symbol: place.symbol, title: place.title, subtitle: place.subtitle,
            animating: AnyHashable(preferences.sysbarPlacement), accessory: { EmptyView() }
        ) {
            SettingsGroup {
                if preferences.sysbarPlacement == .notch {
                    NotchPreview(preferences: preferences)
                } else {
                    MenuBarPreview(preferences: preferences)
                }
            }

            SettingsGroup(footer: placeFooter) {
                SettingsRow(title: L("Show Sysbar in")) {
                    Picker(L("Show Sysbar in"), selection: $preferences.sysbarPlacement) {
                        Text(L("Menu bar")).tag(SysbarPlacement.menuBar)
                        Text(SysbarPlace.hasNotch ? L("Notch") : L("Top of screen")).tag(SysbarPlacement.notch)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }

            if preferences.sysbarPlacement == .notch {
                notchGroups
            } else {
                ReadoutStyleGroup(preferences: preferences)
                SettingsGroup(title: L("Popups"), footer: L("The Command Bar, the Switcher and the other windows Sysbar opens at the top of the screen.")) {
                    SettingsRow(title: L("Background")) {
                        segmented(L("Background"), $preferences.notchBackground) { $0.title }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var notchGroups: some View {
        SettingsGroup(title: L("Beside the notch")) {
            earRow(.left, footer: L("Drag a row to put it in another place or on the other side, or use its menu. An item that shows only when open is not on the closed island; it appears in its place when the island opens."))
            RowDivider()
            earRow(.right, footer: L("Most tabs are always on the open island, as they are the way to their page. The others can be left off it and still work from their shortcut or their page. A feature that is turned off shows nowhere."))
        }

        ReadoutStyleGroup(preferences: preferences, showsCount: true)

        SettingsGroup(
            title: L("Behavior"),
            footer: L("A click always opens the island. In full screen, the island hides until the pointer reaches it.")
        ) {
            SettingsRow(title: L("When the pointer rests on it")) {
                menu(L("When the pointer rests on it"), $preferences.notchOpening) { $0.title }
            }
            RowDivider()
            SettingsRow(title: L("Show the island")) {
                segmented(L("Show the island"), $preferences.notchVisibility) { $0.title }
            }
        }

        SettingsGroup(
            title: L("Look"),
            footer: L("Monochrome draws the readouts and icons in one colour; the heat warning keeps its own. On a display without a notch, large is limited to what fits the menu bar's height.")
        ) {
            SettingsRow(title: L("Background"), subtitle: L("Black merges with the notch; automatic uses glass on a display without one.")) {
                segmented(L("Background"), $preferences.notchBackground) { $0.title }
            }
            RowDivider()
            SettingsRow(title: L("Icon colors")) {
                segmented(L("Icon colors"), $preferences.notchIconStyle) { $0.title }
            }
            RowDivider()
            SettingsRow(title: L("Icon size")) {
                segmented(L("Icon size"), $preferences.notchIconSize) { $0.title }
            }
        }

        SettingsGroup(
            title: L("Displays"),
            footer: L("A display without a notch gets a capsule at the top centre. With all displays, each has its own island, and opening one leaves the others closed.")
        ) {
            SettingsRow(title: L("Show on")) {
                menu(L("Show on"), $preferences.notchDisplays) { $0.title }
            }
        }
    }

    /// One ear: how many items it holds and which, opening the editor for it.
    private func earRow(_ ear: NotchEar, footer: String) -> some View {
        let items = preferences.notchEars.items(on: ear)
        return SubpageRow(
            title: ear.title,
            subtitle: items.isEmpty ? nil : items.map(\.title).joined(separator: ", "),
            value: "\(items.count)"
        ) {
            SettingsGroup(footer: footer) { NotchEarRows(preferences: preferences, ear: ear) }
        }
    }

    private var placeFooter: String {
        if preferences.sysbarPlacement == .menuBar {
            return L("Sysbar shows its readouts in the menu bar and opens a panel from them.")
        }
        return SysbarPlace.hasNotch
            ? L("Around the notch, the readouts sit either side of it and the panel opens when the pointer rests there. Sysbar then leaves the menu bar. On a display without a notch it shows as a small capsule at the top.")
            : L("At the top of the screen, Sysbar is a small capsule in the middle of the menu bar that opens when the pointer rests on it. Sysbar then leaves the menu bar.")
    }

    private func menu<Value: Hashable & CaseIterable>(
        _ title: String, _ selection: Binding<Value>, label: @escaping (Value) -> String
    ) -> some View where Value.AllCases: RandomAccessCollection {
        Picker(title, selection: selection) {
            ForEach(Array(Value.allCases), id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    private func segmented<Value: Hashable & CaseIterable>(
        _ title: String, _ selection: Binding<Value>, label: @escaping (Value) -> String
    ) -> some View where Value.AllCases: RandomAccessCollection {
        Picker(title, selection: selection) {
            ForEach(Array(Value.allCases), id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .fixedSize()
    }
}

extension NotchDisplayChoice {
    var title: String {
        switch self {
        case .builtIn: L("Built-in display only")
        case .all: L("All displays")
        case .active: L("Display with the active menu bar")
        }
    }
}

extension NotchBackground {
    var title: String {
        switch self {
        case .automatic: L("Automatic")
        case .black: L("Black")
        case .glass: L("Glass")
        }
    }
}

extension NotchIconStyle {
    var title: String {
        switch self {
        case .colored: L("Colored")
        case .monochrome: L("Monochrome")
        }
    }
}

extension NotchIconSize {
    var title: String {
        switch self {
        case .small: L("Small")
        case .medium: L("Medium")
        case .large: L("Large")
        }
    }
}

extension NotchIslandVisibility {
    var title: String {
        switch self {
        case .always: L("Always")
        case .pointer: L("Only when the pointer is on it")
        }
    }
}

extension NotchOpening {
    var title: String {
        switch self {
        case .hover: L("Open the panel")
        case .preview: L("Show a preview")
        case .click: L("Nothing")
        }
    }
}
