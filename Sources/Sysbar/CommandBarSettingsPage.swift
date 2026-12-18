import AppKit
import SwiftUI
import SysbarCore

/// The command bar: its shortcut, which of its parts are on, the apps on its quick keys, and the
/// lists the user keeps (links, snippets, aliases), each long list on a page of its own.
struct CommandBarSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var forgotten = false

    var body: some View {
        ExtensionPageScaffold(
            feature: .commandBar, preferences: preferences,
            animating: preferences.commandBarShortcut == nil
        ) {
            SettingsGroup(
                footer: L("With ⌘Space, the Command Bar takes Spotlight's shortcut, and gives it back when it is turned off or Sysbar quits. A shortcut another app already uses does not reach Sysbar.")
            ) {
                SettingsRow(title: L("Open the Command Bar")) {
                    HStack(spacing: 8) {
                        if preferences.commandBarShortcut != .commandSpace {
                            Button(L("Use ⌘Space")) { preferences.commandBarShortcut = .commandSpace }
                        }
                        ShortcutRecorder(shortcut: $preferences.commandBarShortcut, needsModifier: true)
                    }
                    .environment(\.settingsRowTitle, L("Open the Command Bar"))
                }
                RowDivider()
                SubpageRow(
                    title: L("What it finds"),
                    value: L("%@ of %@ on", "\(CommandModule.allCases.count - preferences.commandBarOffModules.count)", "\(CommandModule.allCases.count)"),
                    description: L("Choose what the Command Bar looks through.")
                ) {
                    CommandModulesList(preferences: preferences)
                }
                if preferences.commandBarShortcut != nil {
                    RowDivider()
                    SubpageRow(
                        title: L("Quick keys"),
                        value: "\(preferences.commandBarAppSlots.filter { !$0.isEmpty }.count)",
                        description: L("These hold the Command Bar shortcut's modifiers, and take the place of the characters those keys type. ⌘K on an app in the Command Bar assigns it too.")
                    ) {
                        QuickKeysList(preferences: preferences)
                    }
                }
            }

            SettingsGroup(
                title: L("Files and folders"),
                footer: L("The folder button in the Command Bar, or a search that starts with /, lists folders only. On a folder, ⌘K can search inside it, pin it, or move the Finder selection into it. Escape leaves the folder.")
            ) {
                SettingsRow(title: L("Maximum results")) {
                    HStack(spacing: 8) {
                        Text("\(preferences.commandBarFileSearch.maxResults)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Stepper(
                            L("Maximum results"),
                            value: Binding(
                                get: { preferences.commandBarFileSearch.maxResults },
                                set: { preferences.commandBarFileSearch.maxResults = CommandFileSearchSettings.clamped($0) }
                            ),
                            in: CommandFileSearchSettings.maxResultsRange
                        )
                        .labelsHidden()
                    }
                    .environment(\.settingsRowTitle, L("Maximum results"))
                }
                RowDivider()
                SettingsRow(title: L("Hide Library folders"), subtitle: L("Leave out Library folders such as ~/Library.")) {
                    RowToggle(isOn: Binding(
                        get: { preferences.commandBarFileSearch.hidesLibrary },
                        set: { preferences.commandBarFileSearch.hidesLibrary = $0 }
                    ))
                }
                RowDivider()
                SettingsRow(title: L("Hide package contents"), subtitle: L("Leave out app bundles and other packages and what is inside them.")) {
                    RowToggle(isOn: Binding(
                        get: { preferences.commandBarFileSearch.hidesPackageContents },
                        set: { preferences.commandBarFileSearch.hidesPackageContents = $0 }
                    ))
                }
            }

            SettingsGroup(title: L("Your lists")) {
                SubpageRow(
                    title: L("Web searches and links"),
                    value: "\(preferences.commandBarQuickLinks.count)",
                    description: L("Type the keyword and words to search: put {query} in the address where they go. An address without it opens by name.")
                ) {
                    QuickLinksEditor(preferences: preferences)
                }
                RowDivider()
                SubpageRow(
                    title: L("Snippets"),
                    value: "\(preferences.commandBarSnippets.count)",
                    description: L("Find a snippet by its name or keyword, and Return types it where the cursor is. {date}, {time} and {clipboard} are filled in.")
                ) {
                    SnippetsEditor(preferences: preferences)
                }
                RowDivider()
                SubpageRow(
                    title: L("Aliases"),
                    value: "\(preferences.commandBarAliases.count)",
                    description: L("A word that runs a command at once. Add one with ⌘K on a row in the Command Bar.")
                ) {
                    AliasesEditor(preferences: preferences)
                }
                RowDivider()
                SubpageRow(
                    title: L("Named ports"),
                    value: preferences.commandBarNamedPorts.isEmpty ? L("None") : "\(preferences.commandBarNamedPorts.count)",
                    description: L("A label shown beside a port in Listening Ports. Add one here or press ⌘N on a port there.")
                ) {
                    NamedPortsEditor(preferences: preferences)
                }
            }

            SettingsGroup(footer: L("Sysbar counts how often and how lately you run each command, and what you typed before, on this Mac only, to put them in order. Apps also rise with how often macOS has seen them opened.")) {
                SettingsRow(title: L("Forget what I use most")) {
                    Button(forgotten ? L("Forgotten") : L("Forget")) {
                        preferences.commandBarUsage = CommandUsage()
                        forgotten = true
                    }
                    .disabled(forgotten)
                }
            }
        }
    }
}

