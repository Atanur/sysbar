import AppKit
import SwiftUI
import SysbarCore

/// The stash's name, shown on its tab and settings page.
enum Stash {
    static var title: String { L("Stash") }
    static let symbol = "archivebox"
}

/// The Stash tab: the stashes, each with its colour and name, and the items of the one selected.
/// Narrow, the stashes are a tab bar above the items; on the island's wide panel, a rail beside them
/// that scrolls when there are many. Dropped files go to the selected stash. The tab is as tall as the
/// items it holds, up to `maxHeight`, and the list scrolls beyond that; an empty stash is compact.
struct StashPage: View {
    /// What the tab bar, the stash's header and their insets take of the page's height.
    private static let chrome: CGFloat = 96
    /// The same without the tab bar, which the wide panel moves to the rail.
    private static let wideChrome: CGFloat = 62
    private static let railGap: CGFloat = 12

    @ObservedObject var shelf: ShelfController
    @ObservedObject var preferences: Preferences
    let isWide: Bool
    /// The most the whole page may be as tall as.
    let maxHeight: CGFloat
    let onClose: () -> Void

    var body: some View {
        Group {
            if isWide {
                // The items set the page's height, and the rail fills it beside them, scrolling, so many
                // stashes never make the page taller than its items need.
                StashDetail(shelf: shelf, listRoom: maxHeight - Self.wideChrome, onClose: onClose)
                    .padding(.leading, RailMetrics.width + Self.railGap)
                    .frame(minHeight: StashRail.minimumHeight(stashes: shelf.stashes.count), alignment: .top)
                    .overlay(alignment: .topLeading) { StashRail(shelf: shelf) }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    StashTabBar(shelf: shelf, isWide: isWide)
                    StashDetail(shelf: shelf, listRoom: maxHeight - Self.chrome, onClose: onClose)
                }
            }
        }
        .onAppear { shelf.refreshFiles() }
    }
}

/// The stashes down the side of the wide panel, one row each, and a row that makes a new one. It is
/// as tall as the items beside it, and scrolls; the chosen stash is kept in view.
struct StashRail: View {
    private static let space = "stashRail"
    /// The rows it shows at least, when the items beside it are fewer.
    private static let minimumRows = 5

    let shelf: ShelfController
    @ObservedObject private var stashes: ShelfController
    @ObservedObject private var tab: StashTabState

    init(shelf: ShelfController) {
        self.shelf = shelf
        _stashes = ObservedObject(wrappedValue: shelf)
        _tab = ObservedObject(wrappedValue: shelf.tab)
    }

    /// Its stashes and the new-stash row, up to `minimumRows`.
    static func minimumHeight(stashes: Int) -> CGFloat {
        let rows = min(stashes + 1, minimumRows)
        return CGFloat(rows) * RailMetrics.rowHeight + CGFloat(max(rows - 1, 0)) * RailMetrics.spacing
    }

    /// How far it is scrolled and how tall its rows are, for its own scroll bar.
    @State private var offset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        // Its height is the items' beside it, read here rather than reported up from the scroll view.
        GeometryReader { outer in
            let viewport = outer.size.height
            let scrolls = contentHeight > viewport + 1
            ScrollViewReader { reader in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: RailMetrics.spacing) {
                        ForEach(stashes.stashes) { StashTab(shelf: shelf, stash: $0, isRow: true).id($0.id) }
                        newStashRow
                    }
                    .padding(.trailing, scrolls ? RailScrollBar.room : 0)
                    .background(GeometryReader { inner in
                        let frame = inner.frame(in: .named(Self.space))
                        Color.clear
                            .onAppear { measure(frame) }
                            .onChange(of: frame) { _, frame in measure(frame) }
                    })
                }
                .coordinateSpace(name: Self.space)
                .scrollBounceBehavior(.basedOnSize)
                // More below, or above: the rows fade out at that edge.
                .mask(RailFade(top: scrolls && offset > 1, bottom: scrolls && offset < contentHeight - viewport - 1))
                // The system's bars hide until scrolled; this one stays, so the number of stashes shows.
                .overlay(alignment: .topTrailing) {
                    if scrolls { RailScrollBar(offset: offset, content: contentHeight, viewport: viewport) }
                }
                .onAppear { reader.scrollTo(tab.selectedID) }
                .onChange(of: tab.selectedID) { _, id in
                    withAnimation(.snappy(duration: 0.2)) { reader.scrollTo(id) }
                }
            }
        }
        .frame(width: RailMetrics.width)
    }

    private func measure(_ frame: CGRect) {
        offset = -frame.minY
        contentHeight = frame.height
    }

    private var newStashRow: some View {
        Button {
            shelf.createStash(startRenaming: true, reveal: false)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus").frame(width: 10).accessibilityHidden(true)
                Text(L("New Stash")).lineLimit(1)
                Spacer(minLength: 4)
                if let shortcut = shelf.shortcutForNewStash { Text(shortcut.display).font(.caption).foregroundStyle(.tertiary) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .railRow(selected: false, tint: .primary)
        }
        .buttonStyle(.plain)
        .help(L("New Stash"))
        .accessibilityLabel(L("New Stash"))
    }
}

