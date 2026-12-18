import Foundation
import SysbarCore

/// Low Power Mode, set with `pmset -a lowpowermode`, which only root may do. The setting is the
/// user's own, so it is not leased or undone here: the app that asked puts it back.
enum LowPowerService {
    /// Replies nil on success, or a short reason it failed. Must run on the fan queue.
    static func set(enabled: Bool) -> String? {
        guard PowerManagementSetting.readLowPowerMode() != nil else { return "This Mac has no Low Power Mode." }
        guard PowerManagementSetting.run(["-a", "lowpowermode", enabled ? "1" : "0"])?.status == 0 else {
            return "Low Power Mode could not be changed."
        }
        return PowerManagementSetting.readLowPowerMode() == enabled ? nil : "Low Power Mode did not change."
    }
}
