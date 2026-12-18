import AppKit
import SwiftUI
import SysbarCore

/// A part of the command bar that asks for more than a name: Translate, Currency, the process and port
/// lists, naming an alias. It takes the bar's place under the search line until Escape goes back.
@MainActor
class CommandMode: ObservableObject {
    let title: String
    let symbol: String
    /// The bar closes, after the mode has done its work.
    var close: () -> Void = {}
    /// Back to the search, keeping the bar open.
    var back: () -> Void = {}

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    /// The height of the mode's own part of the bar.
    var height: CGFloat { 220 }

    /// Answers Return, the arrows and the like; false leaves the key to the focused field.
    func handle(_ event: NSEvent) -> Bool { false }

    /// Escape inside the mode: a panel or an editor can close before Escape leaves the mode.
    func handleEscape() -> Bool { false }

    func makeView() -> AnyView { AnyView(EmptyView()) }

    /// Called once it is on screen, to load what it shows.
    func start() {}

    /// A short line under the mode saying what the keys do.
    var keyHint: String { "" }

    static func chord(_ event: NSEvent) -> NSEvent.ModifierFlags {
        event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
    }

    static func isReturn(_ event: NSEvent) -> Bool { event.keyCode == 36 || event.keyCode == 76 }
}

/// Names a word that reaches a command at once.
@MainActor
final class AliasMode: CommandMode {
    @Published var alias = ""
    private let preferences: Preferences
    private let commandID: String
    let commandTitle: String

    init(preferences: Preferences, commandID: String, commandTitle: String) {
        self.preferences = preferences
        self.commandID = commandID
        self.commandTitle = commandTitle
        super.init(title: L("Alias"), symbol: "character.cursor.ibeam")
        alias = preferences.commandBarAliases.first { $0.value == commandID }?.key ?? ""
    }

    override var height: CGFloat { 96 }
    override var keyHint: String { L("Return saves the alias. Leave it empty to remove it.") }

    override func handle(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event) else { return false }
        var aliases = preferences.commandBarAliases.filter { $0.value != commandID }
        let word = alias.trimmingCharacters(in: .whitespaces)
        if !word.isEmpty { aliases[word] = commandID }
        preferences.commandBarAliases = aliases
        back()
        return true
    }

    override func makeView() -> AnyView { AnyView(AliasModeView(mode: self)) }
}

private struct AliasModeView: View {
    @ObservedObject var mode: AliasMode
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Typing this word runs %@ first.", mode.commandTitle)).foregroundStyle(.secondary)
            TextField(L("Alias"), text: $mode.alias)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
        }
        .padding(16)
        .onAppear { focused = true }
    }
}
