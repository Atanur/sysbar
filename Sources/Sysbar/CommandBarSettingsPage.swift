import AppKit
import SwiftUI
import SysbarCore

/// The command bar: whether it is on, its shortcut, which of its parts are on, the apps on its quick
/// keys, and the lists the user keeps (links, snippets, aliases).
struct CommandBarSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var forgotten = false
    @State private var editing: Editor?

    enum Editor: String, Identifiable {
        case links, snippets, aliases
        var id: String { rawValue }
    }

    var body: some View {
        SettingsPageScaffold(page: .commandBar) {
            SettingsGroup(
                footer: L("Type to search, ↑ and ↓ to choose, Return to run, ⌘K for more, Escape to close. It opens under the notch, or at the top of the screen.")
            ) {
                SettingsRow(
                    symbol: "command", title: L("Command Bar"),
                    subtitle: L("Apps, files, Sysbar's actions, system commands and tools, from one shortcut.")
                ) {
                    RowToggle(isOn: $preferences.commandBarEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Shortcut"),
                    footer: L("Click a shortcut, then press the keys. With ⌘Space, the Command Bar takes Spotlight's shortcut, and gives it back when it is turned off or Sysbar quits. A shortcut another app already uses does not reach Sysbar.")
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
                }

                modulesGroup
                quickKeysGroup

                SettingsGroup(title: L("Your lists")) {
                    SettingsRow(symbol: "link", title: L("Web searches and links"), subtitle: count(preferences.commandBarQuickLinks.count)) {
                        Button(L("Edit…")) { editing = .links }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "text.quote", title: L("Snippets"), subtitle: count(preferences.commandBarSnippets.count)) {
                        Button(L("Edit…")) { editing = .snippets }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(symbol: "character.cursor.ibeam", title: L("Aliases"), subtitle: count(preferences.commandBarAliases.count)) {
                        Button(L("Edit…")) { editing = .aliases }
                    }
                }

                SettingsGroup(footer: L("Sysbar counts how often and how lately you run each command, and what you typed before, on this Mac only, to put them in order. Apps also rise with how often macOS has seen them opened.")) {
                    SettingsRow(symbol: "arrow.counterclockwise", title: L("Forget what I use most")) {
                        Button(forgotten ? L("Forgotten") : L("Forget")) {
                            preferences.commandBarUsage = CommandUsage()
                            forgotten = true
                        }
                        .disabled(forgotten)
                    }
                }
            }
            .disabled(!preferences.commandBarEnabled)
        }
        .sheet(item: $editing) { editor in
            switch editor {
            case .links: QuickLinksSheet(links: $preferences.commandBarQuickLinks) { editing = nil }
            case .snippets: SnippetsSheet(snippets: $preferences.commandBarSnippets) { editing = nil }
            case .aliases: AliasesSheet(aliases: $preferences.commandBarAliases) { editing = nil }
            }
        }
    }

    private func count(_ value: Int) -> String? {
        value == 0 ? nil : L("%@ items", "\(value)")
    }

    private var modulesGroup: some View {
        SettingsGroup(
            title: L("What it finds"),
            footer: L("Translate sends the text to Google Translate, and Currency asks frankfurter.dev for the European Central Bank's rates, only when you use them.")
        ) {
            ForEach(Array(CommandModule.allCases.enumerated()), id: \.element) { index, module in
                if index > 0 { RowDivider(inset: 12) }
                SettingsRow(symbol: module.symbol, title: module.title, subtitle: module.detail) {
                    RowToggle(isOn: Binding(
                        get: { !preferences.commandBarOffModules.contains(module) },
                        set: { on in
                            if on { preferences.commandBarOffModules.remove(module) } else { preferences.commandBarOffModules.insert(module) }
                        }
                    ))
                }
            }
        }
    }

    private var quickKeysGroup: some View {
        let modifiers = (preferences.commandBarShortcut ?? .commandSpace).display.replacingOccurrences(of: "Space", with: "")
        return SettingsGroup(
            title: L("Quick keys"),
            footer: L("These hold the Command Bar shortcut's modifiers, and take the place of the characters those keys type. ⌘K on an app in the Command Bar assigns it too.")
        ) {
            ForEach(0..<Preferences.appSlotCount, id: \.self) { slot in
                if slot > 0 { RowDivider(inset: 12) }
                let path = preferences.commandBarAppSlots[slot]
                SettingsRow(title: "\(modifiers)\(slot + 1)", subtitle: path.isEmpty ? L("No app") : FileManager.default.displayName(atPath: path)) {
                    HStack(spacing: 8) {
                        if !path.isEmpty {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                            Button(L("Clear")) { setSlot(slot, "") }
                        }
                        Button(L("Choose…")) { choose(slot) }
                    }
                }
            }
        }
        .disabled(preferences.commandBarShortcut == nil)
    }

    private func setSlot(_ slot: Int, _ path: String) {
        var slots = preferences.commandBarAppSlots
        for index in slots.indices where !path.isEmpty && slots[index] == path { slots[index] = "" }
        slots[slot] = path
        preferences.commandBarAppSlots = slots
    }

    private func choose(_ slot: Int) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setSlot(slot, url.path)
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
