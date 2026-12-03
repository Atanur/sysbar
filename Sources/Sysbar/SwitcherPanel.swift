import AppKit
import SwiftUI
import SysbarCore

/// What the switcher shows: the rows in order, the search typed so far, and which row is chosen.
@MainActor
final class SwitcherModel: ObservableObject {
    @Published private(set) var all: [SwitcherItem] = []
    @Published private(set) var query = ""
    @Published private(set) var selection = SwitcherSelection(count: 0)
    /// Without the Accessibility permission only apps are offered, and the panel says why.
    @Published var needsPermission = false
    /// Counts openings, so the row jumps to the chosen icon instead of sliding there from last time.
    @Published private(set) var session = 0
    /// Tiles show pictures of the windows, from `previews`, instead of just the apps' icons.
    @Published var showsPreviews = false
    @Published var previews: [CGWindowID: NSImage] = [:]
    private var icons: [pid_t: NSImage] = [:]

    var rows: [SwitcherItem] { SwitcherOrder.matching(query, in: all) }
    var selected: SwitcherItem? { rows.indices.contains(selection.index) ? rows[selection.index] : nil }

    /// Starts a new showing on `items`, on the second row, or on the last when going backward.
    func start(_ items: [SwitcherItem], backward: Bool) {
        all = items
        query = ""
        selection = SwitcherSelection(count: items.count)
        if backward { selection.choose(items.count - 1, count: items.count) }
        session += 1
    }

    /// Takes a fresher list, keeping the chosen row chosen where it still is.
    func replace(_ items: [SwitcherItem], keepingChoice: Bool) {
        let chosen = selected
        all = items
        let rows = rows
        if keepingChoice, let chosen, let index = rows.firstIndex(where: { Self.same($0, chosen) }) {
            selection.choose(index, count: rows.count)
        } else {
            selection = SwitcherSelection(count: rows.count)
        }
    }

    func step(_ offset: Int) { selection.step(offset) }
    func choose(_ index: Int) { selection.choose(index, count: rows.count) }

    func type(_ text: String) { search(query + text) }
    func deleteBackward() { if !query.isEmpty { search(String(query.dropLast())) } }

    private func search(_ text: String) {
        query = text
        selection.choose(0, count: rows.count)
    }

    /// Changes the rows in place, as after minimizing or hiding, keeping the choice where it is.
    func update(_ change: (inout [SwitcherItem]) -> Void) {
        let index = selection.index
        change(&all)
        selection.choose(index, count: rows.count)
    }

    func icon(for pid: pid_t) -> NSImage? {
        if let icon = icons[pid] { return icon }
        let icon = NSRunningApplication(processIdentifier: pid)?.icon
        icons[pid] = icon
        return icon
    }

    private static func same(_ lhs: SwitcherItem, _ rhs: SwitcherItem) -> Bool {
        lhs.window == rhs.window && lhs.pid == rhs.pid
    }
}

/// What the keys do to the chosen window while the switcher is open.
enum SwitcherAction: CaseIterable {
    case quit, close, minimize, hide, cancel

    var key: String {
        switch self {
        case .quit: "Q"
        case .close: "W"
        case .minimize: "M"
        case .hide: "H"
        case .cancel: "esc"
        }
    }
}

/// The switcher's sizes: a row of icons, as wide as they need up to a limit, and the chosen
/// window's title under it.
enum SwitcherLayout {
    static let tile: CGFloat = 64
    static let icon: CGFloat = 50
    /// A tile with a picture of the window, the app's icon on its corner.
    static let previewTile = CGSize(width: 176, height: 124)
    static let previewIcon: CGFloat = 30
    static let previewMaxWidth: CGFloat = 1100
    static let gap: CGFloat = 6
    static let inset: CGFloat = 14
    static let minWidth: CGFloat = 440
    static let maxWidth: CGFloat = 760
    static let captionHeight: CGFloat = 20
    static let captionGap: CGFloat = 10
    static let searchHeight: CGFloat = 26
    /// The permission card, and the room it takes with the gap under it.
    static let permissionCard: CGFloat = 44
    static let permissionHeight: CGFloat = 56

