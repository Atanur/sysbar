import Foundation

/// A page of the settings window. The sidebar has five fixed rows; every extension's page opens from
/// the Extensions list and every device's from the Devices list, so the sidebar never grows.
public enum SettingsPage: Hashable, Sendable {
    case general
    /// Where Sysbar lives: titled Menu bar, Notch or Top of screen after the place it is in now.
    case notch
    case extensions, devices, about
    case system
    case fans, keepAwake, shelf, clipboard, timer, switcher, commandBar, arrange, dictation, meetings, agentUsage, textRecognition, keyboardLight, colorPicker, profiles
    /// An added extension's own page, by its id.
    case addedExtension(String)
    case thisMac
    case device(UUID)
    /// Devices found on this network and in Tailscale, opened from the Devices page's add menu.
    case findDevices

    /// The sidebar, top to bottom. It has the same rows however many extensions and devices there are.
    public static let sidebar: [SettingsPage] = [.general, .notch, .extensions, .profiles, .devices, .about]

    /// The extensions' pages, opened from the Extensions list. Profiles has a sidebar row of its own.
    public static let features: [SettingsPage] = [
        .system, .fans, .keepAwake, .shelf, .clipboard, .timer, .switcher, .commandBar, .arrange,
        .dictation, .meetings, .agentUsage, .textRecognition, .keyboardLight, .colorPicker,
    ]

    /// Where the settings window opens when no page is asked for: the first row of the sidebar.
    public static let start = SettingsPage.general

    /// Every page: the sidebar's, the extensions', this Mac and each device, and finding devices.
    public static func all(deviceIDs: [UUID]) -> [SettingsPage] {
        sidebar + features + [.thisMac] + deviceIDs.map(SettingsPage.device) + [.findDevices]
    }

    /// The sidebar row that is selected while this page shows: Extensions for an extension's page,
    /// Devices for a device's, and the page itself for a sidebar page.
    public var sidebarRow: SettingsPage {
        switch self {
        case .general, .notch, .extensions, .profiles, .devices, .about: self
        case .thisMac, .device, .findDevices: .devices
        default: .extensions
        }
    }

    /// The page its back button returns to; nil for a sidebar page, which has none.
    public var parent: SettingsPage? { sidebarRow == self ? nil : sidebarRow }

    /// The page to show: a device's page whose device has been removed goes back to the Devices list.
    public func resolved(deviceIDs: [UUID]) -> SettingsPage {
        if case .device(let id) = self, !deviceIDs.contains(id) { return .devices }
        return self
    }
}
