import AppKit
import SwiftUI
import SysbarCore

/// The command bar's size: the search line, the list with a heading per section up to a few rows, and
/// the line of keys; tall enough for ⌘K's actions while they are open.
enum CommandBarLayout {
    static let width: CGFloat = 600
    static let searchHeight: CGFloat = 50
    static let rowHeight: CGFloat = 40
    static let rowSpacing: CGFloat = 2
    static let headerHeight: CGFloat = 26
    static let listPadding: CGFloat = 6
    static let hintHeight: CGFloat = 44
    static let footerHeight: CGFloat = 30
    static let modeFooterHeight: CGFloat = 46
    static let actionHeight: CGFloat = 30
    static let maxListHeight: CGFloat = 8 * (rowHeight + rowSpacing) + 2 * listPadding

    static func size(rows: Int, headers: Int, hint: Bool, actions: Int) -> CGSize {
        guard rows > 0 else {
            return CGSize(width: width, height: searchHeight + 1 + (hint ? hintHeight : 0))
        }
        let content = CGFloat(rows) * (rowHeight + rowSpacing) + CGFloat(headers) * headerHeight + 2 * listPadding
        let actionsNeed = actions > 0 ? CGFloat(actions) * actionHeight + 2 * 6 + 16 : 0
        let list = max(min(content, maxListHeight), actionsNeed)
        return CGSize(width: width, height: searchHeight + 1 + list + footerHeight + 1)
    }

    /// With a mode open: its header, its own part, and the line of keys.
    static func size(modeHeight: CGFloat) -> CGSize {
        CGSize(width: width, height: searchHeight + 1 + modeHeight + modeFooterHeight + 1)
    }
}

