import AppKit
import os
import SwiftUI
import SysbarCore

/// Translate in the command bar: the text goes to Google Translate as it is typed (after a short pause),
/// and Return copies the translation, ⌘Return types it where the cursor was.
@MainActor
final class TranslateMode: CommandMode {
    @Published var text: String { didSet { if text != oldValue { schedule() } } }
    @Published var source = "auto" { didSet { if source != oldValue { schedule() } } }
    @Published var target: String {
        didSet {
            guard target != oldValue else { return }
            preferences.commandBarTranslateTarget = target
            schedule()
        }
    }
    @Published private(set) var result = ""
    @Published private(set) var detected: String?
    @Published private(set) var isWorking = false
    @Published private(set) var failure: String?

    private let preferences: Preferences
    private var task: Task<Void, Never>?
    private static let pause: Duration = .milliseconds(350)
    private static let log = Logger(subsystem: "com.atanur.sysbar", category: "command-bar")

    init(preferences: Preferences, text: String) {
        self.preferences = preferences
        self.text = text
        target = preferences.commandBarTranslateTarget
        super.init(title: L("Translate"), symbol: "character.bubble")
    }

    override var height: CGFloat { 270 }
    override var keyHint: String { L("⇧Return starts a new line.") }

    override func start() { schedule() }

    override func handle(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event) else { return false }
        let chord = Self.chord(event)
        if chord == .shift { return false }
        guard !result.isEmpty else {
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

    func swap() {
        guard source != "auto" || detected != nil else { return }
        let from = source == "auto" ? (detected ?? target) : source
        source = target
        target = from
        if !result.isEmpty { text = result }
    }

    private func schedule() {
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
        isWorking = true
        task = Task { [weak self] in
            try? await Task.sleep(for: Self.pause)
            guard !Task.isCancelled else { return }
            let outcome = await Self.translate(input, from: from, to: to)
            guard !Task.isCancelled, let self else { return }
            self.isWorking = false
            switch outcome {
            case .success(let translation):
                // Text already in the target language goes to the next language the user reads instead.
                if from == "auto", let detected = translation.detected, detected == to,
                   let other = Self.preferred(excluding: detected) {
                    self.detected = detected
                    self.target = other
                    return
                }
                self.result = translation.text
                self.detected = translation.detected
                self.failure = nil
            case .failure:
                self.failure = L("Could not reach Google Translate. Check the connection and try again.")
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

    /// The first of the Mac's preferred languages Google has, other than `code`; English when none is.
    static func preferred(excluding code: String) -> String? {
        let codes = Locale.preferredLanguages.map(googleCode) + ["en"]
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

    /// Languages people pick most, first in the menus; the rest follow by name.
    private static let common = ["en", "tr", "de", "fr", "es", "it", "ru", "ar", "ja", "zh-CN"]

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                languageMenu(selection: $mode.source, offersDetect: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { mode.swap() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 26)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(L("Swap languages"))
                languageMenu(selection: $mode.target, offersDetect: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
        .onAppear { focused = true }
    }

    private var resultText: String {
        mode.failure ?? (mode.result.isEmpty ? L("The translation shows here.") : mode.result)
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

    private func languageMenu(selection: Binding<String>, offersDetect: Bool) -> some View {
        let rest = GoogleTranslate.languages.filter { !Self.common.contains($0) }
            .sorted { TranslateMode.name(of: $0).localizedStandardCompare(TranslateMode.name(of: $1)) == .orderedAscending }
        return Menu {
            if offersDetect {
                Button(L("Detect language")) { selection.wrappedValue = "auto" }
                Divider()
            }
            ForEach(Self.common, id: \.self) { code in Button(TranslateMode.name(of: code)) { selection.wrappedValue = code } }
            Divider()
            ForEach(rest, id: \.self) { code in Button(TranslateMode.name(of: code)) { selection.wrappedValue = code } }
        } label: {
            HStack(spacing: 6) {
                if selection.wrappedValue == "auto" { Image(systemName: "sparkles").foregroundStyle(.secondary) }
                Text(label(for: selection.wrappedValue)).font(.system(size: 13, weight: .medium))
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

    private func label(for code: String) -> String {
        guard code == "auto" else { return TranslateMode.name(of: code) }
        return mode.detected.map { L("Detected: %@", TranslateMode.name(of: $0)) } ?? L("Detect language")
    }
}
