import SwiftUI
import SysbarCore

/// Agent usage: whether it is on, how often the limits are read, which tools are shown, whether the
/// numbers say used or left, and OpenCode's Go limits. Where and when the icons show on the island is
/// set in Settings › Notch, as for every other extension.
struct AgentUsageSettingsPage: View {
    @ObservedObject var preferences: Preferences
    /// The tools found on this Mac, as of when the page was opened.
    @State private var found: [AgentID] = []
    let openNotch: () -> Void

    var body: some View {
        SettingsPageScaffold(page: .agentUsage) {
            SettingsGroup(footer: L("Shows how much of your coding tools' limits is used, for each kind of limit: 5 hours, weekly, daily or monthly, and what you used where a tool has no limit to show. Claude Code, Gemini, Copilot and OpenCode are asked through their own commands and Codex is read from its session files; Sysbar never reads or keeps a sign-in.")) {
                SettingsRow(symbol: "speedometer", title: L("Agent usage"), subtitle: L("Adds the Agent usage tab and its icons on the island.")) {
                    RowToggle(isOn: $preferences.agentUsageEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Updating"),
                    footer: L("Each reading starts the tools' own commands, one after another, for a few seconds. Opening the panel reads again when the numbers are more than 2 minutes old. Nothing is read while the Mac or its screens sleep.")
                ) {
                    SettingsRow(symbol: "arrow.clockwise", title: L("Read the limits")) {
                        Picker(L("Read the limits"), selection: $preferences.agentUsage.refresh) {
                            ForEach(AgentRefresh.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                }

                SettingsGroup(
                    title: L("Tools"),
                    footer: L("Only tools found on this Mac are listed. Gemini is Google's Antigravity CLI. Codex is read from its session files and has not been checked on a real install yet.")
                ) {
                    if found.isEmpty {
                        Text(L("No coding tools found on this Mac yet."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(found.enumerated()), id: \.element) { index, agent in
                        if index > 0 { RowDivider(inset: 12) }
                        SettingsRow(title: agent.title, subtitle: agent.reportsLimits ? L("Reports its limits") : L("Reports what you used")) {
                            RowToggle(isOn: shown(agent))
                        }
                        .environment(\.settingsRowTitle, agent.title)
                    }
                }

                SettingsGroup(title: L("Numbers")) {
                    SettingsRow(symbol: "percent", title: L("Show")) {
                        Picker(L("Show"), selection: $preferences.agentUsage.showsLeft) {
                            Text(L("What is used")).tag(false)
                            Text(L("What is left")).tag(true)
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                }

                if found.contains(.opencode) {
                    SettingsGroup(
                        title: L("OpenCode Go"),
                        footer: L("Without it OpenCode shows what you used, from its own statistics. With it, the 5-hour, weekly and monthly limits of your OpenCode Go plan show too. The key is read each time, kept nowhere and never logged, and no other address is asked.")
                    ) {
                        SettingsRow(
                            symbol: "key", title: L("Read OpenCode Go limits from your account"),
                            subtitle: L("Reads the Go key from OpenCode's own file and sends it to opencode.ai only.")
                        ) {
                            RowToggle(isOn: $preferences.agentUsage.readsOpenCodeGoLimits)
                        }
                    }
                }

                SettingsGroup(
                    title: L("Icons on the island"),
                    footer: L("Which tools get an icon is chosen here. Where and when the icons show on the island is set in Settings › Notch.")
                ) {
                    if !iconAgents.isEmpty {
                        SettingsRow(symbol: "circle.dashed", title: L("Icons for")) {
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
                    SettingsRow(symbol: "macbook", title: L("When they show")) {
                        Button(L("Open Notch Settings"), action: openNotch)
                    }
                }
            }
            .disabled(!preferences.agentUsageEnabled)
        }
        .onAppear { found = AgentUsageController.detect() }
    }

    /// The tools whose icon can sit on the island: those with a limit to ring, as far as what is read says.
    private var iconAgents: [AgentID] {
        found.filter { $0.canShowRing(readingOpenCodeLimits: preferences.agentUsage.readsOpenCodeGoLimits) }
    }

    private func iconBinding(_ agent: AgentID) -> Binding<Bool> {
        Binding(
            get: { !preferences.agentUsage.islandHidden.contains(agent) },
            set: { on in
                if on { preferences.agentUsage.islandHidden.remove(agent) } else { preferences.agentUsage.islandHidden.insert(agent) }
            }
        )
    }

    private var iconSummary: String {
        let named = iconAgents.filter { !preferences.agentUsage.islandHidden.contains($0) }.map(\.title)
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