/// The search and its results, drawn on the notch popup: light text on black or glass.
struct CommandBarView: View {
    @ObservedObject var model: CommandBarModel
    let onPick: (CommandItem) -> Void
    let onHover: (Int) -> Void
    let onBack: () -> Void
    let onAction: (CommandAction) -> Void
    let onToggleActions: () -> Void
    let onQuickApp: (Int) -> Void
    let onToggleFolders: () -> Void
    let onLeaveScope: () -> Void
    @FocusState private var searching: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let mode = model.mode {
                modeHeader(mode)
                Divider()
                mode.makeView()
                    .id(ObjectIdentifier(mode))
                    .frame(height: mode.height)
                footer(height: CommandBarLayout.modeFooterHeight) {
                    keyHints(mode.keyHint)
                }
            } else {
                search
                Divider()
                if let hint = model.hint {
                    Text(hint)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: CommandBarLayout.hintHeight)
                } else {
                    list
                        .frame(maxHeight: .infinity)
                        .overlay(alignment: .bottomTrailing) {
                            if let actions = model.actions {
                                CommandActionsPanel(actions: actions, selection: model.actionSelection, onPick: onAction)
                                    .padding(10)
                                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
                            }
                        }
                        .animation(.easeOut(duration: 0.12), value: model.actions == nil)
                    footer { rowKeys }
                }
            }
        }
        .frame(width: CommandBarLayout.width)
        .onAppear { searching = true }
        .onChange(of: model.presentations) { searching = true }
    }

    // MARK: Search line

    private var search: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(searchPlaceholder, text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 17))
                .focused($searching)
            if let scope = model.folderScope {
                scopeButton(scope)
            }
            if model.canSearchFolders {
                Button(action: onToggleFolders) {
                    Image(systemName: model.foldersOnlyActive ? "folder.fill" : "folder")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(model.foldersOnlyActive ? Color.accentColor : .secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(model.foldersOnlyActive ? Color.accentColor.opacity(0.18) : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help(L("Folders only (/)"))
                .accessibilityLabel(L("Folders only"))
                .accessibilityAddTraits(model.foldersOnlyActive ? .isSelected : [])
            }
            fileStatus
            quickApps
        }
        .padding(.horizontal, 16)
        .frame(height: CommandBarLayout.searchHeight)
    }

    private var searchPlaceholder: String {
        if model.foldersOnlyActive { return L("Search folders") }
        if model.folderScope != nil { return L("Search inside folder") }
        return L("Search apps, actions and commands")
    }

    private func scopeButton(_ url: URL) -> some View {
        let name = FileManager.default.displayName(atPath: url.path)
        return Button(action: onLeaveScope) {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                Image(systemName: "folder")
                Text(name).lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .help(L("Searching inside %@. Escape goes back.", url.path))
        .accessibilityLabel(L("Inside %@", name))
    }

    /// Whether files are being looked for, and how many were found in how long.
    @ViewBuilder
    private var fileStatus: some View {
        switch model.fileState {
        case .idle:
            EmptyView()
        case .searching:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(model.foldersOnlyActive ? L("Searching folders…") : L("Searching files…"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        case .done(let count, _):
            HStack(spacing: 4) {
                Image(systemName: model.foldersOnlyActive ? "folder" : "doc.text.magnifyingglass")
                Text(model.foldersOnlyActive ? L("%@ folders", "\(count)") : L("%@ files", "\(count)"))
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(.tertiary)
            .help(L("Spotlight's search of your files"))
        }
    }

    /// The apps on the quick keys, in order, each with its number; a click opens it.
    @ViewBuilder
    private var quickApps: some View {
        if !model.quickApps.isEmpty {
            HStack(spacing: 8) {
                ForEach(model.quickApps) { app in
                    Button { onQuickApp(app.slot) } label: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                            .resizable()
                            .frame(width: 22, height: 22)
                            .overlay(alignment: .bottomTrailing) {
                                Text("\(app.slot + 1)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 11, height: 11)
                                    .background(Circle().fill(Color.accentColor))
                                    .offset(x: 3, y: 2)
                            }
                    }
                    .buttonStyle(.plain)
                    .help("\(app.name)  \(model.quickModifiers)\(app.slot + 1)")
                    .accessibilityLabel("\(app.name), \(model.quickModifiers)\(app.slot + 1)")
                }
            }
            .padding(.leading, 4)
        }
    }

    private func modeHeader(_ mode: CommandMode) -> some View {
        HStack(spacing: 10) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .help(L("Back (Escape)"))
            Image(systemName: mode.symbol).foregroundStyle(.secondary)
            Text(mode.title).font(.system(size: 17, weight: .medium))
            Spacer()
        }
        .padding(.horizontal, 16)
        .frame(height: CommandBarLayout.searchHeight)
    }

    // MARK: List

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: CommandBarLayout.rowSpacing) {
                    ForEach(Array(model.results.enumerated()), id: \.element.id) { index, item in
                        if index == 0 || model.results[index - 1].section != item.section {
                            sectionHeader(item.section)
                        }
                        row(item, selected: index == model.selection)
                            .id(item.id)
                            .onHover { if $0, model.actions == nil { onHover(index) } }
                    }
                }
                .padding(CommandBarLayout.listPadding)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selection) { _, selection in
                guard model.results.indices.contains(selection) else { return }
                proxy.scrollTo(model.results[selection].id)
            }
        }
    }

    private func sectionHeader(_ section: CommandSection) -> some View {
        Text(section.title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: CommandBarLayout.headerHeight, alignment: .bottomLeading)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: CommandItem, selected: Bool) -> some View {
        let confirming = model.confirming == item.id
        return Button { onPick(item) } label: {
            HStack(spacing: 10) {
                icon(item)
                Text(item.title).lineLimit(1)
                Spacer(minLength: 8)
                Text(confirming ? L("Press Return again to confirm") : (item.section == .apps ? "" : item.subtitle))
                    .font(.caption)
                    .foregroundStyle(confirming ? Color.orange : .secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                if let key = item.quickKey { KeyCap(text: "\(model.quickModifiers)\(key)") }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: CommandBarLayout.rowHeight, maxHeight: CommandBarLayout.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.16) : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityHint(confirming ? L("Press Return again to confirm") : item.subtitle)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func icon(_ item: CommandItem) -> some View {
        Group {
            switch item.icon {
            case .file(let url):
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
            case .text(let character):
                Text(character).font(.system(size: 18))
            case .symbol(let name):
                Image(systemName: name)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
        .overlay(alignment: .bottomTrailing) {
            if let key = item.quickKey {
                Text("\(key)")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 13, height: 13)
                    .background(Circle().fill(Color.accentColor))
                    .offset(x: 4, y: 3)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Footer

    /// Return's verb for the chosen row, and ⌘K, which opens the actions.
    @ViewBuilder
    private var rowKeys: some View {
        if let item = model.selected {
            HStack(spacing: 14) {
                Spacer()
                keyHint(model.verb(for: item), "↩")
                if item.fileURL != nil || item.counts {
                    Button(action: onToggleActions) { keyHint(L("Actions"), "⌘K") }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    /// A mode's footer: each shortcut as a key cap beside its label, or the plain sentence. A hint
    /// too long for one line breaks into two.
    @ViewBuilder
    private func keyHints(_ text: String) -> some View {
        if let hints = KeyHints.parse(text) {
            let split = (hints.count + 1) / 2
            ViewThatFits(in: .horizontal) {
                hintRow(hints)
                VStack(alignment: .trailing, spacing: 4) {
                    hintRow(Array(hints[..<split]))
                    hintRow(Array(hints[split...]))
                }
            }
        } else {
            Text(text).multilineTextAlignment(.trailing).lineLimit(2)
        }
    }

    private func hintRow(_ hints: [KeyHints.Hint]) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 4) {
                    KeyCap(text: hint.keys)
                    if !hint.title.isEmpty { Text(hint.title) }
                }
                .fixedSize()
            }
        }
    }

    private func keyHint(_ title: String, _ keys: String) -> some View {
        HStack(spacing: 5) {
            Text(title).foregroundStyle(.secondary)
            KeyCap(text: keys)
        }
        .font(.caption)
    }

    private func footer<Content: View>(height: CGFloat = CommandBarLayout.footerHeight, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack { Spacer(); content() }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 16)
                .frame(height: height)
        }
    }
}

/// Keys drawn as a small cap: "⌘K", "⌥1".
struct KeyCap: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
    }
}

/// ⌘K's panel at the bar's lower right: what can be done with the chosen row.
private struct CommandActionsPanel: View {
    let actions: [CommandAction]
    let selection: Int
    let onPick: (CommandAction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                Button { onPick(action) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: action.isOn ? "checkmark" : action.symbol)
                            .frame(width: 16)
                            .foregroundStyle(action.isOn ? Color.accentColor : .secondary)
                        Text(action.title).lineLimit(1)
                        Spacer(minLength: 12)
                        if let keys = action.keys { KeyCap(text: keys) }
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .frame(height: CommandBarLayout.actionHeight)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(index == selection ? Color.accentColor.opacity(0.85) : .clear)
                    )
                    .foregroundStyle(index == selection ? Color.white : .primary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .frame(width: 270)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(white: 0.13))
                .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
        )
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }
}
