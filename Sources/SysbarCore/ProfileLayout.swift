import Foundation

/// How the top of the screen looks, as a profile sets it: where Sysbar sits, when and how its island
/// shows, and whether the apps list is there. Every field is optional; a missing one is left as it is.
/// Values are the stored names of the settings, so a name this version does not know is skipped, not
/// an error.
public struct ProfileAppearance: Codable, Equatable, Sendable {
    public var placement: String?
    public var notchDisplays: String?
    public var notchVisibility: String?
    public var notchOpening: String?
    public var notchBackground: String?
    public var notchIconStyle: String?
    public var notchIconSize: String?
    public var menuBarStyle: String?
    public var showsApps: Bool?

    public init(
        placement: String? = nil, notchDisplays: String? = nil, notchVisibility: String? = nil,
        notchOpening: String? = nil, notchBackground: String? = nil, notchIconStyle: String? = nil,
        notchIconSize: String? = nil, menuBarStyle: String? = nil, showsApps: Bool? = nil
    ) {
        self.placement = placement
        self.notchDisplays = notchDisplays
        self.notchVisibility = notchVisibility
        self.notchOpening = notchOpening
        self.notchBackground = notchBackground
        self.notchIconStyle = notchIconStyle
        self.notchIconSize = notchIconSize
        self.menuBarStyle = menuBarStyle
        self.showsApps = showsApps
    }

    /// Whether it changes nothing.
    public var isEmpty: Bool { self == ProfileAppearance() }
}

extension ProfileAction {
    /// Extensions and the look of the top of the screen go first: the keyboard light's modes do
    /// nothing while its extension is off, so the extensions must be settled before the rest.
    public var applyOrder: Int {
        switch self {
        case .extensionSet, .appearance: 0
        // The main display is chosen before the others are mirrored onto it.
        case .mirrorDisplays: 2
        default: 1
        }
    }

    /// The same action with numbers kept in range, for profiles that came from a file.
    public var clamped: ProfileAction {
        func percent(_ value: Int) -> Int { min(max(value, 0), 100) }
        switch self {
        case .keepAwakeUntil(let minute): return .keepAwakeUntil(minuteOfDay: min(max(minute, 0), 1439))
        case .keyboardLight(.on(let value)): return .keyboardLight(.on(percent: percent(value)))
        case .fan(.manual(let value)): return .fan(.manual(percent: percent(value)))
        case .volume(let value): return .volume(percent: percent(value))
        case .displayBrightness(let value): return .displayBrightness(percent: percent(value))
        default: return self
        }
    }
}

extension Profile {
    /// A copy to edit: its own id, "copy" in its name, and off, so it cannot take over from the
    /// original, whose triggers it shares.
    public func duplicated() -> Profile {
        var copy = self
        copy.id = UUID()
        copy.name = L("%@ copy", name.trimmingCharacters(in: .whitespacesAndNewlines))
        copy.isEnabled = false
        return copy
    }
}

/// Profiles to and from a file, so they can be backed up, moved to another Mac or shared. What comes
/// in is never trusted: ids are new, profiles arrive off, numbers are kept in range, and an action or
/// trigger this version does not know is dropped on its own instead of failing the whole file.
public enum ProfileExchange {
    public static let format = "sysbar-profiles"
    public static let version = 1

    public struct Imported: Equatable, Sendable {
        public var profiles: [Profile]
        /// Triggers and actions left out because this version does not know them.
        public var skippedItems: Int
        /// Shortcuts and scripts left out: a file must not be able to run anything on this Mac.
        public var skippedShortcuts: Int
    }

    public enum ImportError: Error, Equatable {
        case notAProfileFile
        case newerVersion
    }

    private struct Envelope: Encodable {
        let format = ProfileExchange.format
        let version = ProfileExchange.version
        let profiles: [Profile]
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws {
            value = try? Value(from: decoder)
        }
    }

    private struct Incoming: Decodable {
        let name: String?
        let triggers: [Lossy<ProfileTrigger>]?
        let actions: [Lossy<ProfileAction>]?
    }

    private struct IncomingFile: Decodable {
        let format: String?
        let version: Int?
        let profiles: [Incoming]?
    }

    public static func export(_ profiles: [Profile]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Envelope(profiles: profiles))
    }

    public static func importProfiles(from data: Data) throws -> Imported {
        guard let file = try? JSONDecoder().decode(IncomingFile.self, from: data),
              file.format == format, let incoming = file.profiles else { throw ImportError.notAProfileFile }
        guard (file.version ?? 0) <= version else { throw ImportError.newerVersion }
        var skippedItems = 0
        var skippedShortcuts = 0
        let profiles: [Profile] = incoming.map { entry in
            let triggers = (entry.triggers ?? []).compactMap(\.value)
            skippedItems += (entry.triggers ?? []).count - triggers.count
            let decoded = (entry.actions ?? []).compactMap(\.value)
            skippedItems += (entry.actions ?? []).count - decoded.count
            let actions = decoded.filter { action in
                switch action {
                case .runShortcut, .runScripts:
                    skippedShortcuts += 1
                    return false
                default:
                    return true
                }
            }.map(\.clamped)
            return Profile(
                name: entry.name ?? "", isEnabled: false, triggers: triggers, actions: actions
            ).normalized()
        }
        return Imported(profiles: profiles, skippedItems: skippedItems, skippedShortcuts: skippedShortcuts)
    }
}
