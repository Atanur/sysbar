import SysbarCore
import SwiftUI

/// Beside Settings while a release is on offer, on every tab: a click installs it.
struct UpdateButton: View {
    @ObservedObject var updater: UpdateChecker
    let release: ReleaseInfo
    /// The side of an icon under the notch; nil in the menu bar's popover.
    let side: CGFloat?

    var body: some View {
        Group {
            if updater.state == .installing {
                ProgressView().controlSize(.small)
                    .frame(width: side, height: side)
                    .help(L("Installing…"))
                    .accessibilityLabel(L("Installing…"))
            } else {
                Button { Task { await updater.install(release) } } label: {
                    // The only place a failure shows in the panel, so it changes the icon too.
                    Image(systemName: failed ? "exclamationmark.circle.fill" : "arrow.down.circle.fill")
                        .font(side.map { Font.system(size: $0 * 0.55) } ?? .body)
                        .frame(width: side, height: side)
                        .contentShape(Circle())
                }
                .buttonStyle(PressScaleButtonStyle())
                .foregroundStyle(.tint)
                .help(help)
                .accessibilityLabel(help)
            }
        }
    }

    private var failed: Bool {
        if case .failed = updater.state { true } else { false }
    }

    /// The last failure, in the tooltip.
    private var help: String {
        if case .failed(let message) = updater.state { return message }
        return L("Sysbar %@ is available", release.version.description)
    }
}

/// The General page's update controls: the automatic check and a manual one with its result.
struct UpdateSettingsGroup: View {
    @ObservedObject var updater: UpdateChecker

    var body: some View {
        SettingsGroup(
            title: L("Updates"),
            footer: L("Sysbar only asks GitHub for its latest release. Nothing about this Mac is sent.")
        ) {
            SettingsRow(title: L("Check automatically"), subtitle: L("Every 30 minutes")
            ) {
                RowToggle(isOn: $updater.isAutomatic)
            }
            RowDivider()
            SettingsRow(title: statusTitle, subtitle: statusDetail) {
                actions
            }
        }
    }

    private var statusTitle: String {
        switch updater.state {
        case .checking: L("Checking…")
        case .upToDate: L("Sysbar is up to date")
        case .available(let release): L("Sysbar %@ is available", release.version.description)
        case .installing: L("Installing…")
        case .idle, .failed: L("Check for updates")
        }
    }

    private var statusDetail: String? {
        if case .failed(let message) = updater.state { return message }
        return nil
    }

    @ViewBuilder
    private var actions: some View {
        switch updater.state {
        case .checking, .installing:
            ProgressView().controlSize(.small)
        case .available(let release):
            Button(L("What's new")) { updater.openReleasePage(release) }
            Button(L("Update")) { Task { await updater.install(release) } }
                .buttonStyle(.borderedProminent)
        case .idle, .upToDate, .failed:
            Button(L("Check now")) { Task { await updater.check(userInitiated: true) } }
        }
    }
}
