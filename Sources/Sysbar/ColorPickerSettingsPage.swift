import AppKit
import SwiftUI
import SysbarCore

/// A small rounded color swatch, with a border so light colors show on a light page.
struct ColorSwatch: View {
    let color: ColorValue
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(color.swiftUIColor)
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.18))
            )
            .accessibilityHidden(true)
    }
}

/// Color picker: its shortcut, the format copied colors use, a menu bar button, and the history,
/// groups and color names.
struct ColorPickerSettingsPage: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        ExtensionPageScaffold(feature: .colorPicker, preferences: preferences) {
            SettingsGroup(footer: L("The system color sampler needs no screen recording permission. Picked colors stay on this Mac.")) {
                SettingsRow(title: L("Shortcut"), subtitle: L("Press it to pick a color from the screen. Without one, use the Command Bar.")) {
                    ShortcutRecorder(shortcut: $preferences.colorPickerShortcut)
                }
                RowDivider()
                SettingsRow(title: L("Format"), subtitle: L("Picked and copied colors use this format.")) {
                    Picker(L("Format"), selection: $preferences.colorPickerFormat) {
                        ForEach(ColorFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                RowDivider()
                SettingsRow(title: L("Menu bar button"), subtitle: L("Adds an eyedropper to the menu bar that starts the sampler.")) {
                    RowToggle(isOn: $preferences.colorPickerMenuBar)
                }
            }
            SettingsGroup(title: L("History")) {
                SubpageRow(
                    title: L("Colors and favorites"),
                    value: "\(preferences.colorPickerHistory.entries.count)",
                    description: L("Click a color to copy it in the chosen format. Use a row's menu to favorite it, move it to a group or remove it.")
                ) {
                    ColorHistorySettingsList(preferences: preferences)
                }
                RowDivider()
                SubpageRow(
                    title: L("Groups"),
                    value: "\(preferences.colorPickerHistory.groups.count)",
                    description: L("Group colors in your history to find them again.")
                ) {
                    ColorGroupsSettingsList(preferences: preferences)
                }
                RowDivider()
                SubpageRow(
                    title: L("Color names"),
                    value: "\(ColorNames.all.count)",
                    description: L("Common color names. Click one to copy it in the chosen format.")
                ) {
                    ColorNamesSettingsList(preferences: preferences)
                }
            }
        }
    }
}

private struct ColorHistorySettingsList: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        if preferences.colorPickerHistory.entries.isEmpty {
            SettingsGroup {
                SettingsRow(title: L("No colors yet"), subtitle: L("Pick a color from the screen, or type one above.")) {
                    EmptyView()
                }
            }
        } else {
            ForEach(preferences.colorPickerHistory.displaySections) { section in
                SettingsGroup(title: section.title) {
                    ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { RowDivider() }
                        ColorHistorySettingsRow(preferences: preferences, entry: entry)
                    }
                }
            }
        }
    }
}

private struct ColorHistorySettingsRow: View {
    @ObservedObject var preferences: Preferences
    let entry: ColorHistoryEntry
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: copy) {
                HStack(spacing: 10) {
                    ColorSwatch(color: entry.color, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.color.hexString).font(.system(size: 13, design: .monospaced))
                        if let name = ColorNames.nearest(to: entry.color)?.name {
                            Text(name).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 12)
                    Text(entry.color.formatted(as: preferences.colorPickerFormat))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if copied {
                        Image(systemName: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(entry.color.hexString), \(entry.color.formatted(as: preferences.colorPickerFormat))")
            .accessibilityHint(L("Copies the color"))
            Menu {
                Button(entry.isFavourite ? L("Remove from Favorites") : L("Add to Favorites")) {
                    preferences.colorPickerHistory.toggleFavourite(entry.id)
                }
                Menu(L("Move to Group")) {
                    Button(L("No group")) { preferences.colorPickerHistory.setGroup(nil, for: entry.id) }
                    if !preferences.colorPickerHistory.groups.isEmpty { Divider() }
                    ForEach(preferences.colorPickerHistory.groups) { group in
                        Button(group.name) { preferences.colorPickerHistory.setGroup(group.id, for: entry.id) }
                    }
                }
                Divider()
                Button(L("Remove"), role: .destructive) {
                    preferences.colorPickerHistory.remove(entry.id)
                }
            } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L("More"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(entry.color.formatted(as: preferences.colorPickerFormat), forType: .string)
        announce(L("Copied"))
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

private struct ColorGroupsSettingsList: View {
    @ObservedObject var preferences: Preferences
    @State private var name = ""

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        SettingsGroup {
            HStack(spacing: 8) {
                TextField(L("Group name"), text: $name)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button(L("Add"), action: add)
                    .disabled(trimmed.isEmpty)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        if preferences.colorPickerHistory.groups.isEmpty {
            SettingsGroup {
                SettingsRow(title: L("No groups yet")) { EmptyView() }
            }
        } else {
            SettingsGroup {
                ForEach(Array(preferences.colorPickerHistory.groups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 { RowDivider() }
                    SettingsRow(title: group.name, subtitle: countText(group.id)) {
                        Button(L("Remove")) { preferences.colorPickerHistory.removeGroup(group.id) }
                    }
                }
            }
        }
    }

    private func add() {
        let added = preferences.colorPickerHistory.addGroup(name)
        if added != nil { name = "" }
    }

    private func countText(_ id: UUID) -> String {
        let count = preferences.colorPickerHistory.entries.filter { $0.groupID == id }.count
        return L("%@ items", "\(count)")
    }
}

private struct ColorNamesSettingsList: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsGroup {
            ForEach(Array(ColorNames.all.enumerated()), id: \.element.id) { index, named in
                if index > 0 { RowDivider() }
                ColorNameSettingsRow(preferences: preferences, named: named)
            }
        }
    }
}

private struct ColorNameSettingsRow: View {
    @ObservedObject var preferences: Preferences
    let named: ColorNamed
    @State private var copied = false

    var body: some View {
        Button(action: copy) {
            HStack(spacing: 10) {
                ColorSwatch(color: named.color, size: 22)
                Text(named.name)
                Spacer(minLength: 12)
                Text(named.color.formatted(as: preferences.colorPickerFormat))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if copied {
                    Image(systemName: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(.green)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(named.name), \(named.color.formatted(as: preferences.colorPickerFormat))")
        .accessibilityHint(L("Copies the color"))
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(named.color.formatted(as: preferences.colorPickerFormat), forType: .string)
        announce(L("Copied"))
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}
