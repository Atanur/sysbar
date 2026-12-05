import AppKit
import SwiftUI
import SysbarCore

/// An extension's command in the Command Bar: it runs when the mode opens, then shows the rows the
/// command gave, with a filter, or closes the bar when there is nothing to show.
@MainActor
final class ExtensionCommandMode: CommandMode {
    enum State: Equatable {
        case running
        case rows([ExtensionRow])
        case failed(String)
    }

    @Published private(set) var state: State = .running
    @Published var filter = "" { didSet { if filter != oldValue { selection = 0 } } }
    @Published var selection = 0

    private weak var manager: ExtensionManager?
    private let extensionID: String
    private let command: ExtensionCommand

    init(manager: ExtensionManager?, extensionID: String, command: ExtensionCommand, symbol: String?) {
        self.manager = manager
        self.extensionID = extensionID
        self.command = command
        super.init(title: command.title, symbol: command.symbol ?? symbol ?? "puzzlepiece.extension")
    }

    override var height: CGFloat { 44 + 8 * 34 }
    override var keyHint: String { L("Return chooses the row. Escape goes back.") }

    var shown: [ExtensionRow] {
        guard case .rows(let rows) = state else { return [] }
        let typed = filter.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return rows }
        return rows.filter { CommandMatch.score(typed, title: $0.title, keywords: [$0.subtitle]) != nil }
    }

    override func start() {
        manager?.run(extensionID: extensionID, command: command.id) { [weak self] in self?.show($0) }
    }

    private func show(_ result: ExtensionResult) {
        switch result {
        case .done: close()
        case .rows(let rows):
            filter = ""
            selection = 0
            state = .rows(rows)
        case .failed(let message): state = .failed(message)
        }
    }

    override func handle(_ event: NSEvent) -> Bool {
        let rows = shown
        switch event.keyCode {
        case 125: selection = min(selection + 1, max(rows.count - 1, 0))
        case 126: selection = max(selection - 1, 0)
        case 36, 76:
            guard rows.indices.contains(selection) else {
                NSSound.beep()
                return true
            }
            choose(rows[selection])
        default: return false
        }
        return true
    }

    func choose(_ row: ExtensionRow) {
        switch row.action {
        case .open(let url):
            NSWorkspace.shared.open(url)
            close()
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            close()
        case .run(let id):
            state = .running
            manager?.run(extensionID: extensionID, row: id) { [weak self] in self?.show($0) }
        case .none:
            NSSound.beep()
        }
    }

    override func makeView() -> AnyView { AnyView(ExtensionCommandView(mode: self)) }
}

private struct ExtensionCommandView: View {
    @ObservedObject var mode: ExtensionCommandMode
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField(L("Filter"), text: $mode.filter)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            content
        }
        .onAppear { focused = true }
    }

    @ViewBuilder
    private var content: some View {
        switch mode.state {
        case .running:
            ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .rows:
            let rows = mode.shown
            if rows.isEmpty {
                Text(L("No matches"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                line(row, selected: index == mode.selection)
                                    .id(row.id)
                                    .onTapGesture { mode.selection = index; mode.choose(row) }
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                    .scrollIndicators(.never)
                    .onChange(of: mode.selection) { _, selection in
                        if rows.indices.contains(selection) { proxy.scrollTo(rows[selection].id) }
                    }
                }
            }
        }
    }

    private func line(_ row: ExtensionRow, selected: Bool) -> some View {
        HStack(spacing: 10) {
            if let symbol = row.symbol {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(.secondary)
            }
            Text(row.title).lineLimit(1)
            Spacer(minLength: 8)
            Text(row.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Color.white.opacity(0.16) : .clear))
    }
}
