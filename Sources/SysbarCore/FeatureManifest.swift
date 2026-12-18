import Foundation

/// One of Sysbar's own features, as the Extensions page lists it. Each will become a module that can
/// be installed and removed on its own; for now each is built in and turned on and off.
public enum FeatureID: String, CaseIterable, Sendable {
    case system, fans, keepAwake, stash, clipboard, timers, switcher, commandBar, arrange, dictation, meetings, agentUsage, textRecognition, keyboardLight, profiles, devices

    /// What the feature uses beyond Sysbar itself, in the order the list shows it.
    public var uses: [FeatureUse] {
        switch self {
        case .system, .timers:
            []
        case .keyboardLight:
            [FeatureUse(.accessibility, L("Typing glow: sees that a key was pressed in any app, never which one"), isOptional: true)]
        case .fans:
            [FeatureUse(.privilegedHelper, L("Sets the fans' speeds, through a helper that runs as administrator"))]
        case .keepAwake:
            [
                FeatureUse(.privilegedHelper, L("Keeps a Mac awake with its lid closed"), isOptional: true),
                FeatureUse(.accessibility, L("Moves the pointer now and then, so apps don't show you as away"), isOptional: true),
            ]
        case .stash:
            [FeatureUse(.files, L("Holds the files you drop on it, in a folder you choose"))]
        case .clipboard:
            [FeatureUse(.clipboard, L("Keeps what you copy, on this Mac only"))]
        case .switcher:
            [
                FeatureUse(.accessibility, L("Lists, raises, closes and hides windows")),
                FeatureUse(.screenRecording, L("Shows a picture of each window"), isOptional: true),
            ]
        case .commandBar:
            [
                FeatureUse(.accessibility, L("Types snippets, emoji and translations where you are"), isOptional: true),
                FeatureUse(.files, L("Finds files in your home folder")),
                FeatureUse(.internet, L("Fetches exchange rates and translations"), isOptional: true),
                FeatureUse(.automation, L("Empties the Trash, restarts, shuts down and logs out"), isOptional: true),
            ]
        case .arrange:
            [FeatureUse(.accessibility, L("Moves and sizes windows"))]
        case .dictation:
            [
                FeatureUse(.microphone, L("Hears what you say, only while you dictate")),
                FeatureUse(.accessibility, L("Types the words where you are")),
                FeatureUse(.internet, L("Downloads the speech model once; listening stays on this Mac")),
            ]
        case .meetings:
            [
                FeatureUse(.microphone, L("Records your side of a call")),
                FeatureUse(.systemAudio, L("Records the others on a call")),
                FeatureUse(.internet, L("Downloads the speech model once; calls stay on this Mac")),
            ]
        case .agentUsage:
            [
                FeatureUse(.runsCommands, L("Runs your own claude, agy, gh and opencode commands in the background to read their limits and use. For Copilot, gh asks a GitHub address that GitHub doesn't document"), isOptional: true),
                FeatureUse(.files, L("Reads Codex's newest session file for its limits, and looks for each tool's folder"), isOptional: true),
                FeatureUse(.savedKeys, L("Only if you turn it on: reads the OpenCode Go key from OpenCode's own file and sends it to opencode.ai alone, to ask how much of your Go limits is used"), isOptional: true),
            ]
        case .profiles:
            [
                FeatureUse(.privilegedHelper, L("Keeps a Mac awake with its lid closed"), isOptional: true),
                FeatureUse(.runsCommands, L("Runs a shortcut you name when a profile turns on"), isOptional: true),
            ]
        case .textRecognition:
            [FeatureUse(.screenRecording, L("Sees the region you draw, only to read its text; nothing is saved or sent"))]
        case .devices:
            [
                FeatureUse(.localNetwork, L("Finds Macs on this network")),
                FeatureUse(.internet, L("Connects to your machines over SSH")),
            ]
        }
    }

    /// The settings page that holds the feature's settings.
    public var settingsPage: SettingsPage {
        switch self {
        case .system: .system
        case .fans: .fans
        case .keepAwake: .keepAwake
        case .stash: .shelf
        case .clipboard: .clipboard
        case .timers: .timer
        case .switcher: .switcher
        case .commandBar: .commandBar
        case .arrange: .arrange
        case .dictation: .dictation
        case .meetings: .meetings
        case .agentUsage: .agentUsage
        case .textRecognition: .textRecognition
        case .keyboardLight: .keyboardLight
        case .profiles: .profiles
        case .devices: .thisMac
        }
    }

    /// The feature can't be turned off: devices are on while there are any. Monitoring has a switch
    /// of its own, like every other extension.
    public var isAlwaysOn: Bool { self == .devices }

    /// The accesses the feature has to be given to work, with every optional one left out.
    public var requiredAccess: [FeatureAccess] { uses.filter { !$0.isOptional }.map(\.access) }
}

/// A kind of access a feature can use. Some are permissions macOS grants and Sysbar can read back;
/// the rest are only said, so you know what a feature does with what.
public enum FeatureAccess: String, CaseIterable, Sendable {
    case accessibility, screenRecording, microphone, systemAudio, automation, localNetwork
    case privilegedHelper, clipboard, files, internet
    /// Runs one of the user's own programs, such as a coding tool's command, to ask it something.
    case runsCommands
    /// Reads a key or token another app saved, to ask that app's service something on the user's behalf.
    case savedKeys

    /// Access to what you do, say, see or type, or to the Mac as administrator. The list shows these
    /// in colour, the others in grey.
    public var isSensitive: Bool {
        switch self {
        case .accessibility, .screenRecording, .microphone, .systemAudio, .privilegedHelper, .clipboard, .runsCommands, .savedKeys: true
        case .automation, .localNetwork, .files, .internet: false
        }
    }
}

/// One thing a feature uses, and what for.
public struct FeatureUse: Hashable, Sendable {
    public let access: FeatureAccess
    public let reason: String
    /// The feature works without it; only the part the reason names needs it.
    public let isOptional: Bool

    public init(_ access: FeatureAccess, _ reason: String, isOptional: Bool = false) {
        self.access = access
        self.reason = reason
        self.isOptional = isOptional
    }
}

/// Whether a feature has the access it uses.
public enum FeatureAccessState: Sendable, Equatable {
    case granted
    /// macOS hasn't given it yet, so the part that needs it won't work.
    case missing
    /// A permission macOS doesn't let Sysbar read back.
    case unknown
    /// Not a permission: nothing to grant.
    case disclosed
}
