import SwiftUI
import SysbarCore

/// Arrange: the keys it is held with, the gap around windows, and the shortcut of each placement on a
/// page of its own. Without Accessibility, a notice says it cannot move windows.
struct ArrangeSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @State private var isTrusted = AccessibilityAccess.isGranted

    var body: some View {
        ExtensionPageScaffold(feature: .arrange, preferences: preferences, animating: isTrusted) {
            if !isTrusted {
                SettingsNotice(message: L("Without Accessibility, Arrange cannot move windows.")) {
                    Button(L("Allow…")) { AccessibilityAccess.ask() }
                }
            }
        } content: {
            SettingsGroup(
                footer: L("Press a half again for two thirds, then one third. Restore puts a window back where it was before it was first arranged.")
            ) {
                SettingsRow(title: L("Hold"), subtitle: L("Click, then hold two or three of ⌃ ⌥ ⇧ ⌘ and let go.")) {
                    ModifierRecorder(modifiers: $preferences.arrangeModifiers)
                }
                RowDivider()
                SubpageRow(
                    title: L("Shortcuts"),
                    value: L("%@ of %@ set", "\(setCount)", "\(ArrangePlacement.allCases.count)"),
                    description: L("Every shortcut is held with the keys you chose; the displays' add one more. A shortcut recorded here keeps its own keys, and one that does nothing may already be used by another app.")
                ) {
                    ArrangeShortcutsList(preferences: preferences)
                }
                RowDivider()
                SettingsRow(title: L("Gap"), subtitle: L("Room left around arranged windows and between them. 0 fills the screen edge to edge.")) {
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
                if preferences.isArrangeGroupOn(.layouts) {
                    RowDivider()
                    SettingsRow(title: L("Restore when displays change"),
                        subtitle: L("Puts the windows back where they were saved when the same displays are connected.")
                    ) {
                        RowToggle(isOn: $preferences.arrangeRestoresLayouts)
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                isTrusted = AccessibilityAccess.isGranted
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var setCount: Int {
        ArrangePlacement.allCases.filter { preferences.arrangeShortcut($0) != nil }.count
    }

    private var gapBinding: Binding<Double> {
        Binding(get: { Double(preferences.arrangeGap) }, set: { preferences.arrangeGap = ArrangeGap.clamped(Int($0.rounded())) })
    }
}

/// The placements, a group each: whether its shortcuts are used, and while they are, each one's keys.
struct ArrangeShortcutsList: View {
    @ObservedObject var preferences: Preferences

    var body: some View {
        ForEach(ArrangePlacement.Group.allCases, id: \.self) { group in
            SettingsGroup(title: group.title) {
                SettingsRow(title: L("Use these shortcuts"), subtitle: group.detail) {
                    RowToggle(isOn: Binding(
                        get: { preferences.isArrangeGroupOn(group) },
                        set: { preferences.setArrangeGroup(group, on: $0) }
                    ))
                }
                if preferences.isArrangeGroupOn(group) {
                    ForEach(ArrangePlacement.allCases.filter { $0.group == group }, id: \.self) { placement in
                        RowDivider()
                        row(placement)
                    }
                }
            }
        }
    }

    /// Laid out as a settings row, with the placement's picture of where it puts the window.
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
