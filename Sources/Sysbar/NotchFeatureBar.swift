import AppKit
import SwiftUI
import SysbarCore

/// One feature icon of the island: the tab it opens and what its icon shows.
struct NotchFeature: Equatable {
    enum Kind: Equatable {
        case stash(items: Int)
        case clipboard
        /// How many timers there are; each is a ring while closed.
        case timer(count: Int)
        /// What the fans do and how hard, and the heat warning's level while it warns.
        case fans(state: FanState, load: Double, heat: LoadLevel?)
        case keepAwake(isActive: Bool)
        case keyboardLight(isOn: Bool)
        /// The coding tools with limits, each with the ring of its most used one; none while nothing is read.
        case agentUsage(icons: [AgentIslandIcon])
        /// What one extension shows beside the notch; nil while it shows nothing there.
        case extensionValue(ExtensionIslandValue?)
    }

    let section: PopoverSection
    let kind: Kind
    var item: NotchItem { section.notchItem }
    /// The state in words, for the tooltip and for VoiceOver; empty when there is none.
    let value: String

    /// Whether what the icon shows applies, for an item shown only while it does: the heat warning or
    /// fans set by hand, or the Mac kept awake.
    var isActive: Bool {
        switch kind {
        case let .fans(state, _, heat): heat != nil || state == .manual
        case .keepAwake(let isActive): isActive
        case .keyboardLight(let isOn): isOn
        case .agentUsage(let icons): icons.contains { $0.level != .normal }
        case .extensionValue(let value): value != nil
        case .timer(let count): count > 0
        case .stash(let items): items > 0
        case .clipboard: false
        }
    }
}

extension PopoverSection {
    /// The item this tab is in the island's ears.
    nonisolated var notchItem: NotchItem {
        switch self {
        case .system: .system
        case .fans: .temperature
        case .keepAwake: .keepAwake
        case .keyboardLight: .keyboardLight
        case .stash: .stash
        case .clipboard: .clipboard
        case .timer: .timer
        case .agentUsage: .agentUsage
        case .extensionTab: .extensions
        }
    }
}

extension NotchItem {
    /// The tab the item opens; nil for a glyph, which is not a tab.
    var section: PopoverSection? {
        switch self {
        case .system: .system
        case .temperature: .fans
        case .keepAwake: .keepAwake
        case .keyboardLight: .keyboardLight
        case .stash: .stash
        case .clipboard: .clipboard
        case .timer: .timer
        case .agentUsage: .agentUsage
        case .extensions, .dictation, .meetings, .switcher, .commandBar, .arrange: nil
        }
    }

    /// The feature's page in Settings, for the item's name and icon in the ears' settings.
    var page: SettingsPage? {
        switch self {
        case .system, .stash, .clipboard, .timer, .extensions: nil
        case .temperature: .fans
        case .keepAwake: .keepAwake
        case .agentUsage: .agentUsage
        case .keyboardLight: .keyboardLight
        case .dictation: .dictation
        case .meetings: .meetings
        case .switcher: .switcher
        case .commandBar: .commandBar
        case .arrange: .arrange
        }
    }

    @MainActor var title: String { self == .extensions ? L("Extensions") : page?.title ?? section?.title ?? "" }
    @MainActor var symbol: String { self == .extensions ? "puzzlepiece.extension" : page?.symbol ?? section?.symbol ?? "circle" }
}

/// Dictation's glyph: a red microphone whose halo follows the voice while recording, and a waveform
/// that pulses while the words are worked out.
struct DictationGlyph: View {
    let indicator: DictationIndicator?

    var body: some View {
        switch indicator {
        case .recording(let level):
            Image(systemName: "mic.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.red))
                .background(Circle().fill(Color.red.opacity(0.35)).scaleEffect(1 + CGFloat(level) * 0.6))
                .animation(.easeOut(duration: 0.08), value: level)
        case .transcribing:
            Image(systemName: "waveform")
                .font(.callout)
                .symbolEffect(.variableColor.iterative, isActive: true)
        case nil:
            EmptyView()
        }
    }
}

/// Meetings' glyph: a red dot that breathes slowly while a call is recorded, like a camera's recording
/// light; a ring that fills while it is written down; a tick once it is.
struct MeetingGlyph: View {
    let activity: MeetingActivity?

