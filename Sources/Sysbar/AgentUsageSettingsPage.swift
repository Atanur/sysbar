import SwiftUI
import SysbarCore

/// Agent usage: whether it is on, how often the limits are read, which tools are shown, whether the
/// numbers say used or left, and OpenCode's Go limits. Where and when the icons show on the island is
/// set on the page of the place Sysbar lives in, as for every other extension.
struct AgentUsageSettingsPage: View {
    @ObservedObject var preferences: Preferences
    /// The tools found on this Mac, as of when the page was opened.
    @State private var found: [AgentID] = []

    var body: some View {
        ExtensionPageScaffold(feature: .agentUsage, preferences: preferences, animating: found.count) {
            SettingsGroup {
                SettingsRow(title: L("Read the limits")) {
                    Picker(L("Read the limits"), selection: $preferences.agentUsage.refresh) {
                        ForEach(AgentRefresh.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                RowDivider(inset: 12)
                SettingsRow(title: L("Show")) {
                    Picker(L("Show"), selection: $preferences.agentUsage.showsLeft) {
                        Text(L("What is used")).tag(false)
                        Text(L("What is left")).tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }

            SettingsGroup(
                title: L("Tools"),
                footer: L("Only tools found on this Mac are listed.")
            ) {
                if found.isEmpty {
                    SettingsRow(title: L("No coding tools found on this Mac yet.")) { EmptyView() }
                } else {
                    SubpageRow(title: L("Tools to read"), value: toolsSummary) {
                        toolsList
                    }
                }
                if found.contains(.opencode) {
                    RowDivider(inset: 12)
                    SettingsRow(
                        title: L("Read OpenCode Go limits from your account"),
                        subtitle: L("Reads the Go key from OpenCode's own file and sends it to opencode.ai only.")
                    ) {
                        RowToggle(isOn: $preferences.agentUsage.readsOpenCodeGoLimits)
                    }
                }
            }

            SettingsGroup(
                title: isMenuBar ? nil : L("On the island"),
                footer: isMenuBar ? nil : L("Which tools get an icon is chosen here. Where the icons sit is set on the Notch page.")
            ) {
                // The icons are drawn on the island only; in the menu bar there is nothing to choose.
                if !iconAgents.isEmpty, !isMenuBar {
                    SettingsRow(title: L("Icons for")) {
                        Menu {
                            ForEach(iconAgents, id: \.self) { agent in
                                Toggle(agent.title, isOn: iconBinding(agent))
                            }
                        } label: {
                            Text(iconSummary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .accessibilityLabel(L("Icons for"))
                    }
                    RowDivider(inset: 12)
                }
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
        .onAppear { found = AgentUsageController.detect() }
    }

    private var isMenuBar: Bool { preferences.sysbarPlacement == .menuBar }

    private var toolsSummary: String {
        L("%d of %d", found.filter { preferences.agentUsage.shows($0) }.count, found.count)
    }

    private var toolsList: some View {
        SettingsGroup {
            ForEach(Array(found.enumerated()), id: \.element) { index, agent in
                if index > 0 { RowDivider(inset: 12) }
                SettingsRow(title: agent.title, subtitle: agent.reportsLimits ? L("Reports its limits") : L("Reports what you used")) {
                    RowToggle(isOn: shown(agent))
                }
                .environment(\.settingsRowTitle, agent.title)
            }
        }
    }

    /// The tools whose icon can sit on the island: those with a limit to ring, as far as what is read says.
    private var iconAgents: [AgentID] {
        found.filter { $0.canShowRing(readingOpenCodeLimits: preferences.agentUsage.readsOpenCodeGoLimits) }
    }

    private func iconBinding(_ agent: AgentID) -> Binding<Bool> {
        Binding(
            get: { preferences.agentUsage.shows(agent) && !preferences.agentUsage.islandHidden.contains(agent) },
            // A tool with no icon is not read either, so the two lists never disagree.
            set: { on in
                if on {
                    preferences.agentUsage.islandHidden.remove(agent)
                    preferences.agentUsage.hidden.remove(agent)
                } else {
                    preferences.agentUsage.islandHidden.insert(agent)
                    preferences.agentUsage.hidden.insert(agent)
                }
            }
        )
    }

    private var iconSummary: String {
        let named = iconAgents.filter { preferences.agentUsage.shows($0) && !preferences.agentUsage.islandHidden.contains($0) }.map(\.title)
        return named.isEmpty ? L("None") : named.joined(separator: ", ")
    }

    private func shown(_ agent: AgentID) -> Binding<Bool> {
        Binding(
            get: { preferences.agentUsage.shows(agent) },
            set: { on in
                if on { preferences.agentUsage.hidden.remove(agent) } else { preferences.agentUsage.hidden.insert(agent) }
            }
        )
    }
}
