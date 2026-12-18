import AppKit
import SysbarCore

/// The groups the command bar's results are shown in, each under its own heading.
enum CommandSection: Equatable {
    /// What the typed text itself makes: a sum, a conversion, a time.
    case results
    case recent
    case profiles, apps, commands, extensions, snippets, files, folders, web, emoji

    var title: String {
        switch self {
        case .results: L("Results")
        case .recent: L("Recent")
        case .profiles: L("Profiles")
        case .apps: L("Applications")
        case .commands: L("Commands")
        case .extensions: L("Extensions")
        case .snippets: L("Snippets")
        case .files: L("Files")
        case .folders: L("Folders")
        case .web: L("Web")
        case .emoji: L("Emoji")
        }
    }
}

/// Something to do with a row besides running it, offered by ⌘K.
struct CommandAction: Identifiable {
    let id: String
    let title: String
    let symbol: String
    /// Shown at the row's end, for the actions that have a key of their own.
    var keys: String?
    var isOn = false
    let run: @MainActor () -> Void
}

/// One row of the command bar: what it is called, how it looks, and what Return does.
struct CommandItem: Identifiable {
    enum Icon {
        case symbol(String)
        /// The file's own icon, for apps and files.
        case file(URL)
        /// A character drawn as the icon: an emoji.
        case text(String)
    }

    enum Action {
        /// Opens an app or a file.
        case open(URL)
        case openURL(URL)
        case system(SystemCommand)
        /// Puts the text on the clipboard: a sum's result.
        case copy(String)
        /// Types the text where the cursor was: a snippet, an emoji.
        case type(@MainActor () -> String)
        /// Opens a part of the command bar that asks for more: Translate, Currency.
        case mode(@MainActor () -> CommandMode)
        /// Puts text in the search, to go on typing: "Search Emoji" types ":".
        case search(String)
        case perform(@MainActor () -> Void)
    }

    let id: String
    let title: String
    let subtitle: String
    let icon: Icon
    var keywords: [String] = []
    let action: Action
    /// Typed-in results (a sum, a countdown) are not counted: they are new each time.
    var counts = true
    /// How often the system says it is used: Spotlight's launch count, for apps.
    var popularity = 0
    /// The heading it is shown under; the controller may move it (to Recent, to Quick keys).
    var section: CommandSection = .commands
    /// The quick key (1 to 5) that opens it, shown at its end.
    var quickKey: Int?
    /// Whether it opens a folder, for the folder actions and the "Open in Finder" verb.
    var isFolder = false

    var candidate: CommandCandidate { CommandCandidate(id: id, title: title, keywords: keywords, popularity: popularity) }

    var needsConfirmation: Bool {
        if case .system(let command) = action { return command.needsConfirmation }
        return false
    }

    /// The file or app it opens, for Show in Finder and the quick keys.
    var fileURL: URL? {
        if case .open(let url) = action { return url }
        return nil
    }

    var isApp: Bool { fileURL?.pathExtension == "app" }
}

extension SystemCommand {
    var item: CommandItem {
        CommandItem(id: "system:\(rawValue)", title: title, subtitle: L("System"), icon: .symbol(symbol), keywords: keywords, action: .system(self))
    }

    private var title: String {
        switch self {
        case .lockScreen: L("Lock Screen")
        case .sleep: L("Sleep")
        case .sleepDisplays: L("Turn Off Displays")
        case .toggleDarkMode: L("Toggle Dark Mode")
        case .toggleMute: SystemVolume.isMuted == true ? L("Unmute") : L("Mute")
        case .emptyTrash: L("Empty Trash")
        case .restart: L("Restart")
        case .shutDown: L("Shut Down")
        case .logOut: L("Log Out")
        }
    }

    private var symbol: String {
        switch self {
        case .lockScreen: "lock"
        case .sleep: "moon.zzz"
        case .sleepDisplays: "display"
        case .toggleDarkMode: "circle.lefthalf.filled"
        case .toggleMute: SystemVolume.isMuted == true ? "speaker.wave.2" : "speaker.slash"
        case .emptyTrash: "trash"
        case .restart: "arrow.clockwise"
        case .shutDown: "power"
        case .logOut: "rectangle.portrait.and.arrow.right"
        }
    }

    /// Other words for it, in English and in the app's language, so either finds it.
    private var keywords: [String] {
        switch self {
        case .lockScreen: ["lock", L("Lock")]
        case .sleep: ["sleep", L("Sleep")]
        case .sleepDisplays: ["display", "screen", "monitor", L("Display")]
        case .toggleDarkMode: ["dark", "light", "appearance", L("Dark"), L("Appearance")]
        case .toggleMute: ["mute", "sound", "volume", L("Sound")]
        case .emptyTrash: ["trash", "bin", L("Trash")]
        case .restart: ["restart", "reboot"]
        case .shutDown: ["shut down", "power off", "turn off"]
        case .logOut: ["log out", "sign out"]
        }
    }
}
