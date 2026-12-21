import AppKit
import SysbarCore
import SwiftUI

/// Version and updates, links for help and feedback, privacy, data sources, and the limits of
/// what can be measured.
struct AboutPage: View {
    let updater: UpdateChecker
    @ObservedObject var preferences: Preferences
    @State private var copiedDiagnostics = false
    private let info = SystemInfoProbe.read()

    var body: some View {
        SettingsPageScaffold(page: .about) {
            header

            if let notes = BundledChangelog.current {
                SettingsGroup(title: L("What's new in %@", AppIdentity.shortVersion)) {
                    ReleaseNotesList(items: notes.items)
                        .font(.callout)
                        .padding(12)
                }
            }

            SettingsGroup(title: L("Help and feedback")) {
                linkRow(L("Website"), nil, ProjectLinks.website)
                RowDivider()
                linkRow(L("Source code"), nil, ProjectLinks.repository)
                RowDivider()
                linkRow(
                    L("Report a problem"), L("Opens a form on GitHub with your version and Mac filled in"),
                    ProjectLinks.bugReport(version: AppIdentity.versionText, system: info.osVersion, mac: macText)
                )
                RowDivider()
                linkRow(L("Suggest a feature"), L("Opens a form on GitHub"), ProjectLinks.featureRequest())
                RowDivider()
                linkRow(L("Release notes"), nil, ProjectLinks.changelog)
                RowDivider()
                SettingsRow(
                    title: L("Copy diagnostic info"),
                    subtitle: L("Version, Mac and settings for a problem report; no device addresses")
                ) {
                    Button(copiedDiagnostics ? L("Copied") : L("Copy"), action: copyDiagnostics)
                }
            }

            SettingsGroup(title: L("Privacy")) {
                infoRow(L("No analytics, no account"),
                        L("The only connections are the daily update check on GitHub and the SSH sessions you add"))
            }

            SettingsGroup {
                SubpageRow(title: L("Data sources"), value: "5") { dataSources }
                RowDivider()
                SubpageRow(title: L("Limits"), value: "2") { limits }
            }

            HStack(spacing: 4) {
                Text(L("© 2026 Atanur"))
                Text("·")
                Link(L("MIT License"), destination: ProjectLinks.license)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
    }

    private var dataSources: some View {
        SettingsGroup {
            infoRow(L("CPU, memory, disk and network"), L("macOS kernel counters"))
            RowDivider()
            infoRow(L("GPU usage"), L("Statistics from the graphics driver"))
            RowDivider()
            infoRow(L("Power"), L("Total SMC power, energy counters and battery log"))
            RowDivider()
            infoRow(L("Per-app values"), L("Only processes from your own account"))
            RowDivider()
            infoRow(L("Remote devices"), L("Using ssh, a key or ssh-agent on your system"))
        }
    }

    private var limits: some View {
        SettingsGroup {
            infoRow(L("CPU and RAM power"),
                    L("On this macOS version it cannot be read without privileges, so it is not shown"))
            RowDivider()
            infoRow(L("Power per app"), L("An estimate from the system, lower than the total"))
        }
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text(AppIdentity.name).font(.title2.weight(.semibold))
            Button { copy("\(AppIdentity.name) \(AppIdentity.versionText)") } label: {
                Text(AppIdentity.versionLine).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L("Click to copy the version"))
            Text(L("A system monitor that lives around the notch or in the menu bar."))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var macText: String {
        "\(info.modelName ?? info.modelIdentifier) (\(info.modelIdentifier)) · \(info.chip)"
    }

    private func copyDiagnostics() {
        copy(DiagnosticInfo.text(info: info, preferences: preferences, updater: updater))
        copiedDiagnostics = true
        announce(L("Copied"))
        Task {
            try? await Task.sleep(for: .seconds(2))
            copiedDiagnostics = false
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func linkRow(_ title: String, _ subtitle: String?, _ url: URL) -> some View {
        SettingsRow(title: title, subtitle: subtitle) {
            Button(L("Open")) { NSWorkspace.shared.open(url) }
                .help(url.absoluteString)
                .accessibilityLabel(L("Open %@", title))
        }
    }

    private func infoRow(_ title: String, _ subtitle: String) -> some View {
        SettingsRow(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// What the running copy of Sysbar is and where it came from.
enum AppIdentity {
    static let betaIdentifier = "com.atanur.sysbar.beta"
    static let isBeta = Bundle.main.bundleIdentifier == betaIdentifier

    static let name = isBeta ? "Sysbar Beta" : "Sysbar"

    private static let caskrooms = ["/opt/homebrew/Caskroom/sysbar", "/usr/local/Caskroom/sysbar"]

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? L("development")
    }

    /// "0.1.1 (6)": the version and the build number.
    static var versionText: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        return build.map { "\(shortVersion) (\($0))" } ?? shortVersion
    }

    /// "Version 0.1.1 (6) · Homebrew"
    static var versionLine: String {
        let version = L("Version %@", versionText)
        return isHomebrewInstall ? "\(version) · Homebrew" : version
    }

    static var isHomebrewInstall: Bool {
        caskrooms.contains { FileManager.default.fileExists(atPath: $0) }
    }
}

/// Plain text to paste into a problem report: the app, the Mac and the settings in use. Remote
/// devices are only counted; their names, addresses and users are left out.
@MainActor
enum DiagnosticInfo {
    static func text(info: SystemInfo, preferences: Preferences, updater: UpdateChecker) -> String {
        let interval = SamplingInterval.text(preferences.samplingInterval)
        let battery = preferences.batteryMenuBarThreshold == BatteryMenuBar.off
            ? "off" : "\(preferences.batteryMenuBarThreshold)%"
        let lines = [
            "\(AppIdentity.name) \(AppIdentity.versionText)\(AppIdentity.isHomebrewInstall ? " · Homebrew" : "")",
            "macOS: \(info.osVersion)",
            "Mac: \(info.modelName ?? info.modelIdentifier) (\(info.modelIdentifier)) · \(info.chip)",
            "Memory: \(Format.gigabytes(info.memoryBytes)) · cores: \(info.performanceCores)P + \(info.efficiencyCores)E",
            "Language: \(Bundle.main.preferredLocalizations.first ?? "?") · region: \(Locale.current.region?.identifier ?? "?")",
            "Refresh: \(interval) s · menu bar: \(names(preferences.menuBarMetrics)) · battery: \(battery)",
            "Cards: \(names(preferences.visibleCards)) · layout: \(preferences.cardLayout.rawValue)",
            "Apps table: \(preferences.showsApps ? "\(preferences.appRows) rows" : "off") · colored bars: \(preferences.coloredMenuBar)",
            "Remote devices: \(preferences.devices.count) · update check: \(updater.isAutomatic ? "on" : "off")",
        ]
        return lines.joined(separator: "\n")
    }

    private static func names<Item: RawRepresentable>(_ metrics: [Item]) -> String where Item.RawValue == String {
        metrics.isEmpty ? "none" : metrics.map(\.rawValue).joined(separator: ", ")
    }
}
