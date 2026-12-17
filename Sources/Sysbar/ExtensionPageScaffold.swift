import SwiftUI
import SysbarCore

/// The one page every extension has, in the same order: a back button to the list, a header with
/// its switch, a notice while it lacks a permission, its settings, and what it is. While it is off,
/// its settings are hidden and the page says what it would use.
struct ExtensionPageScaffold<Notice: View, Content: View, OffContent: View>: View {
    let feature: FeatureID
    @ObservedObject var preferences: Preferences
    var animating: AnyHashable = 0
    let notice: Notice
    let content: Content
    /// Kept while it is off, such as what it recorded or stored.
    let offContent: OffContent

    init(
        feature: FeatureID, preferences: Preferences, animating: AnyHashable = 0,
        @ViewBuilder notice: () -> Notice, @ViewBuilder content: () -> Content,
        @ViewBuilder whenOff offContent: () -> OffContent
    ) {
        self.feature = feature
        self.preferences = preferences
        self.animating = animating
        self.notice = notice()
        self.content = content()
        self.offContent = offContent()
    }

    private var isOn: Bool { preferences.isOn(feature) }

    var body: some View {
        let page = feature.settingsPage
        SettingsPageScaffold(
            symbol: page.symbol, title: page.title, subtitle: feature.summary, back: page.parent,
            animating: AnimatedState(isOn: isOn, inner: animating),
            accessory: { header }
        ) {
            if isOn {
                notice
                content
            } else {
                offState
                offContent
            }
            AboutExtensionGroup(feature: feature)
        }
    }

    @ViewBuilder
    private var header: some View {
        if preferences.switchKeyPath(feature) != nil {
            RowToggle(isOn: Binding(get: { preferences.isOn(feature) }, set: { preferences.setOn(feature, $0) }))
                .environment(\.settingsRowTitle, feature.title)
        } else {
            RowToggle(isOn: .constant(true))
                .disabled(true)
                .environment(\.settingsRowTitle, feature.title)
        }
    }

    @ViewBuilder
    private var offState: some View {
        SettingsGroup(
            title: feature.uses.isEmpty ? nil : L("What it uses"),
            footer: L("Turn it on to set it up.")
        ) {
            if feature.uses.isEmpty {
                SettingsRow(title: L("Needs no special access")) { EmptyView() }
            }
            ForEach(Array(feature.uses.enumerated()), id: \.offset) { index, use in
                if index > 0 { RowDivider() }
                SettingsRow(title: use.access.title, subtitle: use.reason) {
                    if use.isOptional { Text(L("optional")).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }

    private struct AnimatedState: Hashable {
        let isOn: Bool
        let inner: AnyHashable
    }
}

extension ExtensionPageScaffold where OffContent == EmptyView {
    init(
        feature: FeatureID, preferences: Preferences, animating: AnyHashable = 0,
        @ViewBuilder notice: () -> Notice, @ViewBuilder content: () -> Content
    ) {
        self.init(feature: feature, preferences: preferences, animating: animating, notice: notice, content: content, whenOff: { EmptyView() })
    }
}

extension ExtensionPageScaffold where Notice == EmptyView, OffContent == EmptyView {
    init(feature: FeatureID, preferences: Preferences, animating: AnyHashable = 0, @ViewBuilder content: () -> Content) {
        self.init(feature: feature, preferences: preferences, animating: animating, notice: { EmptyView() }, content: content, whenOff: { EmptyView() })
    }
}

/// The last group of every extension's page: who made it, its version, and removing it.
struct AboutExtensionGroup: View {
    let feature: FeatureID

    var body: some View {
        SettingsGroup(title: L("About this extension")) {
            SettingsRow(title: L("Made by")) { Text("Sysbar").foregroundStyle(.secondary) }
            RowDivider()
            SettingsRow(title: L("Version")) { Text(AppIdentity.shortVersion).foregroundStyle(.secondary) }
            // Monitoring is core: it has a switch of its own but nothing it stored to remove, as the
            // always-on Devices feature has none either.
            if feature != .system && !feature.isAlwaysOn {
                RowDivider()
                SettingsRow(title: L("Remove %@", feature.title), subtitle: L("Turns it off and deletes what it stored")) {
                    Button(L("Remove…"), role: .destructive) { ModuleRemoval.remove?(feature) }
                }
            }
        }
    }
}

/// Whether macOS lacks a permission that a turned-on extension needs, checked every few seconds
/// while the settings window is open, as macOS gives no signal when one is granted.
@MainActor
final class PermissionWatch: ObservableObject {
    @Published private(set) var lacking: Set<FeatureID> = []
    private let preferences: Preferences
    private let helper: HelperConnection
    private var task: Task<Void, Never>?

    private static let interval: Duration = .seconds(2)

    init(preferences: Preferences, helper: HelperConnection) {
        self.preferences = preferences
        self.helper = helper
    }

    func start() {
        guard task == nil else { return }
        refresh()
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                self?.refresh()
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    func refresh() {
        let now = Set(FeatureID.allCases.filter { feature in
            preferences.isOn(feature) && feature.uses.contains { use in
                !use.isOptional && AccessReader.state(use.access, helper: helper) == .missing
            }
        })
        if now != lacking { lacking = now }
    }
}
