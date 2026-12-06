import SwiftUI
import SysbarCore

/// Text from screen: whether it is on, its shortcut and the languages it reads.
struct TextRecognitionSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var choosingLanguages = false

    var body: some View {
        SettingsPageScaffold(page: .textRecognition) {
            SettingsGroup(
                footer: L("The picture is read on this Mac and deleted at once; nothing is saved or sent. macOS asks you to allow Screen & System Audio Recording the first time.")
            ) {
                SettingsRow(symbol: "text.viewfinder", title: L("Text from screen"), subtitle: L("Draw a rectangle and get its text")) {
                    RowToggle(isOn: $preferences.ocrEnabled)
                }
            }

            Group {
                SettingsGroup(footer: L("Press the shortcut and draw a rectangle. The text is copied to the clipboard and shown by the notch for a moment. Without a shortcut, run it from the Command Bar.")) {
                    SettingsRow(symbol: "keyboard", title: L("Shortcut")) {
                        ShortcutRecorder(shortcut: $preferences.ocrShortcut)
                    }
                    RowDivider()
                    SettingsRow(symbol: "globe", title: L("Languages"), subtitle: languageSummary) {
                        Button(L("Choose…")) { choosingLanguages = true }
                    }
                }
            }
            .disabled(!preferences.ocrEnabled)
        }
        .sheet(isPresented: $choosingLanguages) {
            TextLanguagesSheet(preferences: preferences) { choosingLanguages = false }
        }
    }

    private var languageSummary: String {
        let supported = TextRecognition.supportedLanguages()
        let chosen = TextRecognition.languages(chosen: preferences.ocrLanguages, supported: supported)
        return chosen.isEmpty ? L("Detected automatically") : chosen.map(TextLanguagesSheet.name(of:)).joined(separator: ", ")
    }
}

/// The languages to read. Left empty, Vision detects the language of each piece of text.
struct TextLanguagesSheet: View {
    @ObservedObject var preferences: Preferences
    let onDone: () -> Void
    @State private var supported = TextRecognition.supportedLanguages()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Languages")).font(.headline)
            Toggle(L("Detect automatically"), isOn: Binding(
                get: { preferences.ocrLanguages.isEmpty },
                set: { automatic in
                    preferences.ocrLanguages = automatic ? [] : TextRecognition.suggestedLanguages(
                        preferred: Locale.preferredLanguages, supported: supported
                    )
                }
            ))
            Text(L("Choose the languages you read to make recognition more exact. Letters and symbols of every chosen language are read."))
                .font(.callout).foregroundStyle(.secondary)
            List(sortedLanguages, id: \.self) { code in
                Toggle(Self.name(of: code), isOn: Binding(
                    get: { preferences.ocrLanguages.contains(code) },
                    set: { on in
                        if on { preferences.ocrLanguages.append(code) } else { preferences.ocrLanguages.removeAll { $0 == code } }
                    }
                ))
            }
            .frame(height: 220)
            .disabled(preferences.ocrLanguages.isEmpty)
            HStack {
                Spacer()
                Button(L("Done"), action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var sortedLanguages: [String] {
        supported.sorted { Self.name(of: $0).localizedCaseInsensitiveCompare(Self.name(of: $1)) == .orderedAscending }
    }

    /// A language in the app's language, as macOS writes it ("Turkish", "Chinese, Simplified").
    static func name(of code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }
}
