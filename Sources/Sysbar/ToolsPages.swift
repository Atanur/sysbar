import SysbarCore
import SwiftUI

/// Temperature and fans: when to warn about heat, the unit, and the helper that sets fan speeds.
/// The fan mode and speeds are set in the Fans tab.
struct FansPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var helper: HelperConnection

    var body: some View {
        ExtensionPageScaffold(feature: .fans, preferences: preferences, animating: AnyHashable(helper.state)) {
            HelperNotice(helper: helper, texts: HelperNotice.Texts(
                needsApproval: L("Allow Sysbar in System Settings → General → Login Items to control the fans."),
                notInstalled: L("Fan control needs a small helper, set up once with your administrator approval."),
                unavailable: L("Fan control needs a signed copy of Sysbar.")
            ))
        } content: {
            SettingsGroup(
                footer: preferences.sysbarPlacement == .menuBar
                    ? L("The menu bar flags heat that is out of the ordinary, and the panel of the fan button opens on it. Early warns sooner and Late later; macOS slowing the Mac down counts at any setting except Off.")
                    : L("The island flags heat that is out of the ordinary, and the panel of the fan button opens on it. Early warns sooner and Late later; macOS slowing the Mac down counts at any setting except Off.")
            ) {
                SettingsRow(title: L("Warn about heat")) {
                    Picker(L("Warn about heat"), selection: $preferences.heatWarning) {
                        Text(L("Off")).tag(HeatWarning.off)
                        Text(L("Early")).tag(HeatWarning.early)
                        Text(L("Default")).tag(HeatWarning.standard)
                        Text(L("Late")).tag(HeatWarning.late)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                RowDivider()
                SettingsRow(title: L("Temperature")) {
                    Picker(L("Temperature"), selection: $preferences.temperatureUnit) {
                        Text(L("Celsius")).tag(TemperatureUnit.celsius)
                        Text(L("Fahrenheit")).tag(TemperatureUnit.fahrenheit)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }

            HelperSetupGroup(helper: helper)
        }
    }
}

/// Keep awake: when it gives up on a low battery, how soon the mouse moves, and on a laptop the
/// helper that keeps it awake with the lid closed. Starting, stopping and the mouse switch are in the tab.
struct KeepAwakePage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var keepAwake: KeepAwakeController
    @ObservedObject var helper: HelperConnection
    @Environment(\.openPanelTab) private var openPanelTab

    private var helperMissing: Bool { KeepAwakeController.hasLid && helper.isNeeded && helper.state != .ready }
    private var mouseAccessMissing: Bool { keepAwake.movesMouse && !keepAwake.hasMouseAccess }

    var body: some View {
        ExtensionPageScaffold(
            feature: .keepAwake, preferences: preferences,
            animating: AnyHashable([helperMissing, mouseAccessMissing])
        ) {
            if helperMissing {
                HelperNotice(helper: helper, texts: HelperNotice.Texts(
                    needsApproval: L("Allow Sysbar's helper in System Settings → General → Login Items to keep the Mac awake."),
                    notInstalled: L("Keeping the Mac awake needs a small helper, set up once with your administrator approval."),
                    unavailable: L("Keeping the Mac awake needs a signed copy of Sysbar.")
                ))
            } else if mouseAccessMissing {
                SettingsNotice(message: L("Moving the mouse needs Sysbar to be allowed in System Settings → Privacy & Security → Accessibility.")) {
                    Button(L("Open System Settings")) { keepAwake.openMouseAccessSettings() }
                }
            }
        } content: {
            SettingsGroup(
                footer: L("On battery power, keeping awake always ends when the battery runs low, so a closed lid in a bag cannot drain it.")
            ) {
                SettingsRow(title: L("End on low battery")) {
                    Picker(L("End on low battery"), selection: $preferences.keepAwakeLowBattery) {
                        ForEach(KeepAwakePolicy.lowBatteryChoices, id: \.self) {
                            Text(L("At %@ or less", Format.percent(Double($0) / 100))).tag($0)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }

            SettingsGroup(
                title: L("Mouse"),
                footer: L("While you are away, the cursor moves a little, so apps see you as active.")
            ) {
                SettingsRow(title: L("Move the mouse when idle"), subtitle: L("Chosen in the %@ tab", PopoverSection.keepAwake.title)) {
                    Text(keepAwake.movesMouse ? L("On") : L("Off")).foregroundStyle(.secondary)
                    Button(L("Open tab")) { openPanelTab(.keepAwake) }
                }
                RowDivider()
                SettingsRow(title: L("Wait before moving")) {
                    Picker(L("Wait before moving"), selection: $preferences.keepAwakeMouseIdle) {
                        ForEach(MouseWander.idleChoices, id: \.self) { Text(Self.idleTitle($0)).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }

            if KeepAwakeController.hasLid { HelperSetupGroup(helper: helper) }
        }
        .onAppear { keepAwake.refreshMouseAccess() }
    }

    private static func idleTitle(_ seconds: Double) -> String {
        switch seconds {
        case 30: L("30 seconds")
        case 60: L("1 minute")
        case 120: L("2 minutes")
        default: L("5 minutes")
        }
    }
}

/// The stash: its shortcuts, how files are dragged into it, and where it is kept. The stashes
/// themselves are in the tab.
struct ShelfPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var shelf: ShelfController

    private var isNotch: Bool { preferences.sysbarPlacement == .notch }

    var body: some View {
        ExtensionPageScaffold(
            feature: .stash, preferences: preferences,
            animating: AnyHashable([preferences.shelfShake, preferences.shelfModifierEnabled, isNotch])
        ) {
            SettingsGroup(
                footer: L("The shortcut adds to this stash; files dropped on a stash always go to that one. Deleting never touches the files themselves.")
            ) {
                shortcutRow(L("New Stash"), key: "new")
                RowDivider()
                shortcutRow(L("Add Clipboard to Stash"), key: "clipboard")
                RowDivider()
                SettingsRow(title: L("Add Clipboard to Stash goes to")) {
                    Picker(L("Add Clipboard to Stash goes to"), selection: defaultStash) {
                        Text(L("Last used stash")).tag("")
                        ForEach(shelf.stashes) { Text($0.displayName).tag($0.id.uuidString) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                RowDivider()
                SettingsRow(title: L("When a stash is deleted")) {
                    Picker(L("When a stash is deleted"), selection: $preferences.shelfDeleteMovesItems) {
                        Text(L("Move its items to Main")).tag(true)
                        Text(L("Delete its items too")).tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }

            SettingsGroup(title: L("While dragging files")) {
                SettingsRow(title: L("Activate with shake gesture"), subtitle: L("Shake the cursor while dragging to choose a stash.")) {
                    RowToggle(isOn: $preferences.shelfShake)
                }
                if preferences.shelfShake {
                    RowDivider()
                    SettingsRow(title: L("Sensitivity")) {
                        choice(L("Sensitivity"), $preferences.shelfSensitivity) { $0.title }
                    }
                }
                RowDivider()
                SettingsRow(title: L("Activate with modifier key"), subtitle: L("Hold a modifier key while dragging.")) {
                    RowToggle(isOn: $preferences.shelfModifierEnabled)
                }
                if preferences.shelfModifierEnabled {
                    RowDivider()
                    SettingsRow(title: L("Modifier key")) {
                        choice(L("Modifier key"), $preferences.shelfModifier) { $0.title }
                    }
                }
                if isNotch {
                    RowDivider()
                    SettingsRow(title: L("Drop to notch"), subtitle: L("Drag files to the notch, then drop them on a stash.")) {
                        RowToggle(isOn: $preferences.shelfNotchEnabled)
                    }
                }
                RowDivider()
                SubpageRow(
                    title: L("Ignored applications"),
                    value: preferences.shelfIgnoredApps.isEmpty ? L("None") : "\(preferences.shelfIgnoredApps.count)",
                    description: L("Dragging files from these apps does not bring up a stash.")
                ) {
                    IgnoredAppsList(apps: $preferences.shelfIgnoredApps)
                }
            }

            SettingsGroup(
                title: L("Storage"),
                footer: L("Moving the folder moves the stashes with it. It is kept in a folder only your account can read.")
            ) {
                StorageLocationRow(
                    noun: L("the stashes"), directory: shelf.directory,
                    isDefault: preferences.shelfLocation.isEmpty,
                    isAvailable: FileManager.default.fileExists(atPath: shelf.directory.deletingLastPathComponent().path),
                    onChoose: chooseFolder, onReset: { change(to: StorageLocation.defaultParent) }
                )
            }
        }
    }

    private func shortcutRow(_ title: String, key: String) -> some View {
        SettingsRow(title: title) {
            ShortcutRecorder(shortcut: Binding(
                get: { preferences.shelfShortcuts[key] },
                set: { preferences.shelfShortcuts[key] = $0 }
            ))
        }
    }

    /// The stash id the shortcut uses, or empty for the last used; a stash that is gone shows as the last used.
    private var defaultStash: Binding<String> {
        Binding(
            get: {
                let stored = preferences.shelfDefaultStash
                return shelf.stashes.contains { $0.id.uuidString == stored } ? stored : ""
            },
            set: { preferences.shelfDefaultStash = $0 }
        )
    }

    private func chooseFolder() {
        guard let folder = StorageDialogs.chooseFolder(
            startingAt: StorageLocation.parent(stored: preferences.shelfLocation),
            message: L("Choose where to keep the stashes. They get a folder of their own there.")
        ) else { return }
        change(to: folder)
    }

    private func change(to parent: URL) {
        guard ShelfStashStore.directory(parentStored: StorageLocation.storedValue(for: parent)) != shelf.directory else { return }
        guard let useExisting = StorageDialogs.stashRelocation(destinationHasStashes: ShelfController.holdsStashes(below: parent)) else { return }
        if let failure = shelf.relocate(toParent: parent, useExisting: useExisting) { StorageDialogs.showFailure(failure) }
    }

    private func choice<Value: Hashable & CaseIterable>(
        _ title: String, _ selection: Binding<Value>, label: @escaping (Value) -> String
    ) -> some View where Value.AllCases: RandomAccessCollection {
        Picker(title, selection: selection) {
            ForEach(Array(Value.allCases), id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }
}

/// The notice of a page whose tool needs Sysbar's helper: shown only while it is not set up, with
/// the button that sets it up.
struct HelperNotice: View {
    struct Texts {
        let needsApproval: String
        let notInstalled: String
        let unavailable: String
    }

    @ObservedObject var helper: HelperConnection
    let texts: Texts

    var body: some View {
        if helper.isNeeded {
            switch helper.state {
            case .ready: EmptyView()
            case .needsApproval:
                SettingsNotice(message: helper.setupError ?? texts.needsApproval) {
                    Button(L("Open System Settings")) { helper.openApprovalSettings() }
                }
            case .notInstalled:
                SettingsNotice(message: helper.setupError ?? texts.notInstalled) {
                    Button(L("Set up…")) { helper.install() }
                }
            case .unavailable:
                SettingsNotice(message: texts.unavailable) { EmptyView() }
            }
        }
    }
}

/// Once Sysbar's helper is set up: setting it up again if it stopped answering, or removing it.
struct HelperSetupGroup: View {
    @ObservedObject var helper: HelperConnection

    var body: some View {
        if helper.isNeeded, helper.state == .ready {
            SettingsGroup(
                title: L("Setup"),
                footer: helper.setupError ?? L("The helper runs only while Sysbar uses it and can only set fan speeds and keep the Mac awake with the lid closed. Both end when Sysbar quits or crashes.")
            ) {
                SettingsRow(title: L("Sysbar's helper"), subtitle: L("Set up; used by the fans and Keep awake")) {
                    if helper.isUnresponsive { Button(L("Set up again")) { Task { await helper.reinstall() } } }
                    Button(L("Remove")) { Task { await helper.uninstall() } }
                }
            }
        }
    }
}
