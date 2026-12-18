import AppKit
import os
import SwiftUI
import SysbarCore

/// Translate in the command bar: the text goes to Google Translate as it is typed (after a short pause),
/// and Return copies the translation, ⌘Return types it where the cursor was.
@MainActor
final class TranslateMode: CommandMode {
    @Published var text: String { didSet { if text != oldValue { schedule() } } }
    @Published private(set) var source = "auto"
    @Published private(set) var target: String
    @Published private(set) var result = ""
    @Published private(set) var detected: String?
    @Published private(set) var isWorking = false
    @Published private(set) var failure: String?
    @Published private(set) var recents: TranslateRecents

    private let preferences: Preferences
    private var task: Task<Void, Never>?
    private static let pause: Duration = .milliseconds(350)
    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    init(preferences: Preferences, text: String) {
        self.preferences = preferences
        self.text = text
        let savedTarget = preferences.commandBarTranslateTarget
        target = GoogleTranslate.languages.contains(savedTarget) ? savedTarget : Preferences.defaultTranslateTarget
        recents = preferences.commandBarTranslateRecent
        super.init(title: L("Translate"), symbol: "character.bubble")
    }

    override var height: CGFloat { 270 }
    override var keyHint: String { L("⇧Return starts a new line.") }

    override func start() { schedule() }

    override func handle(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event) else { return false }
        let chord = Self.chord(event)
        if chord == .shift { return false }
        guard !result.isEmpty, failure == nil,
              TranslateDirection.isRealTranslation(source: source, target: target, detected: detected)
        else {
            NSSound.beep()
            return true
        }
        let translation = result
        close()
        if chord == .command {
            DispatchQueue.main.async { TextInserter.insert(translation) }
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(translation, forType: .string)
        }
        return true
    }

    func selectSource(_ code: String) {
        let choice = TranslateDirection.selectingSource(
            code, source: source, target: target, detected: detected, recents: recents, preferred: Self.preferredCodes
        )
        apply(choice)
        if code != "auto", choice.source == code || choice.target == code { rememberLanguage(code) }
    }

    func selectTarget(_ code: String) {
        let choice = TranslateDirection.selectingTarget(
            code, source: source, target: target, detected: detected, recents: recents, preferred: Self.preferredCodes
        )
        apply(choice)
        if code != "auto", choice.source == code || choice.target == code { rememberLanguage(code) }
    }

    func applyLastPair() {
        guard let pair = recents.lastPair else { return }
        apply(TranslateChoice(source: pair.source, target: pair.target))
    }

    func swap() {
        let choice = TranslateDirection.swapped(
            source: source, target: target, detected: detected, recents: recents, preferred: Self.preferredCodes
        )
        guard choice.swapsText else { return }
        apply(choice)
        remember(recents.recording(source: choice.source, target: choice.target))
    }

    private func apply(_ choice: TranslateChoice) {
        guard choice.source != source || choice.target != target else { return }
        let oldResult = result
        if choice.source != source { detected = nil }
        source = choice.source
        if target != choice.target {
            target = choice.target
            preferences.commandBarTranslateTarget = target
        }
        result = ""
        failure = nil
        if choice.swapsText, !oldResult.isEmpty { text = oldResult }
        schedule()
    }

    private func rememberLanguage(_ code: String) {
        remember(recents.recording(language: code))
    }

    private func remember(_ updated: TranslateRecents) {
        guard updated != recents else { return }
        recents = updated
        preferences.commandBarTranslateRecent = updated
    }

    private func schedule(attempted: Set<String> = []) {
        task?.cancel()
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            result = ""
            detected = nil
            failure = nil
            isWorking = false
            return
        }
        let from = source
        let to = target
        // Never ask for a language into itself; selecting the same language swaps instead.
        guard from == "auto" || from != to else {
            result = ""
            failure = nil
            isWorking = false
            return
        }
        isWorking = true
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            let outcome = await Self.translate(input, from: from, to: to)
            guard !Task.isCancelled, let self else { return }
            switch outcome {
            case .success(let translation):
                // Text already in the target language turns to the other language instead of copying.
                if from == "auto", let detected = translation.detected, detected == to {
                    self.detected = detected
                    if attempted.isEmpty, let other = TranslateDirection.autoFallback(
                        detected: detected, target: to, recents: self.recents,
                        preferred: Self.preferredCodes, excluding: attempted
                    ), other != to, !attempted.contains(other) {
                        self.target = other
                        self.preferences.commandBarTranslateTarget = other
                        self.result = ""
                        self.failure = nil
                        self.schedule(attempted: attempted.union([to]))
                        return
                    }
                    // No other direction to try: never show, copy or type a same-language copy.
                    self.result = ""
                    self.failure = nil
                    self.isWorking = false
                    return
                }
                guard TranslateDirection.isRealTranslation(
                    source: from, target: to, detected: translation.detected
                ) else {
                    self.result = ""
                    self.failure = nil
                    self.isWorking = false
                    return
                }
                self.result = translation.text
                self.detected = translation.detected
                self.failure = nil
                self.isWorking = false
                self.remember(self.recents.recording(source: from, target: to, detected: translation.detected))
            case .failure:
                self.result = ""
                self.failure = L("Could not reach Google Translate. Check the connection and try again.")
                self.isWorking = false
            }
        }
    }

    private struct Translation: Sendable {
        let text: String
        let detected: String?
    }

    private enum TranslateError: Error { case badAnswer, badAddress }

    private nonisolated static func translate(_ text: String, from: String, to: String) async -> Result<Translation, Error> {
        guard let url = GoogleTranslate.url(text: text, from: from, to: to) else { return .failure(TranslateError.badAddress) }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Sysbar", forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let parsed = GoogleTranslate.parse(data) else { return .failure(TranslateError.badAnswer) }
            return .success(Translation(text: parsed.text, detected: parsed.detected))
        } catch {
            if !(error is CancellationError) {
                log.error("Translate failed: \(error.localizedDescription, privacy: .public)")
            }
            return .failure(error)
        }
    }

    override func makeView() -> AnyView { AnyView(TranslateModeView(mode: self)) }

    /// The Mac's preferred languages as Google codes.
    static var preferredCodes: [String] {
        Locale.preferredLanguages.map(googleCode)
    }

    /// The first of the Mac's preferred languages Google has, other than `code`; English when none is.
    static func preferred(excluding code: String) -> String? {
        let codes = preferredCodes + ["en"]
        return codes.first { $0 != code && GoogleTranslate.languages.contains($0) }
    }

    /// A system language as Google writes it: "tr-TR" is "tr", Chinese keeps its script as a region.
    static func googleCode(_ identifier: String) -> String {
        if identifier.hasPrefix("zh-Hant") { return "zh-TW" }
        if identifier.hasPrefix("zh") { return "zh-CN" }
        return String(identifier.prefix { $0 != "-" && $0 != "_" })
    }

    /// A language's name in the app's language.
    static func name(of code: String) -> String {
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en")
        return locale.localizedString(forIdentifier: code.replacingOccurrences(of: "-", with: "_"))?.localizedCapitalized ?? code
    }
}

