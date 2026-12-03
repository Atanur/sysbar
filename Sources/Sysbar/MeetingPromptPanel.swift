import AppKit
import SwiftUI
import SysbarCore

/// The question asked when a call starts, record it or not, in a popup that drops from the notch like
/// the Switcher's. It does not take the keyboard from the call, and it goes away by itself after a
/// while, which counts as not now.
@MainActor
final class MeetingPromptPanel {
    private static let size = CGSize(width: 380, height: 104)
    private static let timeout: Duration = .seconds(30)
    private var popup: NotchPopup?
    private var expiry: Task<Void, Never>?
    private var onAnswer: (Bool) -> Void = { _ in }

    /// Asks about a call in `app`, filled as the island is (`background`); `onAnswer` gets true to
    /// record, false for not now or no answer.
    func ask(app: String, background: NotchBackground, onAnswer: @escaping (Bool) -> Void) {
        self.onAnswer = onAnswer
        let view = NSHostingView(rootView: MeetingPromptView(app: app) { [weak self] record in self?.answer(record) })
        let popup = NotchPopup(content: view, label: L("Record this %@ call?", app))
        self.popup?.orderOut(nil)
        self.popup = popup
        // The screen with the notch, where the island is, or the main one.
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        guard let screen else { return }
        popup.present(on: screen, size: Self.size, background: background)
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            guard !Task.isCancelled else { return }
            self?.answer(false)
        }
    }

    func withdraw() {
        expiry?.cancel()
        popup?.dismiss()
        popup = nil
    }

    private func answer(_ record: Bool) {
        guard popup != nil else { return }
        withdraw()
        onAnswer(record)
    }
}

private struct MeetingPromptView: View {
    let app: String
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "record.circle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Record this %@ call?", app)).font(.system(size: 13, weight: .semibold))
                    Text(L("Written down on this Mac when it ends. Let the others know you are recording."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(L("Not now")) { onAnswer(false) }
                    .buttonStyle(PopupButtonStyle(fill: .white.opacity(0.14)))
                Button(L("Record")) { onAnswer(true) }
                    .buttonStyle(PopupButtonStyle(fill: .red))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
    }
}

/// A capsule button for a popup, drawn the same whether or not the popup is the key window, which a
/// popup that leaves the app in front alone never is.
struct PopupButtonStyle: ButtonStyle {
    let fill: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(fill))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}
