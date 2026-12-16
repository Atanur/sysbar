import ApplicationServices
import AVFoundation
import CoreGraphics
import SwiftUI
import SysbarCore

/// Every feature in one list: what it is, what it uses (each access an icon, coloured when it touches
/// what you do, say, see or type, orange while macOS hasn't allowed it), and whether it is on.
struct ExtensionsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var helper: HelperConnection
    @ObservedObject private var extensions = ExtensionManager.shared
    let openPage: (SettingsPage) -> Void
    /// Bumped every few seconds while the page shows, so permissions given in System Settings show.
    @State private var tick = 0

    private static let refresh: Duration = .seconds(2)

    var body: some View {
        SettingsPageScaffold(page: .extensions) {
            SettingsGroup(title: L("System"), footer: L("What Sysbar is: it comes with it and is always on.")) {
                ForEach(Array(FeatureID.allCases.filter(\.isAlwaysOn).enumerated()), id: \.element) { index, feature in
                    if index > 0 { RowDivider(inset: 50) }
                    row(feature)
                }
            }
            SettingsGroup(
                title: L("Official"),
                footer: L("Made and signed by Sysbar, with the access a feature like these needs. Coloured icons are access to what you do, say, see or type; an orange one is a permission macOS hasn't given yet. Point at an icon to see what it is for.")
            ) {
                ForEach(Array(FeatureID.allCases.filter { !$0.isAlwaysOn && $0.isOfferedHere }.enumerated()), id: \.element) { index, feature in
                    if index > 0 { RowDivider(inset: 50) }
                    row(feature)
                }
            }
            AddedExtensionsGroup(preferences: preferences, extensions: extensions, openPage: openPage)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.refresh)
                tick &+= 1
            }
        }
    }

    private func row(_ feature: FeatureID) -> some View {
        let isOn = isOn(feature)
        let states = feature.uses.map { AccessReader.state($0.access, helper: helper) }
        let lacksRequired = isOn && zip(feature.uses, states).contains { !$0.isOptional && $1 == .missing }
        return HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: feature.symbol, size: 28)
            VStack(alignment: .leading, spacing: 5) {
                Text(feature.title).fontWeight(.medium)
                Text(feature.summary).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if feature.uses.isEmpty {
                    Text(L("Needs no special access")).font(.caption2).foregroundStyle(.tertiary)
                } else {
                    HStack(spacing: 5) {
                        ForEach(Array(zip(feature.uses, states)), id: \.0) { use, state in
                            AccessBadge(use: use, state: state, isOn: isOn)
                        }
                    }
                }
                if lacksRequired {
                    Label(L("Needs a permission to work"), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                if let binding = binding(feature) {
                    RowToggle(isOn: binding).environment(\.settingsRowTitle, feature.title)
                } else {
                    Text(L("Always on")).font(.caption).foregroundStyle(.secondary)
                }
                if !feature.isAlwaysOn {
                    Menu {
                        Button(L("Remove…")) { ModuleRemoval.remove?(feature) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(L("More"))
                }
                // An extension that is off has no settings to show, as it has no page in the sidebar.
                Button { openPage(feature.settingsPage) } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Settings"))
                .accessibilityLabel(L("%@ settings", feature.title))
                .opacity(isOn ? 1 : 0)
                .disabled(!isOn)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .id(tick)
    }

    private func isOn(_ feature: FeatureID) -> Bool { preferences.isOn(feature) }

    private func binding(_ feature: FeatureID) -> Binding<Bool>? {
        guard preferences.switchKeyPath(feature) != nil else { return nil }
        return Binding(get: { preferences.isOn(feature) }, set: { preferences.setOn(feature, $0) })
    }
}

extension Preferences {
    /// The setting that turns the feature on; nil for one that is always on.
    func switchKeyPath(_ feature: FeatureID) -> ReferenceWritableKeyPath<Preferences, Bool>? {
        switch feature {
        case .system, .devices: nil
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
        case .system: L("System")
        case .fans: L("Fans")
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
