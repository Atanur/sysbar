import AppKit
import SwiftUI
import SysbarCore
import UniformTypeIdentifiers

/// Which extensions a profile leaves on: a menu of every extension with a check, and a shortcut to
/// take whatever is on now.
struct ProfileExtensionSetControl: View {
    @ObservedObject var preferences: Preferences
    let features: Set<FeatureID>
    let onChange: (Set<FeatureID>) -> Void

    var body: some View {
        Menu {
            ForEach(Self.sortedFeatures, id: \.self) { feature in
                Toggle(feature.title, isOn: Binding(
                    get: { features.contains(feature) },
                    set: { isOn in
                        var next = features
                        if isOn { next.insert(feature) } else { next.remove(feature) }
                        onChange(next)
                    }
                ))
            }
            Divider()
            Button(L("Use current settings")) { onChange(preferences.enabledSwitchableFeatures()) }
        } label: {
            Text(L("%@ on", "\(features.count)"))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(L("Extensions that are on"))
        .accessibilityValue(features.map(\.title).sorted().joined(separator: ", "))
    }

    private static var sortedFeatures: [FeatureID] {
        Preferences.profileSwitchableFeatures.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }
    }
}

/// The notch and menu bar section of a profile: one line per setting, each either left as it is or
/// set to a choice, and a button that takes how Sysbar looks now.
struct ProfileAppearanceEditor: View {
    @ObservedObject var preferences: Preferences
    let appearance: ProfileAppearance
    let onChange: (ProfileAppearance) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(title: L("Notch and menu bar")) {
                HStack(spacing: 8) {
                    Button(L("Use current settings")) { onChange(ProfileAppearance.current(of: preferences)) }
                        .controlSize(.small)
                    Button(action: onRemove) { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help(L("Remove %@", L("Notch and menu bar")))
                        .accessibilityLabel(L("Remove %@", L("Notch and menu bar")))
                }
            }
            choice(L("Sysbar lives in"), \.placement, SysbarPlacement.allCases.map { ($0.rawValue, $0.profileTitle) })
            choice(L("Island on"), \.notchDisplays, NotchDisplayChoice.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Island shows"), \.notchVisibility, NotchIslandVisibility.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Hovering the island"), \.notchOpening, NotchOpening.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Island background"), \.notchBackground, NotchBackground.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Icons"), \.notchIconStyle, NotchIconStyle.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Icon size"), \.notchIconSize, NotchIconSize.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Menu bar readouts"), \.menuBarStyle, MenuBarStyle.allCases.map { ($0.rawValue, $0.title) })
            choice(L("Apps list"), \.asText, [("true", L("Shown")), ("false", L("Hidden"))])
        }
    }

    /// One setting: "Leave as is", or one of its choices.
    private func choice(
        _ title: String, _ keyPath: WritableKeyPath<ProfileAppearance, String?>, _ choices: [(String, String)]
    ) -> some View {
        VStack(spacing: 0) {
            RowDivider(inset: 12)
            SettingsRow(title: title) {
                Picker(title, selection: Binding(
                    get: { appearance[keyPath: keyPath] ?? "" },
                    set: { value in
                        var next = appearance
                        next[keyPath: keyPath] = value.isEmpty ? nil : value
                        onChange(next)
                    }
                )) {
                    Text(L("Leave as is")).tag("")
                    ForEach(choices, id: \.0) { Text($0.1).tag($0.0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
            }
        }
    }
}

private extension SysbarPlacement {
    var profileTitle: String {
        switch self {
        case .menuBar: L("Menu bar")
        case .notch: L("Notch")
        }
    }
}

private extension ProfileAppearance {
    /// `showsApps` as the text the choice rows use.
    var asText: String? {
        get { showsApps.map { $0 ? "true" : "false" } }
        set { showsApps = newValue.map { $0 == "true" } }
    }
}

/// Reading and writing profile files, with the panels and the messages around them.
@MainActor
enum ProfileFiles {
    private static let fileType = UTType(filenameExtension: "sysbarprofiles") ?? .json

    /// Writes the profiles to a file the user names.
    static func export(_ profiles: [Profile], suggestedName: String) {
        guard !profiles.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [fileType, .json]
        panel.nameFieldStringValue = "\(suggestedName).sysbarprofiles"
        panel.message = L("Export profiles")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ProfileExchange.export(profiles).write(to: url, options: .atomic)
        } catch {
            show(L("Could not export the profiles"), error.localizedDescription)
        }
    }

    /// Reads profiles from a file the user chooses, returning them off and with their shortcuts removed.
    static func choose() -> [Profile]? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [fileType, .json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = L("Import profiles")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let imported = try ProfileExchange.importProfiles(from: Data(contentsOf: url))
            if imported.skippedShortcuts > 0 || imported.skippedItems > 0 {
                var lines: [String] = []
                if imported.skippedShortcuts > 0 {
                    lines.append(L("%@ shortcut or script actions were left out: a file cannot run anything on this Mac.", "\(imported.skippedShortcuts)"))
                }
                if imported.skippedItems > 0 {
                    lines.append(L("%@ triggers or actions were left out because this version does not know them.", "\(imported.skippedItems)"))
                }
                show(L("Imported with changes"), lines.joined(separator: "\n"))
            }
            return imported.profiles
        } catch ProfileExchange.ImportError.newerVersion {
            show(L("Could not import the profiles"), L("The file is from a newer version of Sysbar."))
        } catch {
            show(L("Could not import the profiles"), L("This is not a Sysbar profiles file."))
        }
        return nil
    }

    private static func show(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
    }
}
