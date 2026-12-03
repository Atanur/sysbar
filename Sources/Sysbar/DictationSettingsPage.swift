import AppKit
import SwiftUI
import SysbarCore

/// Dictation: whether it is on, its shortcut and how it records, the language spoken, the speech
/// models with how well and how fast each does in that language, and the permissions it needs.
struct DictationSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var models: DictationModelStore
    @State private var microphoneAllowed = DictationRecorder.isAllowed
    @State private var showsLanguages = false

    var body: some View {
        SettingsPageScaffold(page: .dictation) {
            SettingsGroup(
                footer: L("Everything is heard and written on this Mac: nothing you say leaves it.")
            ) {
                SettingsRow(
                    symbol: "mic", title: L("Dictation"),
                    subtitle: L("Hold the shortcut and speak; let go and the words are typed into the text field you are in.")
                ) {
                    RowToggle(isOn: $preferences.dictationEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Shortcut"),
                    footer: L("Hold, to record while the keys are down. Press, to start with one press and stop with the next. Escape throws a recording away.")
                ) {
                    SettingsRow(title: L("Start dictating")) {
                        HStack(spacing: 8) {
                            if preferences.dictationTrigger != .standard {
                                Button(L("Use fn⇧")) { preferences.dictationTrigger = .standard }
                            }
                            DictationTriggerRecorder(trigger: $preferences.dictationTrigger)
                        }
                    }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Mode")) {
                        Picker(L("Mode"), selection: $preferences.dictationMode) {
                            Text(L("Hold")).tag(DictationMode.hold)
                            Text(L("Press")).tag(DictationMode.toggle)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                    RowDivider(inset: 12)
                    SettingsRow(title: L("Sounds")) {
                        RowToggle(isOn: $preferences.dictationSounds)
                    }
                    RowDivider(inset: 12)
                    SettingsRow(
                        title: L("Other sounds while recording"),
                        subtitle: L("So music does not talk over you, and the microphone does not hear the speakers.")
                    ) {
                        Picker(L("Other sounds while recording"), selection: $preferences.dictationQuiet) {
                            Text(L("Leave")).tag(DictationQuiet.off)
                            Text(L("Turn down")).tag(DictationQuiet.lower)
                            Text(L("Mute")).tag(DictationQuiet.mute)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                }

                SettingsGroup(
                    title: L("Language"),
                    footer: L("Choosing the language you speak is faster and more accurate than letting the model tell.")
                ) {
                    SettingsRow(symbol: "globe", title: L("Spoken language")) {
                        Picker(L("Spoken language"), selection: $preferences.dictationLanguage) {
                            Text(L("Detect automatically")).tag("")
                            Divider()
                            ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                }

                SettingsGroup(
                    title: L("Style"),
                    footer: L("The words stay as you said them; the style only changes the capitals and the punctuation.")
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker(L("Style"), selection: $preferences.dictationStyle) {
                            ForEach(DictationStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        Text(preferences.dictationStyle.usage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(preferences.dictationStyle.apply(to: L("Hey, are you free for lunch tomorrow? Let me know."), language: Self.appLanguage))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.5)))
                            .accessibilityLabel(L("Example"))
                            .accessibilityValue(preferences.dictationStyle.apply(to: L("Hey, are you free for lunch tomorrow? Let me know."), language: Self.appLanguage))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }

                DictationVocabularyGroup(preferences: preferences)

                SettingsGroup(title: L("Model"), footer: modelFooter) {
                    ForEach(Array(DictationCatalog.models.enumerated()), id: \.element.id) { index, model in
                        if index > 0 { RowDivider(inset: 12) }
                        DictationModelRow(
                            model: model, language: ratedLanguage, store: models,
                            isChosen: preferences.dictationModel == model.id,
                            onChoose: { preferences.dictationModel = model.id }
                        )
                    }
                    RowDivider(inset: 12)
                    DisclosureGroup(isExpanded: $showsLanguages) {
                        DictationLanguageTable(chosen: ratedLanguage)
                            .padding(.top, 6)
                    } label: {
                        Text(L("Errors by language"))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }

                SettingsGroup(title: L("Permission"), footer: L("The microphone records what you say; Accessibility lets Sysbar type it into other apps.")) {
                    SettingsRow(symbol: "mic", title: L("Microphone")) {
                        if microphoneAllowed {
                            Label(L("Allowed"), systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                        } else {
                            Button(L("Allow…"), action: askForMicrophone)
                        }
                    }
                }
                AccessibilityPermissionGroup(title: nil, footer: L("Without it, what you say is left on the clipboard to paste."))
            }
            .disabled(!preferences.dictationEnabled)
        }
        .task {
            while !Task.isCancelled {
                microphoneAllowed = DictationRecorder.isAllowed
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// The language the ratings are shown for: the one chosen, or with automatic detection the Mac's own,
    /// or English.
    private var ratedLanguage: String {
        if !preferences.dictationLanguage.isEmpty { return preferences.dictationLanguage }
        let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        return DictationCatalog.ratedLanguages.contains(code) ? code : "en"
    }

    private var modelFooter: String {
        L("Accuracy and speed are for %@. Errors are the share of words a model gets wrong in a standard test; the models are downloaded once and kept on this Mac.", Self.name(of: ratedLanguage))
    }

    private func askForMicrophone() {
        Task {
            if await DictationRecorder.requestAccess() == false,
               let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                NSWorkspace.shared.open(url)
            }
            microphoneAllowed = DictationRecorder.isAllowed
        }
    }

    /// The language Sysbar shows itself in, for the example's lowercase.
    static var appLanguage: String? { Bundle.main.preferredLocalizations.first.map { String($0.prefix(2)) } }

    static func name(of code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code)?.localizedCapitalized ?? code
    }

    /// The rated languages by name, in the order of the current language's alphabet.
    static var languages: [(code: String, name: String)] {
        DictationCatalog.ratedLanguages.map { ($0, name(of: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension DictationStyle {
    /// Named for where it fits.
    var title: String {
        switch self {
        case .formal: L("Writing")
        case .casual: L("Messages")
        case .veryCasual: L("Chat")
        case .excited: L("Cheerful")
        }
    }

    var usage: String {
        switch self {
        case .formal: L("For email and documents: capitals and full punctuation.")
        case .casual: L("For work messages: capitals, without the full stop at the end.")
        case .veryCasual: L("For quick chats with friends: no capitals and no full stop.")
        case .excited: L("When it should sound upbeat: an exclamation mark at the end.")
        }
    }
}

/// One model: a tile, its name and what it is good for, how well and how fast it does in the chosen
/// language and how big it is, and what can be done with it here. The model in use is tinted.
private struct DictationModelRow: View {
    let model: DictationModel
    let language: String
    @ObservedObject var store: DictationModelStore
    let isChosen: Bool
    let onChoose: () -> Void

    var body: some View {
        let installed = store.isInstalled(model)
        let inUse = isChosen && installed
        HStack(alignment: .center, spacing: 12) {
            tile(inUse: inUse)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(model.name).fontWeight(.medium).lineLimit(1).fixedSize()
                    if model.id == DictationCatalog.recommended {
                        Text(L("Recommended"))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tint)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                    }
                }
                Text(tagline).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    DictationStat {
                        DictationMeter(title: L("Accuracy"), level: model.accuracy(for: language) ?? 0)
                        if let error = model.error(for: language) {
                            Text(error.formatted(.number.precision(.fractionLength(1))) + "%")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .help(model.error(for: language).map {
                        L("%@%% of words wrong", $0.formatted(.number.precision(.fractionLength(1))))
                    } ?? "")
                    DictationStat { DictationMeter(title: L("Speed"), level: model.speedLevel) }
                    DictationStat {
                        Image(systemName: "internaldrive").foregroundStyle(.secondary)
                        Text(ByteCountFormatter.string(fromByteCount: model.bytes, countStyle: .file)).foregroundStyle(.secondary)
                    }
                }
                if let progress = store.progress[model.id] {
                    HStack(spacing: 8) {
                        ProgressView(value: progress).controlSize(.small)
                        Text(progress.formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 260)
                }
                if let failure = store.failures[model.id] {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.red)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            actions(installed: installed, inUse: inUse)
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(inUse ? Color.accentColor.opacity(0.07) : .clear)
                .padding(4)
        )
        .contentShape(Rectangle())
        .onTapGesture { if installed { onChoose() } }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(inUse ? .isSelected : [])
    }

    /// What the model is for, against the other two.
    private var tagline: String {
        switch model.id {
        case "whisper-base": L("Tiny and very fast, best for English")
        case "whisper-small": L("The fastest and the smallest, with more mistakes")
        case "whisper-medium": L("More accurate than Small, and a little quicker than Turbo")
        case "whisper-large-v3-turbo-compact": L("Turbo in a smaller download, nearly as accurate")
        case "whisper-large-v3-turbo": L("The best balance of accuracy and speed")
        default: L("The most accurate, and the slowest")
        }
    }

    /// A rounded tile with a waveform, filled with the accent for the model in use, a check on its corner.
    private func tile(inUse: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(inUse ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
            .frame(width: 36, height: 36)
            .overlay {
                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(inUse ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func actions(installed: Bool, inUse: Bool) -> some View {
        if store.isDownloading(model) {
            Button(L("Cancel")) { store.cancel(model) }
        } else if installed {
            HStack(spacing: 10) {
                if inUse {
                    Label(L("In use"), systemImage: "checkmark.circle.fill")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.tint)
                } else {
                    Button(L("Use"), action: onChoose)
                }
                Button { store.delete(model) } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(L("Delete"))
                .accessibilityLabel(L("Delete"))
            }
        } else {
            Button { store.download(model) } label: {
                Label(L("Download"), systemImage: "arrow.down.circle")
            }
        }
    }
}

/// A small rounded chip holding one fact about a model.
private struct DictationStat<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 5) { content }
            .font(.caption)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary.opacity(0.6)))
    }
}

/// Five small bars, as many lit as the level.
private struct DictationMeter: View {
    let title: String
    let level: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { step in
                    Capsule()
                        .fill(step <= level ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                        .frame(width: 4, height: 9)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(title)
        .accessibilityValue("\(level)/5")
    }
}

/// Each model's error rate in every rated language, the chosen one first.
private struct DictationLanguageTable: View {
    let chosen: String

    var body: some View {
        let languages = [chosen] + DictationSettingsPage.languages.map(\.code).filter { $0 != chosen }
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
            GridRow {
                Text(L("Language")).font(.caption.weight(.semibold))
                ForEach(DictationCatalog.models) { model in
                    Text(model.name.replacingOccurrences(of: "Whisper ", with: ""))
                        .font(.caption.weight(.semibold))
                        .gridColumnAlignment(.trailing)
                }
            }
            Divider()
            ForEach(languages, id: \.self) { code in
                GridRow {
                    Text(DictationSettingsPage.name(of: code))
                        .font(.caption)
                        .fontWeight(code == chosen ? .semibold : .regular)
                    ForEach(DictationCatalog.models) { model in
                        Text(model.error(for: code).map { "\($0.formatted(.number.precision(.fractionLength(1))))%" } ?? "–")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

/// Records Dictation's shortcut: hold two or more of fn ⌃ ⌥ ⇧ ⌘ and let go, or press a key with
/// ⌃, ⌥ or ⌘. Escape cancels.
struct DictationTriggerRecorder: View {
    @Binding var trigger: DictationTrigger
    @State private var recording = false
    /// The most modifiers held at once in this try.
    @State private var held: NSEvent.ModifierFlags = []
    @State private var monitor: Any?
    private static let modifiers: NSEvent.ModifierFlags = [.function, .command, .option, .control, .shift]

    var body: some View {
        Button(recording ? (held.isEmpty ? L("Hold keys…") : Self.text(held)) : trigger.display) {
            recording ? stop() : start()
        }
        .monospacedDigit()
        .accessibilityLabel(L("Start dictating"))
        .accessibilityValue(trigger.display)
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        held = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        recording = false
        held = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(Self.modifiers)
        if event.type == .keyDown {
            if event.keyCode == 53 { return stop() }
            // The arrow and function keys carry fn by themselves; it is not part of the shortcut then.
            let typed = flags.subtracting(.function)
            guard !typed.intersection([.command, .option, .control]).isEmpty else { return NSSound.beep() }
            trigger = DictationTrigger(key: KeyShortcut(keyCode: event.keyCode, modifiers: typed.rawValue, key: ShortcutRecorder.name(of: event)))
            return stop()
        }
        if flags.isEmpty {
            guard let recorded = DictationTrigger(modifiers: held.rawValue) else {
                held = []
                return NSSound.beep()
            }
            trigger = recorded
            stop()
        } else {
            held.formUnion(flags)
        }
    }

    /// The keys held so far, written as the shortcut would be.
    private static func text(_ flags: NSEvent.ModifierFlags) -> String {
        let symbols = KeyShortcut(keyCode: 0, modifiers: flags.subtracting(.function).rawValue, key: "").display
        return (flags.contains(.function) ? "fn" : "") + symbols
    }
}
