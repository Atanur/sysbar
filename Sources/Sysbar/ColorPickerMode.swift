import AppKit
import SwiftUI
import SysbarCore

struct ColorHistoryDisplaySection: Identifiable {
    let id: String
    let title: String
    let entries: [ColorHistoryEntry]
}

extension ColorHistory {
    /// The history as it is shown: favorites first, then each named group, then ungrouped recent
    /// colors. An entry appears once, under the first of those that applies.
    var displaySections: [ColorHistoryDisplaySection] {
        var sections: [ColorHistoryDisplaySection] = []
        let favourites = entries.filter(\.isFavourite)
        if !favourites.isEmpty {
            sections.append(ColorHistoryDisplaySection(id: "favorites", title: L("Favorites"), entries: favourites))
        }
        for group in groups {
            let items = entries.filter { !$0.isFavourite && $0.groupID == group.id }
            if !items.isEmpty {
                sections.append(ColorHistoryDisplaySection(id: group.id.uuidString, title: group.name, entries: items))
            }
        }
        let groupIDs = Set(groups.map(\.id))
        let recent = entries.filter { entry in
            guard !entry.isFavourite else { return false }
            guard let groupID = entry.groupID else { return true }
            return !groupIDs.contains(groupID)
        }
        if !recent.isEmpty {
            sections.append(ColorHistoryDisplaySection(id: "recent", title: L("Recent"), entries: recent))
        }
        return sections
    }
}

/// Color picker in the Command Bar: pick from the screen, convert a color typed or pasted in, and
/// click a color in the history to copy it in the chosen format.
@MainActor
final class ColorPickerMode: CommandMode {
    let preferences: Preferences
    let controller: ColorPickerController
    @Published var input: String {
        didSet { if input != oldValue { parsed = ColorValue.parse(input) } }
    }
    @Published private(set) var parsed: ColorValue?

    init(preferences: Preferences, controller: ColorPickerController, text: String = "") {
        self.preferences = preferences
        self.controller = controller
        input = text
        parsed = ColorValue.parse(text)
        super.init(title: L("Color picker"), symbol: "eyedropper")
    }

    override var height: CGFloat { 340 }
    override var keyHint: String { L("Return copies the color.") }

    override func handle(_ event: NSEvent) -> Bool {
        guard Self.isReturn(event) else { return false }
        guard let parsed else {
            NSSound.beep()
            return true
        }
        copy(parsed, record: true)
        return true
    }

    /// Closes the bar first, so the system sampler is not covered by it.
    func pick() {
        guard preferences.colorPickerEnabled else { return }
        close()
        let controller = controller
        DispatchQueue.main.async { MainActor.assumeIsolated { controller.pick() } }
    }

    /// Copies `color`, closes the bar and lets the toast show over whatever is in front.
    func copy(_ color: ColorValue, format: ColorFormat? = nil, record: Bool = true) {
        close()
        let target = format ?? preferences.colorPickerFormat
        let controller = controller
        DispatchQueue.main.async {
            MainActor.assumeIsolated { controller.copy(color, format: target, record: record) }
        }
    }

    override func makeView() -> AnyView {
        AnyView(ColorPickerModeView(mode: self, preferences: preferences))
    }
}

private struct ColorPickerModeView: View {
    @ObservedObject var mode: ColorPickerMode
    @ObservedObject var preferences: Preferences
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Button { mode.pick() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "eyedropper")
                        Text(L("Pick a Color")).font(.system(size: 13, weight: .medium))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 28)
                    .foregroundStyle(.white)
                    .background(Capsule().fill(Color.accentColor.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help(L("Pick a Color"))
                Spacer()
                formatMenu
            }
            inputField
            Group {
                if let color = mode.parsed {
                    resultView(color)
                } else if !mode.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(L("Not a color. Try #FF8800, rgb(…), hsl(…) or oklch(…)."))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, 8)
                } else {
                    historyView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear { focused = true }
    }

    private var formatMenu: some View {
        Menu {
            ForEach(ColorFormat.allCases) { format in
                Button {
                    preferences.colorPickerFormat = format
                } label: {
                    if format == preferences.colorPickerFormat {
                        Label(format.title, systemImage: "checkmark")
                    } else {
                        Text(format.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text(preferences.colorPickerFormat.title).font(.system(size: 13, weight: .medium))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(L("Format"))
    }

    private var inputField: some View {
        HStack(spacing: 8) {
            Image(systemName: "number").foregroundStyle(.secondary)
            TextField(L("Type or paste a color, like #FF8800"), text: $mode.input)
                .textFieldStyle(.plain)
                .font(.system(size: 14, design: .monospaced))
                .focused($focused)
            if !mode.input.isEmpty {
                Button { mode.input = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(L("Clear"))
                    .accessibilityLabel(L("Clear"))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
    }

    private func resultView(_ color: ColorValue) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    swatch(color, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        if let name = ColorNames.nearest(to: color)?.name {
                            Text(name).font(.system(size: 16, weight: .semibold))
                        }
                        Text(color.hexString)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                VStack(spacing: 4) {
                    ForEach(ColorFormat.allCases) { format in
                        formatRow(color, format)
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func formatRow(_ color: ColorValue, _ format: ColorFormat) -> some View {
        let chosen = format == preferences.colorPickerFormat
        return Button {
            mode.copy(color, format: format, record: true)
        } label: {
            HStack(spacing: 8) {
                Text(format.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 76, alignment: .leading)
                Text(color.formatted(as: format))
                    .font(.system(size: 13, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Image(systemName: "doc.on.doc").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(chosen ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(format.title), \(color.formatted(as: format))")
    }

    private var historyView: some View {
        ScrollView {
            if preferences.colorPickerHistory.entries.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "eyedropper").font(.system(size: 26)).foregroundStyle(.tertiary)
                    Text(L("No colors yet")).font(.system(size: 14, weight: .medium))
                    Text(L("Pick a color from the screen, or type one above."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 28)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(preferences.colorPickerHistory.displaySections) { section in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(section.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(section.entries) { entry in
                                historyRow(entry)
                            }
                        }
                    }
                }
            }
        }
        .scrollIndicators(.never)
    }

    private func historyRow(_ entry: ColorHistoryEntry) -> some View {
        Button {
            mode.copy(entry.color, record: false)
        } label: {
            HStack(spacing: 10) {
                swatch(entry.color, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.color.hexString)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                    if let name = ColorNames.nearest(to: entry.color)?.name {
                        Text(name).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if entry.isFavourite {
                    Image(systemName: "star.fill").font(.caption2).foregroundStyle(.yellow)
                }
                Text(entry.color.formatted(as: preferences.colorPickerFormat))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, 8)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(entry.isFavourite ? L("Remove from Favorites") : L("Add to Favorites")) {
                preferences.colorPickerHistory.toggleFavourite(entry.id)
            }
            Menu(L("Move to Group")) {
                Button(L("No group")) { preferences.colorPickerHistory.setGroup(nil, for: entry.id) }
                if !preferences.colorPickerHistory.groups.isEmpty { Divider() }
                ForEach(preferences.colorPickerHistory.groups) { group in
                    Button(group.name) { preferences.colorPickerHistory.setGroup(group.id, for: entry.id) }
                }
            }
            Divider()
            Button(L("Remove"), role: .destructive) {
                preferences.colorPickerHistory.remove(entry.id)
            }
        }
    }

    private func swatch(_ color: ColorValue, size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(color.swiftUIColor)
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.22))
            )
            .accessibilityHidden(true)
    }
}
