import AppKit
import SwiftUI
import SysbarCore

/// A yes-or-no question about a call: whether to record it when it starts, or whether it is over when
/// nothing has been heard for a while.
struct MeetingQuestion {
    let symbol: String
    let title: String
    let detail: String
    let no: String
    let yes: String
    /// The answer when none comes before the popup goes away.
    let unanswered: Bool

    static func record(app: String) -> MeetingQuestion {
        MeetingQuestion(
            symbol: "record.circle", title: L("Record this %@ call?", app),
            detail: L("Written down on this Mac when it ends. Let the others know you are recording."),
            no: L("Not now"), yes: L("Record"), unanswered: false
        )
    }

    static func over(app: String) -> MeetingQuestion {
        MeetingQuestion(
            symbol: "stop.circle", title: L("Is the %@ call over?", app),
            detail: L("Nothing has been heard for a few minutes. Without an answer, recording stops in 30 seconds."),
            no: L("Keep recording"), yes: L("Stop"), unanswered: true
        )
    }
}

/// A question about a call in a popup that drops from the notch like the Switcher's. It does not
/// take the keyboard from the call, and it goes away by itself after a while, which counts as the
/// question's `unanswered` answer.
@MainActor
final class MeetingPromptPanel {
    private static let width: CGFloat = 380
    /// The least height, which the question grows past when its words take more lines.
    private static let minimumHeight: CGFloat = 104
    private static let timeout: Duration = .seconds(30)
    private var popup: NotchPopup?
    private var expiry: Task<Void, Never>?
    private var onAnswer: (Bool) -> Void = { _ in }

    var isAsking: Bool { popup != nil }

    /// Asks `question`, filled as the island is (`background`); `onAnswer` gets true for its yes.
    func ask(_ question: MeetingQuestion, background: NotchBackground, onAnswer: @escaping (Bool) -> Void) {
        self.onAnswer = onAnswer
        let root = MeetingPromptView(question: question) { [weak self] yes in self?.answer(yes) }
        let view = NSHostingView(rootView: root.frame(maxHeight: .infinity, alignment: .top))
        let fitted = NSHostingController(rootView: root).sizeThatFits(in: CGSize(width: Self.width, height: .greatestFiniteMagnitude))
        let size = CGSize(width: Self.width, height: max(Self.minimumHeight, ceil(fitted.height)))
        let popup = NotchPopup(content: view, label: question.title)
        popup.closesIsland = false
        self.popup?.orderOut(nil)
        self.popup = popup
        // The screen with the notch, where the island is, or the main one.
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
        guard let screen else { return }
        popup.present(on: screen, size: size, background: background)
        expiry?.cancel()
        expiry = Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            guard !Task.isCancelled else { return }
            self?.answer(question.unanswered)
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
    let question: MeetingQuestion
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: question.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(question.title).font(.system(size: 13, weight: .semibold))
                    Text(question.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button(question.no) { onAnswer(false) }
                    .buttonStyle(PopupButtonStyle(fill: .white.opacity(0.14)))
                Button(question.yes) { onAnswer(true) }
                    .buttonStyle(PopupButtonStyle(fill: .red))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