    var body: some View {
        switch activity {
        case .recording, nil:
            RecordingLight()
        case let .writing(_, progress):
            ZStack {
                Circle().stroke(Color.primary.opacity(0.25), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: max(0.03, progress))
                    .stroke(Color.primary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: progress)
                Image(systemName: "waveform").font(.system(size: 7, weight: .bold))
            }
            .frame(width: 15, height: 15)
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(.green)
        }
    }
}

private struct RecordingLight: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        Circle()
            .fill(Color.red)
            .frame(width: 9, height: 9)
            .opacity(dim ? 0.45 : 1)
            .padding(3)
            .overlay(Circle().strokeBorder(Color.red.opacity(0.5), lineWidth: 1.5))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// A glyph of an ear that is not a tab, a recording's or a launcher's: what it shows, and the words
/// for the tooltip and VoiceOver.
struct NotchStatusInfo: Equatable {
    let status: NotchStatus
    /// Whether what it shows applies: a recording's glyph is there only while it does.
    var isActive = true
    let title: String
    let value: String
}

/// What the ears show and do: the features on offer, the status glyphs, the tab the open island is on, and the click.
@MainActor
final class NotchFeatureModel: ObservableObject {
    /// The features that are on, whichever ear they are in and whether or not they show while closed.
    @Published var features: [NotchFeature] = []
    /// The glyphs on offer now: the recordings going on and the launchers of the features that are on.
    @Published var statuses: [NotchStatusInfo] = []
    /// The tab the open island shows, marked on its item.
    @Published var active: PopoverSection?
    /// The timers, whose rings the timers' item shows while there are any.
    var timers: TimerController?
    /// Dictation's state, which its glyph by the notch shows while it records or works.
    @Published var dictation: DictationIndicator?
    /// Meetings' state, which its glyph by the notch shows while it records, writes down, or is done.
    @Published var meeting: MeetingActivity?
    var onSelect: (PopoverSection) -> Void = { _ in }
    var onStatus: (NotchStatus) -> Void = { _ in }
}

/// How one ear item is drawn; a change redraws it.
struct NotchItemStyle: Equatable {
    var slot: NotchSlot
    /// The readouts' image for the System item, if it has readouts to show; without, it is an icon.
    var readouts: NSImage?
    /// The icons' size relative to the default.
    var scale: CGFloat = 1
    /// One ink for every icon, apart from the heat warning, which keeps its colour.
    var monochrome = false
    /// The island is open: the System item is then a tab, and not the island's one button.
    var open = false
    /// What the readouts say, for VoiceOver.
    var summary = ""
    /// The layout item, nil for a status glyph.
    var item: NotchItem? { if case .item(let item) = slot { item } else { nil } }
}

/// One item of an ear: the readouts' bars, a feature's icon drawn with the same symbols as the
/// tabs, or a status glyph. Clicking an item opens the island on its tab, or closes it when that tab is
/// already open; a glyph opens the System page with its panel unfolded.
struct NotchItemView: View {
    @ObservedObject var model: NotchFeatureModel
    let style: NotchItemStyle
    /// Called as the pointer enters and leaves the item; only the overflow arrow uses it.
    var onHover: ((Bool) -> Void)?

    private var side: CGFloat { NotchGeometry.featureIconSide(scale: style.scale) }
    private var section: PopoverSection {
        if case .extensionItem(let id) = style.slot { return .extensionTab(id) }
        return style.item?.section ?? .system
    }
    private var feature: NotchFeature? { model.features.first { $0.section == section } }
    private var statusInfo: NotchStatusInfo? {
        guard case .status(let status) = style.slot else { return nil }
        return model.statuses.first { $0.status == status }
    }

    var body: some View {
        if style.slot == .overflow || style.slot == .overflowReadouts {
            overflowArrow
        } else if case .status(let status) = style.slot {
            statusButton(status)
        } else {
            itemButton
        }
    }