extension CommandModule {
    var title: String {
        switch self {
        case .apps: L("Applications")
        case .sysbar: L("Sysbar's actions")
        case .system: L("System commands")
        case .calculator: L("Calculator")
        case .units: L("Unit conversion")
        case .currency: L("Currency")
        case .timeZones: L("World clock")
        case .files: L("Files")
        case .web: L("Web search")
        case .snippets: L("Snippets")
        case .emoji: L("Emoji")
        case .processes: L("Processes")
        case .ports: L("Ports")
        case .translate: L("Translate")
        }
    }

    var detail: String {
        switch self {
        case .apps: L("Opens apps, the ones you use most first.")
        case .sysbar: L("Timers, Keep awake, Arrange, Stash, Clipboard and Settings pages. A number or “10m” starts a countdown.")
        case .system: L("Lock, sleep, dark mode, mute, empty the trash, restart.")
        case .calculator: L("“12*7+3” shows the result; Return copies it.")
        case .units: L("“10 km to mi”, “100 c in f”, “5 kg lb”.")
        case .currency: L("“100 usd to try”, or pick Currency for a converter.")
        case .timeZones: L("“time in tokyo”, “saat london”.")
        case .files: L("Files by name, from Spotlight. ⌘Return shows one in Finder.")
        case .web: L("“g swift”, “yt jazz”, “w istanbul”, and a Google search for anything else.")
        case .snippets: L("Text you keep, typed where the cursor is.")
        case .emoji: L("“:heart” types the emoji where the cursor is.")
        case .processes: L("Find a process and quit it; “kill node”.")
        case .ports: L("The ports being listened on, and quitting what holds one; “port 3000”.")
        case .translate: L("Translate text with Google Translate; “translate hello”.")
        }
    }

    var symbol: String {
        switch self {
        case .apps: "app.badge"
        case .sysbar: "gauge.with.dots.needle.33percent"
        case .system: "gearshape.2"
        case .calculator: "equal.square"
        case .units: "ruler"
        case .currency: "dollarsign.arrow.circlepath"
        case .timeZones: "globe"
        case .files: "doc.text.magnifyingglass"
        case .web: "magnifyingglass"
        case .snippets: "text.quote"
        case .emoji: "face.smiling"
        case .processes: "xmark.octagon"
        case .ports: "network"
        case .translate: "character.bubble"
        }
    }
}
