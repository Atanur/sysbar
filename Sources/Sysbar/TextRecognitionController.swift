import AppKit
import ImageIO
import SwiftUI
import SysbarCore

/// Reads the text in a region of the screen. A global shortcut starts macOS's own region picker;
/// the picture is read on this Mac and deleted at once, and the text goes to the clipboard. A small
/// popup that drops from the notch, like the Command Bar's, shows it for a moment and goes away. It
/// never takes the keyboard, so the app in front stays active.
@MainActor
final class TextRecognitionController {
    private static let popupSize = CGSize(width: 420, height: 92)
    /// How long the copied text stays in view: only long enough to see what was copied.
    private static let copiedDisplay: Duration = .milliseconds(1200)
    /// How long a message that nothing was copied stays, which is read rather than glimpsed.
    private static let messageDisplay: Duration = .seconds(2)
    private static let askedForAccessKey = "ocrAskedForScreenAccess"

    private let preferences: Preferences
    private var popup: NotchPopup?
    private var model: TextPanelModel?
    private var recognition: Task<Void, Never>?
    /// Takes the popup away once it has been seen.
    private var dismissal: Task<Void, Never>?
    /// The region picker is open; a second press of the shortcut then does nothing.
    private var picking = false

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// The popup goes away with the feature.
    func sync() {
        if !preferences.ocrEnabled { closePanel() }
    }

    /// Lets the user draw a rectangle, then reads it.
    func start() {
        guard preferences.ocrEnabled, !picking else { return }
        guard CGPreflightScreenCaptureAccess() else { return askForScreenAccess() }
        picking = true
        Task { [weak self] in
            let image = await Self.pickRegion()
            guard let self else { return }
            picking = false
            guard let image else { return }
            show(reading: image)
        }
    }

    // MARK: Screen access

    private func askForScreenAccess() {
        // The first request is macOS's own dialog; after that it stays silent, so explain instead.
        if !UserDefaults.standard.bool(forKey: Self.askedForAccessKey) {
            UserDefaults.standard.set(true, forKey: Self.askedForAccessKey)
            CGRequestScreenCaptureAccess()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Sysbar needs to see the screen")
        alert.informativeText = L("Allow Sysbar in Privacy & Security › Screen & System Audio Recording, then try again. Nothing is saved or sent: the picture is read on this Mac and deleted.")
        alert.addButton(withTitle: L("Open System Settings"))
        alert.addButton(withTitle: L("Cancel"))
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Picking a region

    /// Runs `screencapture -i` and returns the picture, or nil when the user pressed Escape. The
    /// picture is held in memory, so the file is deleted as soon as it has been read.
    private static func pickRegion() async -> CGImage? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sysbar-ocr-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", "-x", "-t", "png", url.path]
            process.terminationHandler = { _ in continuation.resume() }
            do { try process.run() } catch { continuation.resume() }
        }
        return TextRecognition.image(contentsOf: url)
    }

    // MARK: The popup

    private func show(reading image: CGImage) {
        closePanel()
        let model = TextPanelModel()
        self.model = model
        let view = NSHostingView(rootView: TextResultView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity))
        let popup = NotchPopup(content: view, label: L("Recognized text"))
        self.popup = popup
        // Where the pointer is, which is where the selection just ended.
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        popup.present(on: screen, size: Self.popupSize, background: preferences.notchBackground)

        let chosen = preferences.ocrLanguages
        recognition = Task { [weak self, weak model] in
            let languages = TextRecognition.languages(chosen: chosen, supported: TextRecognition.supportedLanguages())
            let result: Result<String, Error>
            do {
                result = .success(try await TextRecognition.read(image, languages: languages))
            } catch {
                result = .failure(error)
            }
            guard !Task.isCancelled else { return }
            model?.finish(result)
            self?.finished(model?.state ?? .failed, text: model?.text ?? "")
        }
    }

    /// Copies what was read and shows it briefly; a message that nothing was read stays longer.
    private func finished(_ state: TextPanelModel.State, text: String) {
        let copied = state == .done && !text.isEmpty
        if copied {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            announce(L("Copied"))
        }
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: copied ? Self.copiedDisplay : Self.messageDisplay)
            guard !Task.isCancelled else { return }
            self?.closePanel()
        }
    }

    private func closePanel() {
        recognition?.cancel()
        recognition = nil
        dismissal?.cancel()
        dismissal = nil
        popup?.dismiss()
        popup = nil
        model = nil
    }
}

@MainActor
final class TextPanelModel: ObservableObject {
    enum State { case reading, done, failed }

    @Published private(set) var text = ""
    @Published private(set) var state = State.reading

    func finish(_ result: Result<String, Error>) {
        switch result {
        case .success(let value):
            text = value
            state = .done
        case .failure:
            state = .failed
        }
    }
}

/// What the popup shows: that the text is being read, the text that was copied, or why nothing was.
private struct TextResultView: View {
    @ObservedObject var model: TextPanelModel

    var body: some View {
        HStack(spacing: 10) {
            switch model.state {
            case .reading:
                ProgressView().controlSize(.small)
                Text(L("Reading text…")).foregroundStyle(.secondary)
            case .done where model.text.isEmpty:
                message(L("No text found in that area."))
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.large)
                Text(model.text).lineLimit(3).truncationMode(.tail)
            case .failed:
                message(L("The text could not be read."))
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func message(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary)
    }
}
