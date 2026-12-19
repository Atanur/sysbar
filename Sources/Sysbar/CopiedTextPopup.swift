import AppKit
import SwiftUI
import SysbarCore

/// The popup that drops from the notch to show a text that was copied: the Text Recognition's, and
/// Dictation's when there was no field to type into. It never takes the keyboard.
@MainActor
final class CopiedTextPopup {
    private static let size = CGSize(width: 420, height: 92)
    private static let sizeWithFormats = CGSize(width: 420, height: 128)
    /// Long enough to read a sentence or two.
    private static let display: Duration = .seconds(3)

    private var popup: NotchPopup?
    private var dismissal: Task<Void, Never>?

    /// `formats`, when given, are shown as chips under the text; clicking one calls `choose` with it.
    func show(
        _ text: String, background: NotchBackground,
        formats: [(title: String, isSelected: Bool, choose: () -> Void)] = []
    ) {
        close()
        let view = NSHostingView(
            rootView: CopiedTextView(text: text, formats: formats).frame(maxWidth: .infinity, maxHeight: .infinity)
        )
        let popup = NotchPopup(content: view, label: L("Copied"))
        self.popup = popup
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(pointer) }) ?? NSScreen.main else { return }
        popup.present(on: screen, size: formats.isEmpty ? Self.size : Self.sizeWithFormats, background: background)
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
    let formats: [(title: String, isSelected: Bool, choose: () -> Void)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.large)
                Text(text).lineLimit(3).truncationMode(.tail)
            }
            if !formats.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(formats.enumerated()), id: \.offset) { _, format in
                        Button(format.title, action: format.choose)
                            .buttonStyle(.plain)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(format.isSelected ? Color.white.opacity(0.28) : Color.white.opacity(0.1)))
                            .accessibilityAddTraits(format.isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