    static func tileSize(previews: Bool) -> CGSize {
        previews ? previewTile : CGSize(width: tile, height: tile)
    }

    /// The content's size for `count` tiles, at most `limit` wide (the screen's width).
    static func size(count: Int, searching: Bool, needsPermission: Bool, previews: Bool, limit: CGFloat) -> CGSize {
        let tile = tileSize(previews: previews)
        let row = CGFloat(SwitcherStrip.width(count: max(count, 1), tile: Double(tile.width), gap: Double(gap)))
        let width = min(max(row + 2 * inset, minWidth), previews ? previewMaxWidth : maxWidth, limit)
        let height = 2 * inset + tile.height + captionGap + captionHeight
            + (searching ? searchHeight : 0) + (needsPermission ? permissionHeight : 0)
        return CGSize(width: width, height: height)
    }
}

/// A row of icons, one per window, that slides to keep the chosen one in view; under it the chosen
/// window's title and app.
struct SwitcherView: View {
    @ObservedObject var model: SwitcherModel
    let onHover: (Int) -> Void
    let onPick: (Int) -> Void
    let onAllow: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if model.needsPermission { permission }
            if !model.query.isEmpty { search }
            GeometryReader { proxy in strip(viewport: proxy.size.width) }
                .frame(height: SwitcherLayout.tileSize(previews: model.showsPreviews).height)
            caption
                .padding(.top, SwitcherLayout.captionGap)
        }
        .padding(SwitcherLayout.inset)
        .environment(\.colorScheme, .dark)
    }

    /// Without the permission: a soft card in the island's own style, with a light pill to allow it.
    private var permission: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
            Text(L("Allow Accessibility to see each window, on every desktop."))
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(action: onAllow) {
                Text(L("Allow…"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(.white.opacity(0.9)))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .frame(height: SwitcherLayout.permissionCard)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.08)))
        .frame(height: SwitcherLayout.permissionHeight, alignment: .top)
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
            Text(model.query)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .frame(height: SwitcherLayout.searchHeight, alignment: .top)
    }

    /// The icons, slid with a spring as the choice moves; faded at an edge that has more beyond it.
    private func strip(viewport: CGFloat) -> some View {
        let rows = model.rows
        let tile = Double(SwitcherLayout.tileSize(previews: model.showsPreviews).width)
        let gap = Double(SwitcherLayout.gap)
        let content = CGFloat(SwitcherStrip.width(count: rows.count, tile: tile, gap: gap))
        let offset = CGFloat(SwitcherStrip.offset(
            selected: model.selection.index, count: rows.count, tile: tile, gap: gap, viewport: Double(viewport)
        ))
        return HStack(spacing: SwitcherLayout.gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, item in
                SwitcherTile(
                    item: item, icon: model.icon(for: item.pid),
                    preview: model.showsPreviews ? item.window.flatMap { model.previews[$0] } : nil,
                    showsPreviews: model.showsPreviews, isSelected: index == model.selection.index,
                    number: index < 10 ? (index + 1) % 10 : nil
                )
                    .onHover { if $0 { onHover(index) } }
                    .onTapGesture { onPick(index) }
            }
        }
        .frame(width: max(content, 1), alignment: .leading)
        .offset(x: offset)
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86), value: model.selection.index)
        .transaction(value: model.session) { $0.animation = nil }
        .frame(width: viewport, alignment: .leading)
        .clipped()
        .mask(edgeFade(left: offset < 0, right: offset + content > viewport + 0.5))
        .overlay {
            if rows.isEmpty {
                Text(model.query.isEmpty ? L("No open apps") : L("No matches")).foregroundStyle(.secondary)
            }
        }
    }

    private func edgeFade(left: Bool, right: Bool) -> some View {
        LinearGradient(
            stops: [
                .init(color: left ? .clear : .black, location: 0),
                .init(color: .black, location: 0.06),
                .init(color: .black, location: 0.94),
                .init(color: right ? .clear : .black, location: 1),
            ],
            startPoint: .leading, endPoint: .trailing
        )
    }

    /// The chosen window's title and app.
    /// One line under the icons: the chosen window's title and app on the left, and on the right
    /// where it is when it is out of sight.
    private var caption: some View {
        let item = model.selected
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item?.label ?? " ")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if let item, !item.title.isEmpty {
                Text(item.appName)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if let state = item.flatMap(SwitcherTile.state(of:)) {
                Text(state)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(height: SwitcherLayout.captionHeight)
    }
}

