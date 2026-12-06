import AppKit
import ImageIO
import SwiftUI
import SysbarCore

/// Reads the text in a region of the screen. A global shortcut starts macOS's own region picker;
/// the picture is read on this Mac and deleted at once, and the text opens in a small panel to
/// correct. Return copies it and closes the panel.
@MainActor
final class TextRecognitionController: NSObject, NSWindowDelegate {
    private let preferences: Preferences
    private var panel: NSPanel?
    private var model: TextPanelModel?
    private var recognition: Task<Void, Never>?
    /// The region picker is open; a second press of the shortcut then does nothing.
    private var picking = false
    /// The app that was in front before the panel, which gets focus back when the panel closes.
    private var previousApp: NSRunningApplication?

    private static let askedForAccessKey = "ocrAskedForScreenAccess"

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// The panel goes away with the feature.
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
    /// file is deleted as soon as it has been read.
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
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: The panel

    private func show(reading image: CGImage) {
        closePanel()
        let model = TextPanelModel()
        self.model = model
        previousApp = NSWorkspace.shared.frontmostApplication.flatMap {
            $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : $0
        }
        let panel = TextResultPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 260),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered, defer: false
        )
        panel.title = L("Recognized text")
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.minSize = NSSize(width: 300, height: 160)
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: TextResultView(
            model: model, onCopy: { [weak self] in self?.copyAndClose() }, onClose: { [weak self] in self?.closePanel() }
        ))
        panel.setFrameOrigin(Self.origin(for: panel.frame.size))
        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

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

    /// Below and to the right of the pointer, where the selection just ended, kept on that screen.
    private static func origin(for size: NSSize) -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = mouse.x + 12
        var y = mouse.y - size.height - 12
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        return NSPoint(x: x, y: y)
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
        guard let panel else { return }
        panel.delegate = nil
        panel.close()
        self.panel = nil
        model = nil
        previousApp?.activate()
        previousApp = nil
    }

    func windowWillClose(_ notification: Notification) {
        recognition?.cancel()
        recognition = nil
        panel?.delegate = nil
        panel = nil
        model = nil
        previousApp?.activate()
        previousApp = nil
    }
}

/// A panel that takes keyboard focus even though it is a utility window.
private final class TextResultPanel: NSPanel {
    override var canBecomeKey: Bool { true }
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
        VStack(spacing: 0) {
            ZStack {
                EditableText(text: $model.text, isEditable: model.state != .reading, onCommit: onCopy, onCancel: onClose)
                    .accessibilityLabel(L("Recognized text"))
                overlay
            }
            Divider()
            HStack(spacing: 10) {
                Text(L("Return copies and closes. Option-Return adds a line."))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 8)
                Button(L("Copy"), action: onCopy)
                    .disabled(model.text.isEmpty)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
        }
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