private struct TranslateModeView: View {
    @ObservedObject var mode: TranslateMode
    @FocusState private var focused: Bool
    @State private var hostWindow: NSWindow?

    /// Languages people pick most, first in the menus; the rest follow by name.
    private static let common = ["en", "tr", "de", "fr", "es", "it", "ru", "ar", "ja", "zh-CN"]

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                languageMenu(current: mode.source, offersDetect: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    mode.swap()
                    focusField()
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(L("Swap languages"))
                languageMenu(current: mode.target, offersDetect: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let pair = mode.recents.lastPair {
                    Button {
                        mode.applyLastPair()
                        focusField()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "clock.arrow.circlepath")
                            Text(pairLabel(pair)).lineLimit(1)
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.white.opacity(0.06)))
                    }
                    .buttonStyle(.plain)
                    .help(L("Use last pair"))
                    .accessibilityLabel(L("Use last pair"))
                }
            }
            HStack(spacing: 10) {
                pane {
                    ZStack(alignment: .topLeading) {
                        if mode.text.isEmpty {
                            Text(L("Type or paste text")).foregroundStyle(.tertiary).padding(.top, 1).padding(.leading, 5)
                        }
                        TextEditor(text: $mode.text)
                            .scrollContentBackground(.hidden)
                            .focused($focused)
                    }
                } footer: {
                    Text("\(mode.text.count)").monospacedDigit().foregroundStyle(.tertiary)
                    Spacer()
                    if !mode.text.isEmpty {
                        Button { mode.text = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help(L("Clear"))
                    }
                }
                pane {
                    ScrollView {
                        Text(resultText)
                            .foregroundStyle(mode.failure != nil || mode.result.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 5)
                    }
                    .overlay(alignment: .topTrailing) {
                        if mode.isWorking { ProgressView().controlSize(.small) }
                    }
                } footer: {
                    Spacer()
                    KeyCap(text: "↩")
                    Text(L("Copy")).foregroundStyle(.secondary)
                    KeyCap(text: "⌘↩")
                    Text(L("Type")).foregroundStyle(.secondary)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(mode.result.isEmpty ? 0 : 0.08))
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(WindowReader { hostWindow = $0 })
        .onAppear { focusField() }
        .onChange(of: hostWindow) { _, window in
            if window != nil { focusField() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            guard let window = note.object as? NSWindow, window === hostWindow else { return }
            focusField()
        }
    }

    private var resultText: String {
        mode.failure ?? (mode.result.isEmpty ? L("The translation shows here.") : mode.result)
    }

    /// The text box is focused a moment after it appears: a focus asked for in the same update is dropped,
    /// and the non-activating panel may become key only after the first layout. Asking AppKit directly
    /// as well makes sure the caret shows and typing or pasting works at once.
    private func focusField() {
        DispatchQueue.main.async {
            focused = true
            DispatchQueue.main.async {
                guard let window = hostWindow, let editor = Self.editableTextView(in: window.contentView) else { return }
                if window.firstResponder !== editor { window.makeFirstResponder(editor) }
            }
        }
    }

    private static func editableTextView(in view: NSView?) -> NSTextView? {
        guard let view else { return nil }
        if let editor = view as? NSTextView, editor.isEditable, editor.isSelectable,
           !editor.isHiddenOrHasHiddenAncestor {
            return editor
        }
        for subview in view.subviews {
            if let found = editableTextView(in: subview) { return found }
        }
        return nil
    }

    /// A box for one side: its text, and a line of small things under it.
    private func pane<Content: View, Footer: View>(
        @ViewBuilder _ content: () -> Content, @ViewBuilder footer: () -> Footer
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            content()
                .font(.system(size: 15))
                .frame(maxHeight: .infinity, alignment: .topLeading)
            HStack(spacing: 6) { footer() }
                .font(.caption)
                .frame(height: 18)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }

    private func languageMenu(current: String, offersDetect: Bool) -> some View {
        let rest = GoogleTranslate.languages.filter { !Self.common.contains($0) }
            .sorted { TranslateMode.name(of: $0).localizedStandardCompare(TranslateMode.name(of: $1)) == .orderedAscending }
        return Menu {
            if offersDetect {
                Button(L("Detect language")) { pick("auto", isSource: true) }
                Divider()
            }
            if !mode.recents.isEmpty {
                Section(L("Recent")) {
                    ForEach(mode.recents.languages, id: \.self) { code in
                        Button(TranslateMode.name(of: code)) { pick(code, isSource: offersDetect) }
                    }
                }
                Divider()
            }
            ForEach(Self.common, id: \.self) { code in
                Button(TranslateMode.name(of: code)) { pick(code, isSource: offersDetect) }
            }
            Divider()
            ForEach(rest, id: \.self) { code in
                Button(TranslateMode.name(of: code)) { pick(code, isSource: offersDetect) }
            }
        } label: {
            HStack(spacing: 6) {
                if current == "auto" { Image(systemName: "sparkles").foregroundStyle(.secondary) }
                Text(label(for: current)).font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func pick(_ code: String, isSource: Bool) {
        if isSource {
            mode.selectSource(code)
        } else {
            mode.selectTarget(code)
        }
        focusField()
    }

    private func pairLabel(_ pair: TranslatePair) -> String {
        let from = pair.source == "auto" ? L("Detect language") : TranslateMode.name(of: pair.source)
        return "\(from) → \(TranslateMode.name(of: pair.target))"
    }

    private func label(for code: String) -> String {
        guard code == "auto" else { return TranslateMode.name(of: code) }
        return mode.detected.map { L("Detected: %@", TranslateMode.name(of: $0)) } ?? L("Detect language")
    }
}

/// Reports the hosting window once SwiftUI puts the view in one, so it can be made key or focused.
private struct WindowReader: NSViewRepresentable {
    let onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> WindowReporterView {
        let view = WindowReporterView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ nsView: WindowReporterView, context: Context) {
        nsView.onChange = onChange
    }
}

private final class WindowReporterView: NSView {
    var onChange: ((NSWindow?) -> Void)?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let window = self.window
        DispatchQueue.main.async { [weak self] in
            self?.onChange?(window)
        }
    }
}
