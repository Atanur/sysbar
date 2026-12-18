import ApplicationServices
import AVFoundation
import CoreGraphics
import SwiftUI
import SysbarCore

/// Every extension in one list, Sysbar's own and the ones added from a folder alike: Monitoring first,
/// then A to Z. Each row has its switch and opens its page; an orange mark says it lacks a permission.
struct ExtensionsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var helper: HelperConnection
    @ObservedObject private var extensions = ExtensionManager.shared
    @EnvironmentObject private var permissions: PermissionWatch
    @Environment(\.openSettingsPage) private var openPage
    @State private var search = ""
    /// The added extension whose log is open.
    @State private var logsFor: String?

    private struct LogTarget: Identifiable { let id: String }

    /// One row of the list: one of Sysbar's features, or an added extension.
    private enum Item: Identifiable {
        case feature(FeatureID)
        case added(ExtensionManager.Entry)

        var id: String {
            switch self {
            case .feature(let feature): "feature.\(feature.rawValue)"
            case .added(let entry): "added.\(entry.id)"
            }
        }
    }

    var body: some View {
        SettingsPageScaffold(page: .extensions, animating: AnyHashable(search)) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                    TextField(L("Search"), text: $search)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
                Menu(L("Add")) {
                    Button(L("Load Folder…")) { extensions.addDeveloperFolder() }
                    Button(L("Open Extensions Folder")) { extensions.openInstallFolder() }
                }
                .fixedSize()
            }
            SettingsGroup(footer: L("An extension you add runs JavaScript that can only do what it asks for, and Sysbar asks you before turning it on.")) {
                let items = shownItems
                if items.isEmpty {
                    SettingsRow(title: L("No extension matches “%@”", search)) { EmptyView() }
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { RowDivider(inset: 46) }
                    row(item)
                }
            }
        }
        .sheet(item: Binding(get: { logsFor.map(LogTarget.init) }, set: { logsFor = $0?.id })) { target in
            ExtensionLogView(extensions: extensions, id: target.id)
        }
    }

    /// Monitoring first, then every other extension by name, narrowed by the search.
    private var shownItems: [Item] {
        let features = FeatureID.allCases
            .filter { $0 != .devices && $0.isOfferedHere && $0.settingsPage.sidebarRow == .extensions }
            .map(Item.feature)
        let added = extensions.entries.map(Item.added)
        let sorted = (features + added).sorted { left, right in
            if isSystem(left) != isSystem(right) { return isSystem(left) }
            return name(left).localizedCaseInsensitiveCompare(name(right)) == .orderedAscending
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return sorted }
        return sorted.filter { name($0).localizedCaseInsensitiveContains(query) || summary($0).localizedCaseInsensitiveContains(query) }
    }

    private func isSystem(_ item: Item) -> Bool {
        if case .feature(let feature) = item { return feature == .system }
        return false
    }

    private func name(_ item: Item) -> String {
        switch item {
        case .feature(let feature): feature.title
        case .added(let entry): entry.manifest?.name ?? entry.folder.lastPathComponent
        }
    }

    private func summary(_ item: Item) -> String {
        switch item {
        case .feature(let feature): feature.summary
        case .added(let entry): entry.problem ?? entry.manifest?.description ?? ""
        }
    }

    private func symbol(_ item: Item) -> String {
        switch item {
        case .feature(let feature): feature.symbol
        case .added(let entry): entry.manifest?.symbol ?? "puzzlepiece.extension"
        }
    }

    /// The page the row opens; none for an added extension Sysbar could not read.
    private func page(_ item: Item) -> SettingsPage? {
        switch item {
        case .feature(let feature): feature.settingsPage
        case .added(let entry): entry.manifest == nil ? nil : .addedExtension(entry.id)
        }
    }

    private func needsAttention(_ item: Item) -> Bool {
        switch item {
        case .feature(let feature): permissions.lacking.contains(feature)
        case .added(let entry): entry.problem != nil || extensions.needsApproval(entry)
        }
    }

    /// A row: its name opens its page; the switch beside it turns it on or off. An added extension
    /// Sysbar could not read has no page, so its row keeps the menu to read its log, reload or remove it.
    private func row(_ item: Item) -> some View {
        let page = page(item)
        return HStack(spacing: 10) {
            Button {
                if let page { openPage(page) }
            } label: {
                HStack(spacing: 10) {
                    IconTile(symbol: symbol(item), size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name(item))
                        Text(summary(item)).font(.caption).foregroundStyle(isBroken(item) ? Color.orange : .secondary)
                            .lineLimit(isBroken(item) ? 3 : 1)
                    }
                    Spacer(minLength: 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(page == nil)
            .accessibilityHint(page == nil ? "" : L("Opens its page"))
            if needsAttention(item) { NeedsPermissionMark() }
            control(item)
            if page != nil {
                Button { if let page { openPage(page) } } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 16, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private func isBroken(_ item: Item) -> Bool {
        if case .added(let entry) = item { return entry.manifest == nil }
        return false
    }

    @ViewBuilder
    private func control(_ item: Item) -> some View {
        switch item {
        case .feature(let feature):
            if preferences.switchKeyPath(feature) != nil {
                RowToggle(isOn: Binding(get: { preferences.isOn(feature) }, set: { preferences.setOn(feature, $0) }))
                    .environment(\.settingsRowTitle, feature.title)
            } else {
                RowToggle(isOn: .constant(true))
                    .disabled(true)
                    .environment(\.settingsRowTitle, feature.title)
            }
        case .added(let entry):
            if entry.manifest != nil, entry.problem == nil {
                RowToggle(isOn: Binding(get: { extensions.isOn(entry) }, set: { extensions.setOn($0, for: entry) }))
                    .environment(\.settingsRowTitle, entry.manifest?.name ?? "")
            } else if entry.manifest == nil {
                Menu {
                    Button(L("Show Log")) { logsFor = entry.id }
                    Button(L("Reload")) { extensions.reload(entry) }
                    Button(L("Show in Finder")) { extensions.reveal(entry) }
                    Divider()
                    Button(L("Remove…")) { extensions.remove(entry) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel(L("More"))
            }
        }
    }
}

extension Preferences {
    /// The setting that turns the feature on; nil for one that is always on.
    func switchKeyPath(_ feature: FeatureID) -> ReferenceWritableKeyPath<Preferences, Bool>? {
        switch feature {
        case .system: \.monitoringEnabled
        case .devices: nil
        case .fans: \.showsFanButton
        case .keepAwake: \.showsKeepAwakeButton
        case .stash: \.shelfEnabled
        case .clipboard: \.clipboardHistoryEnabled
        case .timers: \.timerEnabled
        case .switcher: \.switcherEnabled
        case .commandBar: \.commandBarEnabled
        case .arrange: \.arrangeEnabled
        case .dictation: \.dictationEnabled
        case .meetings: \.meetingsEnabled
        case .agentUsage: \.agentUsageEnabled
        case .textRecognition: \.ocrEnabled
        case .keyboardLight: \.keyboardLightEnabled
        case .profiles: \.profilesEnabled
        }
    }

    func isOn(_ feature: FeatureID) -> Bool {
        switchKeyPath(feature).map { self[keyPath: $0] } ?? true
    }

    func setOn(_ feature: FeatureID, _ on: Bool) {
        guard let path = switchKeyPath(feature) else { return }
        self[keyPath: path] = on
    }

    /// Whether a settings page is listed: a feature's page only while the feature is on, as an
    /// extension that isn't installed has no settings. The Extensions page turns them on.
    func lists(_ page: SettingsPage) -> Bool {
        guard let feature = FeatureID.allCases.first(where: { $0.settingsPage == page && !$0.isAlwaysOn }) else { return true }
        return isOn(feature)
    }
}

/// One access as a small icon, with what it is, whether it is allowed and what for in its tooltip:
/// coloured when sensitive, orange while macOS hasn't allowed it, dashed when optional.
struct AccessBadge: View {
    let symbol: String
    let title: String
    let reason: String
    let isSensitive: Bool
    var stateText: String?
    var isOptional = false
    var isMissing = false

    private var tint: Color {
        if isMissing { return .orange }
        return isSensitive ? .accentColor : .secondary
    }

    private var description: String {
        let head = [title, stateText, isOptional ? L("optional") : nil].compactMap { $0 }.joined(separator: " · ")
        return reason.isEmpty ? head : "\(head)\n\(reason)"
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 22, height: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(tint.opacity(0.14)))
            .overlay {
                if isOptional {
                    RoundedRectangle(cornerRadius: 5)
                        .strokeBorder(tint.opacity(0.45), style: StrokeStyle(lineWidth: 0.8, dash: [2, 2]))
                }
            }
            .help(description)
            .accessibilityElement()
            .accessibilityLabel(description)
    }
}

extension AccessBadge {
    init(use: FeatureUse, state: FeatureAccessState, isOn: Bool) {
        let stateText: String? = switch state {
        case .granted: L("Allowed")
        case .missing: L("Not allowed yet")
        case .unknown, .disclosed: nil
        }
        self.init(
            symbol: use.access.symbol, title: use.access.title, reason: use.reason,
            isSensitive: use.access.isSensitive, stateText: stateText, isOptional: use.isOptional,
            isMissing: state == .missing && isOn
        )
    }
}

/// Reads whether macOS has given Sysbar a permission, where it lets Sysbar ask.
@MainActor
enum AccessReader {
    static func state(_ access: FeatureAccess, helper: HelperConnection) -> FeatureAccessState {
        switch access {
        case .accessibility:
            AXIsProcessTrusted() ? .granted : .missing
        case .screenRecording:
            CGPreflightScreenCaptureAccess() ? .granted : .missing
        case .microphone:
            AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? .granted : .missing
        case .privilegedHelper:
            switch helper.state {
            case .ready: .granted
            case .needsApproval, .notInstalled: .missing
            case .unavailable: .unknown
            }
        case .systemAudio, .automation, .localNetwork:
            .unknown
        case .clipboard, .files, .internet, .runsCommands, .savedKeys:
            .disclosed
        }
    }
}

@MainActor
extension FeatureID {
    var title: String {
        switch self {
        case .system: L("Monitoring")
        case .fans: L("Temperature and fans")
        case .keepAwake: L("Keep awake")
        case .stash: Stash.title
        case .clipboard: L("Clipboard")
        case .timers: L("Timers")
        case .switcher: L("Switcher")
        case .commandBar: L("Command Bar")
        case .arrange: L("Arrange")
        case .dictation: L("Dictation")
        case .meetings: L("Meetings")
        case .agentUsage: L("Agent usage")
        case .textRecognition: L("Text from screen")
        case .keyboardLight: L("Keyboard light")
        case .profiles: L("Profiles")
        case .devices: L("Devices")
        }
    }

    var summary: String {
        switch self {
        case .system: L("The processor, memory, disk, network, battery and temperatures, in the menu bar or beside the notch")
        case .devices: L("Other Macs and servers, watched over SSH")
        default: settingsPage.subtitle
        }
    }

    var symbol: String {
        switch self {
        case .system: "gauge.with.dots.needle.33percent"
        case .devices: "server.rack"
        default: settingsPage.symbol
        }
    }
}

extension FeatureAccess {
    var title: String {
        switch self {
        case .accessibility: L("Accessibility")
        case .screenRecording: L("Screen Recording")
        case .microphone: L("Microphone")
        case .systemAudio: L("System audio")
        case .automation: L("Automation")
        case .localNetwork: L("Local network")
        case .privilegedHelper: L("Helper")
        case .clipboard: L("Clipboard")
        case .files: L("Files")
        case .internet: L("Internet")
        case .runsCommands: L("Commands")
        case .savedKeys: L("Saved keys")
        }
    }

    var symbol: String {
        switch self {
        case .accessibility: "accessibility"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .microphone: "mic"
        case .systemAudio: "speaker.wave.2"
        case .automation: "gearshape.2"
        case .localNetwork: "network"
        case .privilegedHelper: "lock.shield"
        case .clipboard: "doc.on.clipboard"
        case .files: "folder"
        case .internet: "globe"
        case .runsCommands: "terminal"
        case .savedKeys: "key"
        }
    }
}