    /// The arrow for the icons that did not fit; hovering it shows them.
    private var overflowArrow: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 9 * style.scale, weight: .bold))
            .frame(width: side, height: side)
            .contentShape(Rectangle())
            .onHover { onHover?($0) }
            .accessibilityLabel(L("More"))
            .opacity(model.active != nil ? Self.unselectedOpacity : 1)
    }

    private var itemButton: some View {
        let isActive = model.active == section
        return Button { model.onSelect(section) } label: {
            label.opacity(model.active != nil && !isActive ? Self.unselectedOpacity : 1)
        }
            .animation(.easeOut(duration: 0.15), value: model.active)
            .buttonStyle(PressScaleButtonStyle(scale: 0.9))
            .help([title, value].filter { !$0.isEmpty }.joined(separator: " · "))
            .accessibilityLabel(title)
            .accessibilityValue(value)
            .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// A recording's glyph, in its own colours, or a launcher's, in the icons' ink.
    private func statusButton(_ status: NotchStatus) -> some View {
        let info = statusInfo
        return Button { model.onStatus(status) } label: {
            statusGlyph(status)
                .scaleEffect(style.scale)
                .opacity(status.item.kind == .launcher && model.active != nil ? Self.unselectedOpacity : 1)
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.9))
        .help([info?.title, info?.value].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        .accessibilityLabel(info?.title ?? "")
        .accessibilityValue(info?.value ?? "")
    }

    @ViewBuilder
    private func statusGlyph(_ status: NotchStatus) -> some View {
        switch status {
        case .dictation:
            DictationGlyph(indicator: model.dictation)
        case .meeting:
            MeetingGlyph(activity: model.meeting)
        case .switcher, .commandBar, .arrange:
            Image(systemName: status.item.symbol)
                .font(.callout)
                .foregroundStyle(.primary)
        }
    }

    /// Closed, the readouts are the one button for the island; open, the button for the System tab.
    private var title: String {
        style.item == .system && !style.open ? "Sysbar" : section.title
    }

    private var value: String { style.item == .system ? style.summary : feature?.value ?? "" }

    /// The open island marks its tab by fading the other items, not with a backdrop.
    static let unselectedOpacity = 0.4

    @ViewBuilder
    private var label: some View {
        if style.item == .system, let image = style.readouts {
            // The capsule reaches past the bars into the gap beside them.
            Image(nsImage: image)
                .renderingMode(image.isTemplate ? .template : .original)
                .resizable()
                .frame(width: image.size.width * style.scale, height: image.size.height * style.scale)
                .foregroundStyle(.primary)
                .padding(.horizontal, NotchGeometry.highlightPadding)
                .frame(height: max(side, image.size.height * style.scale))
                .contentShape(Capsule())
        } else if style.item == .timer, case .timer(let count)? = feature?.kind, count > 0, let timers = model.timers {
            TimerRingsView(timers: timers, side: side, monochrome: style.monochrome)
                .frame(width: TimerRings.width(count: count, side: side), height: side)
                .contentShape(Capsule())
        } else if style.item == .agentUsage, case .agentUsage(let icons)? = feature?.kind, !icons.isEmpty {
            AgentIslandIcons(icons: icons, side: side, monochrome: style.monochrome)
                .frame(width: AgentIslandIcons.width(count: icons.count, side: side), height: side)
                .contentShape(Capsule())
        } else if case .extensionValue(let value)? = feature?.kind, let value {
            ExtensionIslandStrip(values: [value], side: side)
                .frame(width: ExtensionIslandStrip.width([value], side: side), height: side)
                .contentShape(Capsule())
        } else {
            icon
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
    }

    /// The icon at the chosen size, in one ink, but for the fans', which takes the heat warning's
    /// colour and fills while set by hand, and keep awake's, which takes the accent while it is on.
    @ViewBuilder
    private var icon: some View {
        switch feature?.kind {
        case let .fans(state, load, heat)?:
            FanIcon(
                state: state, load: load,
                automaticStyle: heat.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.primary),
                isHeatWarning: heat != nil, showsState: !style.monochrome
            )
            .font(.callout)
            .scaleEffect(style.scale)
        case .keepAwake(let isActive)?:
            KeepAwakeIcon(isKeptAwake: isActive, size: 13)
                .foregroundStyle(isActive && !style.monochrome ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .scaleEffect(style.scale)
        case .keyboardLight(let isOn)?:
            Image(systemName: isOn ? "light.max" : "light.min").font(.callout)
                .foregroundStyle(isOn && !style.monochrome ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .scaleEffect(style.scale)
        default:
            Image(systemName: section.symbol).font(.callout).foregroundStyle(.primary)
                .scaleEffect(style.scale)
                .saturation(style.monochrome ? 0 : 1)
        }
    }
}

/// Takes the click that brings the island forward, as the panel does not become active.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// What the extensions show beside the notch: each one's icon and its few characters, side by side.
/// Its width is measured the same way it is drawn, so the island makes room for exactly it.
struct ExtensionIslandStrip: View {
    let values: [ExtensionIslandValue]
    let side: CGFloat

    private static let gap: CGFloat = 6
    private static let iconText: CGFloat = 3

    private static func font(_ side: CGFloat) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: (side * 0.5).rounded(), weight: .medium)
    }

    private static func textWidth(_ text: String, side: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: font(side)]).width)
    }

    private static func iconWidth(_ value: ExtensionIslandValue, side: CGFloat) -> CGFloat {
        value.symbol == nil ? 0 : (side * 0.8).rounded()
    }

    private static func itemWidth(_ value: ExtensionIslandValue, side: CGFloat) -> CGFloat {
        let icon = iconWidth(value, side: side)
        let text = textWidth(value.text, side: side)
        return icon + text + (icon > 0 && text > 0 ? iconText : 0)
    }

    static func width(_ values: [ExtensionIslandValue], side: CGFloat) -> CGFloat {
        let items = values.map { itemWidth($0, side: side) }
        return max(items.reduce(0, +) + gap * CGFloat(max(items.count - 1, 0)) + side * 0.3, side)
    }

    var body: some View {
        HStack(spacing: Self.gap) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                HStack(spacing: Self.iconText) {
                    if let symbol = value.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: (side * 0.55).rounded()))
                            .frame(width: Self.iconWidth(value, side: side))
                    }
                    if !value.text.isEmpty {
                        Text(value.text)
                            .font(Font(Self.font(side)))
                            .lineLimit(1)
                            .fixedSize()
                            .frame(width: Self.textWidth(value.text, side: side))
                    }
                }
            }
        }
        .foregroundStyle(.primary)
    }
}
