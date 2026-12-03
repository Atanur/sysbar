import SwiftUI
import SysbarCore

/// Arrange: whether its shortcuts are on, each placement's shortcut with a small picture of where it
/// puts the window, and the permission it needs.
struct ArrangeSettingsPage: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        SettingsPageScaffold(page: .arrange) {
            SettingsGroup(
                footer: L("Press a half again for two thirds, then one third. Restore puts a window back where it was before it was first arranged.")
            ) {
                SettingsRow(
                    symbol: "rectangle.split.2x1", title: L("Arrange"),
                    subtitle: L("Shortcuts that move and size the front window.")
                ) {
                    RowToggle(isOn: $preferences.arrangeEnabled)
                }
            }

            Group {
                SettingsGroup(
                    title: L("Keyboard shortcuts"),
                    footer: L("Every shortcut is held with these keys; the displays' add one more. A shortcut recorded below keeps its own keys.")
                ) {
                    SettingsRow(symbol: "command", title: L("Hold"), subtitle: L("Click, then hold two or three of ⌃ ⌥ ⇧ ⌘ and let go.")) {
                        ModifierRecorder(modifiers: $preferences.arrangeModifiers)
                    }
                    ForEach(ArrangePlacement.Group.allCases, id: \.self) { group in
                        RowDivider()
                        HStack(spacing: 10) {
                            PlacementGlyph(placement: group.example)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(group.title)
                                Text(group.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 12)
                            RowToggle(isOn: Binding(
                                get: { preferences.isArrangeGroupOn(group) },
                                set: { preferences.setArrangeGroup(group, on: $0) }
                            ))
                            .environment(\.settingsRowTitle, group.title)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(minHeight: 42)
                    }
                }

                SettingsGroup(
                    title: L("Spacing"),
                    footer: L("Room left around arranged windows and between them. 0 fills the screen edge to edge.")
                ) {
                    SettingsRow(symbol: "square.dashed", title: L("Gap")) {
                        HStack(spacing: 10) {
                            Slider(value: gapBinding, in: Double(ArrangeGap.range.lowerBound)...Double(ArrangeGap.range.upperBound))
                                .frame(width: 160)
                                .accessibilityLabel(L("Gap"))
                            Text(verbatim: "\(preferences.arrangeGap) pt")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }

                ForEach(ArrangePlacement.Group.allCases.filter(preferences.isArrangeGroupOn), id: \.self) { group in
                    SettingsGroup(title: group.title, footer: footer(for: group)) {
                        let placements = ArrangePlacement.allCases.filter { $0.group == group }
                        ForEach(Array(placements.enumerated()), id: \.element) { index, placement in
                            if index > 0 { RowDivider() }
                            row(placement)
                        }
                        if group == .layouts {
                            RowDivider()
                            SettingsRow(
                                symbol: "display.2", title: L("Restore when displays change"),
                                subtitle: L("Puts the windows back where they were saved when the same displays are connected.")
                            ) {
                                RowToggle(isOn: $preferences.arrangeRestoresLayouts)
                            }
                        }
                    }
                }

                AccessibilityPermissionGroup(footer: L("Without it, Arrange cannot move windows."))
            }
            .disabled(!preferences.arrangeEnabled)
        }
    }

    private var gapBinding: Binding<Double> {
        Binding(get: { Double(preferences.arrangeGap) }, set: { preferences.arrangeGap = ArrangeGap.clamped(Int($0.rounded())) })
    }

    /// Under the last group shown, a word on shortcuts that do nothing.
    private func footer(for group: ArrangePlacement.Group) -> String? {
        group == ArrangePlacement.Group.allCases.last(where: preferences.isArrangeGroupOn)
            ? L("A shortcut that does nothing may already be used by another app.")
            : nil
    }

    /// Laid out as a settings row, with the placement's picture where a row's icon goes.
    private func row(_ placement: ArrangePlacement) -> some View {
        HStack(spacing: 10) {
            PlacementGlyph(placement: placement)
            Text(placement.title)
            Spacer(minLength: 12)
            ShortcutRecorder(shortcut: Binding(
                get: { preferences.arrangeShortcut(placement) },
                set: { preferences.setArrangeShortcut($0, for: placement) }
            ))
            .environment(\.settingsRowTitle, placement.title)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 42)
    }
}

extension ArrangePlacement.Group {
    var title: String {
        switch self {
        case .halves: L("Halves")
        case .quarters: L("Quarters")
        case .thirds: L("Thirds")
        case .whole: L("Size and position")
        case .displays: L("Displays")
        case .tiling: L("All windows")
        case .layouts: L("Layouts")
        }
    }

