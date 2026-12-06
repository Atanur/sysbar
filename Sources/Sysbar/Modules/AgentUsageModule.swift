import AppKit
import SysbarCore

/// Agent usage: how much of the limits of the coding tools on this Mac is used. It is a tab of its
/// own, an icon for each tool on the island, and commands in the Command Bar. What it reads and how
/// is the controller's; this is how it sits in Sysbar.
@MainActor
final class AgentUsageModule: SysbarModule {
    let feature = FeatureID.agentUsage
    private unowned let host: ModuleHost
    let controller: AgentUsageController

    private var preferences: Preferences { host.preferences }
    private var isOn: Bool { preferences.agentUsageEnabled }

    init(host: ModuleHost) {
        self.host = host
        controller = AgentUsageController(preferences: host.preferences)
        controller.onChange = { [weak host] in host?.moduleChanged() }
    }

    func sync() { controller.sync() }
    func appWillTerminate() { controller.stop() }
    func panelWillOpen() { controller.panelWillOpen() }

    func uninstall() {
        controller.stop()
        UserDefaults.standard.removeObject(forKey: "agentUsageSettings")
    }

    func notchFeature(_ snapshot: Snapshot) -> NotchFeature? {
        guard isOn else { return nil }
        let icons = controller.islandIcons()
        let showsLeft = preferences.agentUsage.showsLeft
        let now = Date()
        let value = controller.shownTools.compactMap { tool -> String? in
            guard let most = AgentIslandRule.mostUsed(tool.windows, now: now) else { return nil }
            return "\(tool.agent.title) \(most.amountText(showingLeft: showsLeft)) · \(most.title)"
        }.joined(separator: ", ")
        return NotchFeature(section: .agentUsage, kind: .agentUsage(icons: icons), value: value)
    }

    func commandItems() -> [CommandItem] {
        guard isOn else { return [] }
        let words = ["agent", "usage", "limits", "claude", "codex", "quota", L("Agent usage")]
        return [
            sysbarCommand("agentUsage", L("Agent Usage"), "speedometer", keywords: words) { [weak self] in
                self?.host.showSection(.agentUsage)
            },
            sysbarCommand("agentUsage.refresh", L("Refresh Agent Usage"), "arrow.clockwise", keywords: words) { [weak self] in
                self?.controller.refresh()
            },
        ]
    }
}
