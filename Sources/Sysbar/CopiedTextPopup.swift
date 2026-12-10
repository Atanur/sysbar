import AppKit
import SwiftUI
import SysbarCore

/// The popup that drops from the notch to show a text that was copied: the Text Recognition's, and
/// Dictation's when there was no field to type into. It never takes the keyboard.
@MainActor
final class CopiedTextPopup {
    private static let size = CGSize(width: 420, height: 92)
    /// Long enough to read a sentence or two.
    private static let display: Duration = .seconds(3)

    private var popup: NotchPopup?
    private var dismissal: Task<Void, Never>?

    func show(_ text: String, background: NotchBackground) {
        close()
        let view = NSHostingView(rootView: CopiedTextView(text: text).frame(maxWidth: .infinity, maxHeight: .infinity))
        let popup = NotchPopup(content: view, label: L("Copied"))
        self.popup = popup
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        popup.present(on: screen, size: Self.size, background: background)
        announce(L("Copied"))
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: Self.display)
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    func close() {
        dismissal?.cancel()
        dismissal = nil
        popup?.dismiss()
        popup = nil
    }
}

private struct CopiedTextView: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.large)
            Text(text).lineLimit(3).truncationMode(.tail)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
