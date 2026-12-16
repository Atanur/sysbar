import SwiftUI
import SysbarCore

/// The clipboard history: how many copies and for how long, what kinds, and where it is kept.
struct ClipboardSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var clipboard: ClipboardController
    @Environment(\.openPanelTab) private var openPanelTab
    /// What the history takes on disk; nil until it has been read.
    @State private var diskSize: Int64?

    var body: some View {
        ExtensionPageScaffold(feature: .clipboard, preferences: preferences) {
            EmptyView()
        } content: {
            SettingsGroup(
                footer: L("Copies older than this are deleted. An item copied again counts from then.")
            ) {
                SettingsRow(title: L("Show Clipboard History")) {
                    ShortcutRecorder(shortcut: Binding(
                        get: { preferences.clipboardShortcut },
                        set: { preferences.clipboardShortcut = $0 }
                    ))
                }
                RowDivider(inset: 12)
                SettingsRow(title: L("Items to keep")) {
                    menu(L("Items to keep"), $preferences.clipboardHistoryLimit, ClipboardHistory.limits) { L("%@ items", "\($0)") }
                }
                RowDivider(inset: 12)
                SettingsRow(title: L("Keep for")) {
                    menu(L("Keep for"), $preferences.clipboardRetention, ClipboardRetention.allCases) { $0.title }
                }
            }

            SettingsGroup(
                title: L("What is kept"),
                footer: L("Copies that password managers mark as concealed are never kept.")
            ) {
                SubpageRow(
                    title: L("Kinds to keep"), value: kindsSummary,
                    description: L("Rich text turned off is kept as plain text. Kinds that are off are not recorded at all.")
                ) {
                    SettingsGroup {
                        ForEach(Array(ClipboardKind.allCases.enumerated()), id: \.element) { index, kind in
                            if index > 0 { RowDivider(inset: 12) }
                            SettingsRow(title: kind.title) {
                                RowToggle(isOn: kindBinding(kind))
                            }
                        }
                    }
                }
                RowDivider(inset: 12)
                SettingsRow(
                    title: L("Keep repeated copies"),
                    subtitle: L("Off: copying the same thing again moves it to the top.")
                ) {
                    RowToggle(isOn: $preferences.clipboardKeepsDuplicates)
                }
                RowDivider(inset: 12)
                SubpageRow(
                    title: L("Ignored applications"), value: ignoredSummary,
                    description: L("What you copy in these apps is not kept in the clipboard history.")
                ) {
                    ClipboardIgnoredAppsList(apps: $preferences.clipboardIgnoredApps)
                }
            }

            SettingsGroup(
                title: L("Storage"),
                footer: L("Moving the folder moves the history with it. It is kept in a folder only your account can read.")
            ) {
                StorageLocationRow(
                    noun: L("the clipboard history"), directory: clipboard.store.directory,
                    isDefault: preferences.clipboardLocation.isEmpty, isAvailable: clipboard.isFolderAvailable,
                    onChoose: chooseFolder, onReset: { change(to: StorageLocation.defaultParent) }
                )
                RowDivider(inset: 12)
                SettingsRow(title: L("History size"), subtitle: sizeText) {
                    Button(L("Open tab")) { openPanelTab(.clipboard) }
                        .help(L("Clear it in the %@ tab", L("Clipboard")))
                }
            }
        }
        .task(id: clipboard.entries.count) { diskSize = await clipboard.diskSize() }
    }

    private var kindsSummary: String {
        let total = ClipboardKind.allCases.count
        let kept = ClipboardKind.allCases.filter { preferences.clipboardKinds.contains($0) }.count
        return kept == total ? L("All") : L("%@ of %@", "\(kept)", "\(total)")
    }

    private var ignoredSummary: String {
        let count = preferences.clipboardIgnoredApps.count
        return count == 0 ? L("None") : "\(count)"
    }

    private var sizeText: String {
        let items = L("%@ items", "\(clipboard.entries.count)")
        guard let diskSize else { return items }
        return items + " · " + ByteCountFormatter.string(fromByteCount: diskSize, countStyle: .file)
    }

    private func kindBinding(_ kind: ClipboardKind) -> Binding<Bool> {
        Binding(
            get: { preferences.clipboardKinds.contains(kind) },
            set: { on in
                preferences.clipboardKinds = on
                    ? preferences.clipboardKinds.union([kind]) : preferences.clipboardKinds.subtracting([kind])
            }
        )
    }

    private func menu<Value: Hashable>(
        _ title: String, _ selection: Binding<Value>, _ values: [Value], label: @escaping (Value) -> String
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
    }

    private func chooseFolder() {
        guard let folder = StorageDialogs.chooseFolder(
            startingAt: StorageLocation.parent(stored: preferences.clipboardLocation),
            message: L("Choose where to keep the clipboard history. It gets a folder of its own there.")
        ) else { return }
        change(to: folder)
    }

    private func change(to parent: URL) {
        let target = ClipboardStore.directory(parentStored: StorageLocation.storedValue(for: parent))
        guard target != clipboard.store.directory else { return }
        guard let how = StorageDialogs.clipboardRelocation(
            currentHasHistory: clipboard.store.hasHistory, destinationHasHistory: ClipboardController.holdsHistory(below: parent)
        ) else { return }
        Task {
            if let failure = await clipboard.relocate(toParent: parent, how: how) { StorageDialogs.showFailure(failure) }
            diskSize = await clipboard.diskSize()
        }
    }
}

/// The apps whose copies are not kept, with a way to add and remove them.
private struct ClipboardIgnoredAppsList: View {
    @Binding var apps: [String]

    var body: some View {
        SettingsGroup {
            ForEach(Array(apps.enumerated()), id: \.element) { index, identifier in
                if index > 0 { RowDivider(inset: 12) }
                let location = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
                SettingsRow(title: location.map { FileManager.default.displayName(atPath: $0.path) } ?? identifier) {
                    Button(L("Remove")) { apps.removeAll { $0 == identifier } }
                }
            }
            if !apps.isEmpty { RowDivider(inset: 12) }
            SettingsRow(title: L("Add application…")) {
                Menu(L("Add application…")) {
                    ForEach(runningApps, id: \.identifier) { app in
                        Button(app.name) { apps.append(app.identifier) }
                    }
                    if !runningApps.isEmpty { Divider() }
                    Button(L("Choose…"), action: chooseApplications)
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    /// The open apps not in the list yet, by name.
    private var runningApps: [(identifier: String, name: String)] {
        let own = Bundle.main.bundleIdentifier
        var seen = Set(apps)
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (identifier: String, name: String)? in
                guard let identifier = app.bundleIdentifier, identifier != own, seen.insert(identifier).inserted else { return nil }
                return (identifier, app.localizedName ?? identifier)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func chooseApplications() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let identifier = Bundle(url: url)?.bundleIdentifier, !apps.contains(identifier) else { continue }
            apps.append(identifier)
        }
    }
}

extension ClipboardRetention {
    var title: String {
        switch self {
        case .day: L("1 day")
        case .week: L("1 week")
        case .month: L("1 month")
        case .quarter: L("3 months")
        case .forever: L("Forever")
        }
    }
}

extension ClipboardKind {
    /// The name Settings gives the kind.
    var title: String {
        switch self {
        case .text: L("Text")
        case .link: L("Links")
        case .richText: L("Rich text")
        case .image: L("Images")
        case .files: L("Files")
        }
    }
}