/// One window's icon, faded when it is minimized or its app is hidden, with a mark in the corner
/// for a window out of sight and a dot under every app that has a window. With previews on, a picture
/// of the window fills the tile and the icon sits on its corner; until the picture comes, the icon is shown large.
private struct SwitcherTile: View {
    let item: SwitcherItem
    let icon: NSImage?
    let preview: NSImage?
    let showsPreviews: Bool
    let isSelected: Bool
    /// The number key that switches to it, for the first ten.
    let number: Int?

    var body: some View {
        let size = SwitcherLayout.tileSize(previews: showsPreviews)
        ZStack(alignment: .bottomTrailing) {
            if let preview {
                picture(preview)
            } else {
                appIcon(size: SwitcherLayout.icon)
                    .overlay(alignment: .topLeading) {
                        if let number { numberBadge(number).offset(x: -3, y: -3) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let mark { badge(mark).padding(5) }
        }
        .overlay(alignment: .bottom) {
            if item.window != nil {
                Circle().fill(.white.opacity(0.55)).frame(width: 4, height: 4).padding(.bottom, 2)
            }
        }
        .frame(width: size.width, height: size.height)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isSelected ? Color.white.opacity(0.17) : .clear)
        )
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel([item.label, item.title.isEmpty ? nil : item.appName, Self.state(of: item)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let icon { Image(nsImage: icon).resizable() } else { Image(systemName: "app").resizable() }
        }
        .frame(width: size, height: size)
        .opacity(item.isMinimized || item.isHidden ? 0.5 : 1)
    }

    /// The window's picture, fitted in the tile with room for the selection around it, the app's icon
    /// overlapping its bottom left corner and the number on its top left.
    private func picture(_ image: NSImage) -> some View {
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .opacity(item.isMinimized || item.isHidden ? 0.5 : 1)
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 16, trailing: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottomLeading) {
                appIcon(size: SwitcherLayout.previewIcon).padding(.leading, 6).padding(.bottom, 4)
            }
            .overlay(alignment: .topLeading) {
                if let number { numberBadge(number).padding(.leading, 6).padding(.top, 4) }
            }
    }

    private var mark: String? {
        if item.isMinimized { return "minus" }
        if item.isElsewhere { return "square.on.square" }
        return nil
    }

    /// The number key that picks it, on the icon's corner: small and dim, a little brighter when chosen.
    private func numberBadge(_ number: Int) -> some View {
        Text("\(number)")
            .font(.system(size: 9, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(isSelected ? 0.9 : 0.7))
            .frame(width: 15, height: 15)
            .modifier(SwitcherBadgeGround())
            .accessibilityHidden(true)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .modifier(SwitcherBadgeGround())
    }

    static func state(of item: SwitcherItem) -> String? {
        if item.isMinimized { return L("Minimized") }
        if item.isHidden { return L("Hidden") }
        if item.isElsewhere { return L("Other desktop") }
        if item.window == nil { return L("No windows") }
        return nil
    }
}

/// The ground of the small round badges on the icons' corners: a dark, see-through disc with a faint
/// edge, which sits on any icon, and on black or glass, without a hard outline.
private struct SwitcherBadgeGround: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Circle().fill(.black.opacity(0.55)))
            .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
    }
}