/// A scroll bar that is always shown: a thin track, and a thumb as long as the share in view.
private struct RailScrollBar: View {
    /// What it takes beside the rows.
    static let room: CGFloat = 8
    private static let width: CGFloat = 3

    let offset: CGFloat
    let content: CGFloat
    let viewport: CGFloat

    var body: some View {
        let thumb = max(viewport * viewport / content, 16)
        let travel = viewport - thumb
        let progress = min(max(offset / (content - viewport), 0), 1)
        ZStack(alignment: .top) {
            Capsule().fill(Color.primary.opacity(0.08))
            Capsule().fill(Color.primary.opacity(0.35)).frame(height: thumb).offset(y: travel * progress)
        }
        .frame(width: Self.width, height: viewport)
        .accessibilityHidden(true)
    }
}

/// Opaque but for a fade at the edges that have more rows past them.
private struct RailFade: View {
    private static let length: CGFloat = 22
    let top: Bool
    let bottom: Bool

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(top ? 0 : 1), .black], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.length)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(bottom ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.length)
        }
    }
}

/// One tab for each stash, scrolling sideways when there are many, and a button that makes a new one.
/// Wide, the button says so and shows its shortcut; narrow, it is a plus.
struct StashTabBar: View {
    let shelf: ShelfController
    @ObservedObject private var stashes: ShelfController
    let isWide: Bool

    init(shelf: ShelfController, isWide: Bool) {
        self.shelf = shelf
        self.isWide = isWide
        _stashes = ObservedObject(wrappedValue: shelf)
    }

    var body: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(stashes.stashes) { StashTab(shelf: shelf, stash: $0) }
                }
            }
            newStashButton
        }
    }

    private var newStashButton: some View {
        Button {
            shelf.createStash(startRenaming: true, reveal: false)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").accessibilityHidden(true)
                if isWide {
                    Text(L("New Stash"))
                    if let shortcut = shelf.shortcutForNewStash { Text(shortcut.display).font(.caption).foregroundStyle(.tertiary) }
                }
            }
            .font(.callout)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().strokeBorder(Color.primary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(L("New Stash"))
        .accessibilityLabel(L("New Stash"))
    }
}

/// Reads dropped file URLs, which arrive one by one and off the main thread.
enum StashDrop {
    static func loadFiles(_ providers: [NSItemProvider], then done: @escaping @MainActor ([URL]) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        // Filled by position, so the files land in the order they were dropped in.
        var found = [URL?](repeating: nil, count: providers.count)
        for (index, provider) in providers.enumerated() {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL {
                    lock.lock()
                    found[index] = url
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.notify(queue: .main) { MainActor.assumeIsolated { done(found.compactMap { $0 }) } }
    }
}

/// The Clipboard tab: the copies, searchable, each put back on the clipboard by a click. It is on offer
/// while the clipboard history is on, whether or not the stash is. Its list is as tall as its rows, up
/// to what `maxHeight` leaves after the search and the row below.
struct ClipboardPage: View {
    /// What the search, the filters and the row below the list take of the page's height.
    private static let chrome: CGFloat = 132

    @ObservedObject var clipboard: ClipboardController
    @ObservedObject var preferences: Preferences
    let isWide: Bool
    let maxHeight: CGFloat
    let onClose: () -> Void
    @StateObject private var model = ClipboardPanelModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ClipboardHistoryView(
                controller: clipboard, model: model, isShortcutPanel: false, maxListHeight: maxHeight - Self.chrome,
                onPick: { if clipboard.copy($0) { onClose() } },
                onShelve: { entry, stash in clipboard.addToShelf(entry, stash: stash) }
            )
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
            HStack {
                PanelRow(symbol: "magnifyingglass", title: L("Show Clipboard History…"), shortcut: preferences.clipboardShortcut) {
                    onClose()
                    DispatchQueue.main.async { clipboard.showPanel() }
                }
                if !clipboard.entries.isEmpty {
                    Button(L("Clear"), action: clipboard.clear)
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(L("Clear Clipboard History"))
                        .accessibilityLabel(L("Clear Clipboard History"))
                }
            }
        }
    }
}

/// One line in the panel, like a menu item: a symbol, a title and the shortcut that does the same.
private struct PanelRow: View {
    let symbol: String
    let title: String
    var shortcut: KeyShortcut?
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .accessibilityHidden(true)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 4)
                if let shortcut { Text(shortcut.display).font(.caption).foregroundStyle(.tertiary) }
            }
            .font(.callout)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(hovering && isEnabled ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .onHover { hovering = $0 }
    }
}
