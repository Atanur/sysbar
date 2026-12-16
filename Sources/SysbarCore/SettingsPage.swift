import Foundation

/// A page of the settings window. Each remote device has a page of its own, so the sidebar's
/// devices section is built from the device list.
public enum SettingsPage: Hashable, Sendable {
    case thisMac
    case device(UUID)
    /// Devices found on this network and in Tailscale, opened from the devices section's add button.
    case findDevices
    case general, extensions, system, notch
    case fans, keepAwake, shelf, clipboard, timer, switcher, commandBar, arrange, dictation, meetings, agentUsage, textRecognition, keyboardLight
    case about
    /// An added extension's own page, by its id, listed while it is on.
    case addedExtension(String)

    /// Where the settings window opens when no page is asked for: the first page of the sidebar.
    public static let start = SettingsPage.general

    /// Every page, in sidebar order, with finding devices last.
    public static func all(deviceIDs: [UUID]) -> [SettingsPage] {
        SettingsSection.allCases.flatMap { $0.pages(deviceIDs: deviceIDs) } + [.findDevices]
    }

    /// Where Sysbar lives when the page's settings apply, for the pages of the two places it can live.
    public var placement: SysbarPlacement? {
        switch self {
        case .notch: .notch
        default: nil
        }
    }

    /// The page to show: a device's page whose device has been removed goes back to this Mac.
    public func resolved(deviceIDs: [UUID]) -> SettingsPage {
        if case .device(let id) = self, !deviceIDs.contains(id) { return .thisMac }
        return self
    }
}

/// A group of pages in the settings sidebar, in its order: General, About and the notch first, then
/// the extensions, and the devices it watches.
public enum SettingsSection: CaseIterable, Sendable {
    case app, features, devices

    public func pages(deviceIDs: [UUID]) -> [SettingsPage] {
        switch self {
        case .app: [.general, .about, .notch]
        case .features: [.extensions, .system, .fans, .keepAwake, .shelf, .clipboard, .timer, .switcher, .commandBar, .arrange, .dictation, .meetings, .agentUsage, .textRecognition, .keyboardLight]
        case .devices: [.thisMac] + deviceIDs.map(SettingsPage.device)
        }
    }

    /// Whether the section has a titled header that folds it away; the first stands on its own.
    public var hasHeader: Bool { self == .features || self == .devices }
}