    var detail: String {
        switch self {
        case .halves: L("Left, right, top and bottom")
        case .quarters: L("The four corners")
        case .thirds: L("Thirds and two thirds")
        case .whole: L("Maximize, center and restore")
        case .displays: L("Move to the previous or next display")
        case .tiling: L("Tile, columns, rows and cascade")
        case .layouts: L("Save where every window is, and put them back")
        }
    }

    /// The placement whose picture stands for the group.
    var example: ArrangePlacement {
        switch self {
        case .halves: .leftHalf
        case .quarters: .topLeft
        case .thirds: .centerThird
        case .whole: .maximize
        case .displays: .nextDisplay
        case .tiling: .tileGrid
        case .layouts: .saveLayout
        }
    }
}

extension ArrangePlacement {
    var title: String {
        switch self {
        case .leftHalf: L("Left Half")
        case .rightHalf: L("Right Half")
        case .topHalf: L("Top Half")
        case .bottomHalf: L("Bottom Half")
        case .topLeft: L("Top Left")
        case .topRight: L("Top Right")
        case .bottomLeft: L("Bottom Left")
        case .bottomRight: L("Bottom Right")
        case .firstThird: L("First Third")
        case .centerThird: L("Center Third")
        case .lastThird: L("Last Third")
        case .firstTwoThirds: L("First Two Thirds")
        case .lastTwoThirds: L("Last Two Thirds")
        case .maximize: L("Maximize")
        case .center: L("Center")
        case .restore: L("Restore")
        case .previousDisplay: L("Previous Display")
        case .nextDisplay: L("Next Display")
        case .tileGrid: L("Tile All Windows")
        case .tileColumns: L("Windows in Columns")
        case .tileRows: L("Windows in Rows")
        case .cascade: L("Cascade Windows")
        case .saveLayout: L("Save Layout")
        case .restoreLayout: L("Restore Layout")
        }
    }

    /// The part of the screen it fills, as fractions from the top left; nil for those shown with a symbol.
    var glyphRect: CGRect? {
        let third: CGFloat = 1 / 3
        return switch self {
        case .leftHalf: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .firstThird: CGRect(x: 0, y: 0, width: third, height: 1)
        case .centerThird: CGRect(x: third, y: 0, width: third, height: 1)
        case .lastThird: CGRect(x: 2 * third, y: 0, width: third, height: 1)
        case .firstTwoThirds: CGRect(x: 0, y: 0, width: 2 * third, height: 1)
        case .lastTwoThirds: CGRect(x: third, y: 0, width: 2 * third, height: 1)
        case .maximize: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.6)
        default: nil
        }
    }

    var glyphSymbol: String {
        switch self {
        case .previousDisplay: "arrow.left.square"
        case .nextDisplay: "arrow.right.square"
        case .tileGrid: "square.grid.2x2"
        case .tileColumns: "rectangle.split.3x1"
        case .tileRows: "rectangle.split.1x2"
        case .cascade: "square.stack"
        case .saveLayout: "square.and.arrow.down"
        case .restoreLayout: "arrow.counterclockwise.square"
        default: "arrow.uturn.backward.square"
        }
    }
}

/// A tiny screen with the part the placement fills, in the row's icon spot; a symbol for the
/// placements that are not a part of the screen.
struct PlacementGlyph: View {
    private static let size = CGSize(width: 22, height: 15)
    private static let inset: CGFloat = 2
    let placement: ArrangePlacement

    var body: some View {
        Group {
            if let rect = placement.glyphRect {
                let inner = CGSize(width: Self.size.width - 2 * Self.inset, height: Self.size.height - 2 * Self.inset)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(.secondary, lineWidth: 1.2)
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(.secondary)
                        .frame(width: rect.width * inner.width, height: rect.height * inner.height)
                        .offset(x: Self.inset + rect.minX * inner.width, y: Self.inset + rect.minY * inner.height)
                }
                .frame(width: Self.size.width, height: Self.size.height)
            } else {
                Image(systemName: placement.glyphSymbol)
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
