import ServiceManagement
import SysbarCore

/// Registers the app as a login item. This needs the app to be a proper bundle (see
/// `scripts/bundle.sh`); it may be refused for an unsigned copy run from a build folder.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
            // macOS can ask for an approval; the switch stays off until it is given in Login Items.
            if SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                throw NeedsApproval()
            }
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    struct NeedsApproval: LocalizedError {
        var errorDescription: String? { L("Allow it in System Settings → Login Items.") }
    }
}
