import AppKit
import CoreGraphics
import SwiftUI
import SysbarCore

/// Text from screen: its shortcut and the languages it reads, and a notice while it cannot see the screen.
struct TextRecognitionSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var canSeeScreen = CGPreflightScreenCaptureAccess()

    var body: some View {
        ExtensionPageScaffold(feature: .textRecognition, preferences: preferences, animating: canSeeScreen) {
            if !canSeeScreen {
                SettingsNotice(message: L("Text from screen needs Screen & System Audio Recording to see what you draw.")) {
                    Button(L("Allow…"), action: askForScreenAccess)
                }
            }
        } content: {
            SettingsGroup(footer: L("The picture is read on this Mac and deleted at once; nothing is saved or sent.")) {
                SettingsRow(title: L("Shortcut"), subtitle: L("Press it, then draw a rectangle. Without one, use the Command Bar.")) {
                    ShortcutRecorder(shortcut: $preferences.ocrShortcut)
                }
                RowDivider()
                SubpageRow(
                    title: L("Languages"), value: languageSummary,
                    description: L("Choose the languages you read to make recognition more exact. Letters and symbols of every chosen language are read.")
                ) {
                    TextLanguagesList(preferences: preferences)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                canSeeScreen = CGPreflightScreenCaptureAccess()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var languageSummary: String {
        let supported = TextRecognition.supportedLanguages()
        let chosen = TextRecognition.languages(chosen: preferences.ocrLanguages, supported: supported)
        return chosen.isEmpty ? L("Detected automatically") : chosen.map(TextLanguagesList.name(of:)).joined(separator: ", ")
    }

    private func askForScreenAccess() {
        if !CGRequestScreenCaptureAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// The languages to read. Left empty, Vision detects the language of each piece of text.
struct TextLanguagesList: View {
    @ObservedObject var preferences: Preferences
    @State private var supported = TextRecognition.supportedLanguages()

    var body: some View {
        SettingsGroup {
            SettingsRow(title: L("Detect automatically")) {
                RowToggle(isOn: Binding(
                    get: { preferences.ocrLanguages.isEmpty },
                    set: { automatic in
                        preferences.ocrLanguages = automatic ? [] : TextRecognition.suggestedLanguages(
                            preferred: Locale.preferredLanguages, supported: supported
                        )
                    }
                ))
            }
        }
        if !preferences.ocrLanguages.isEmpty {
            SettingsGroup {
                ForEach(Array(sortedLanguages.enumerated()), id: \.element) { index, code in
                    if index > 0 { RowDivider() }
                    SettingsRow(title: Self.name(of: code)) {
                        RowToggle(isOn: Binding(
                            get: { preferences.ocrLanguages.contains(code) },
                            set: { on in
                                if on { preferences.ocrLanguages.append(code) } else { preferences.ocrLanguages.removeAll { $0 == code } }
                            }
                        ))
                    }
                }
            }
        }
    }

    private var sortedLanguages: [String] {
        supported.sorted { Self.name(of: $0).localizedCaseInsensitiveCompare(Self.name(of: $1)) == .orderedAscending }
    }

    /// A language in the app's language, as macOS writes it ("Turkish", "Chinese, Simplified").
    static func name(of code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }
}
