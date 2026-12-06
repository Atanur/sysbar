import AppKit
import ImageIO
import SwiftUI
import SysbarCore

/// Reads the text in a region of the screen. A global shortcut starts macOS's own region picker;
/// the picture is read on this Mac and deleted at once, and the text opens in a popup that drops from
/// the notch, like the Command Bar's, to correct. Return copies it and closes the popup. The popup
/// takes the keyboard without bringing Sysbar forward, so the app in front stays active.
@MainActor
final class TextRecognitionController {
    /// The popup's size: wide enough for a few lines of text, tall enough to edit them.
    private static let popupSize = CGSize(width: 460, height: 240)
    private static let askedForAccessKey = "ocrAskedForScreenAccess"

    private let preferences: Preferences
    private var popup: NotchPopup?
    private var model: TextPanelModel?
    private var recognition: Task<Void, Never>?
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
        let view = NSHostingView(rootView: TextResultView(
            model: model, onCopy: { [weak self] in self?.copyAndClose() }, onClose: { [weak self] in self?.closePanel() }
        ).frame(maxWidth: .infinity, maxHeight: .infinity))
        let popup = NotchPopup(content: view, label: L("Recognized text"))
        self.popup = popup
        // Where the pointer is, which is where the selection just ended.
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        popup.present(on: screen, size: Self.popupSize, background: preferences.notchBackground)
        popup.makeKey()

        let chosen = preferences.ocrLanguages
        recognition = Task { [weak model] in
            let result = await Task.detached(priority: .userInitiated) { () -> Result<String, Error> in
                let languages = TextRecognition.languages(chosen: chosen, supported: TextRecognition.supportedLanguages())
                return Result { try TextRecognition.recognize(in: image, languages: languages) }
            }.value
            guard !Task.isCancelled else { return }
            model?.finish(result)
        }
    }

    private func copyAndClose() {
        if let text = model?.text, !text.isEmpty {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        closePanel()
    }

    private func closePanel() {
        recognition?.cancel()
        recognition = nil
        popup?.dismiss()
        popup = nil
        model = nil
    }
}

@MainActor
final class TextPanelModel: ObservableObject {
    enum State { case reading, done, failed }

    @Published var text = ""
    @Published var state = State.reading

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

private struct TextResultView: View {
    @ObservedObject var model: TextPanelModel
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                EditableText(text: $model.text, isEditable: model.state != .reading, onCommit: onCopy, onCancel: onClose)
                    .accessibilityLabel(L("Recognized text"))
                overlay
            }
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 10) {
                Text(L("Return copies and closes. Option-Return adds a line."))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 8)
                Button(L("Copy"), action: onCopy)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.text.isEmpty)
            }
        }
        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 12)
    }

    @ViewBuilder
    private var overlay: some View {
        switch model.state {
        case .reading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("Reading text…")).foregroundStyle(.secondary)
            }
        case .done where model.text.isEmpty:
            Text(L("No text found in that area.")).foregroundStyle(.secondary).allowsHitTesting(false)
        case .failed:
            Text(L("The text could not be read.")).foregroundStyle(.secondary).allowsHitTesting(false)
        default:
            EmptyView()
        }
    }
}

/// A plain text editor where Return commits and Option-Return (or Shift-Return) adds a line.
private struct EditableText: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        guard let view = scroll.documentView as? NSTextView else { return scroll }
        view.delegate = context.coordinator
        view.font = .systemFont(ofSize: 13)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 8, height: 8)
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.string = text
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let view = scroll.documentView as? NSTextView else { return }
        view.isEditable = isEditable
        if view.string != text {
            view.string = text
            view.selectAll(nil)
            view.window?.makeFirstResponder(view)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditableText
        init(_ parent: EditableText) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                let flags = NSApp.currentEvent?.modifierFlags ?? []
                if flags.contains(.option) || flags.contains(.shift) { return false }
                parent.onCommit()
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.onCancel()
                return true
            default:
                return false
            }
        }
    }
}
