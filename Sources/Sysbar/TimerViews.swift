import AppKit
import SwiftUI
import SysbarCore

extension TimerRing.Kind {
    /// Focus is orange, a break green, a countdown the text's own colour and the stopwatch blue.
    var color: Color {
        switch self {
        case .focus: .orange
        case .rest: .green
        case .countdown: .primary
        case .stopwatch: .cyan
        }
    }

    var nsColor: NSColor {
        switch self {
        case .focus: .systemOrange
        case .rest: .systemGreen
        case .countdown: .labelColor
        case .stopwatch: .systemCyan
        }
    }
}

/// How the closed island's timers item is laid out: a ring per timer, up to three, side by side.
enum TimerRings {
    static let maxShown = 3
    /// A ring's width relative to an icon's.
    static let ringFraction: CGFloat = 0.62
    static let gap: CGFloat = 3

    static func width(count: Int, side: CGFloat) -> CGFloat {
        let shown = min(max(count, 1), maxShown)
        guard shown > 1 else { return side }
        let ring = side * ringFraction
        return ring * CGFloat(shown) + gap * CGFloat(shown - 1) + (side - ring)
    }
}

/// One progress ring: a faint track and the part done, starting at the top.
struct TimerRingView: View {
    let ring: TimerRing
    var monochrome = false
    var lineWidth: CGFloat = 2.2

    var body: some View {
        let tint = monochrome ? Color.primary : ring.kind.color
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, ring.progress))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .opacity(ring.isPaused ? 0.45 : 1)
    }
}

/// The closed island's timers: only the rings, no names or times. Resting the pointer shows those.
struct TimerRingsView: View {
    @ObservedObject var timers: TimerController
    let side: CGFloat
    var monochrome = false

    var body: some View {
        let rings = Array(timers.rings.prefix(TimerRings.maxShown))
        HStack(spacing: TimerRings.gap) {
            ForEach(rings) { ring in
                TimerRingView(ring: ring, monochrome: monochrome)
                    .frame(width: side * TimerRings.ringFraction, height: side * TimerRings.ringFraction)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Timers"))
        .accessibilityValue(timers.rings.map { "\($0.title) \($0.time)" }.joined(separator: ", "))
    }
}

/// What resting the pointer on the island shows: a row per timer with its name, time and the quick
/// actions. A click anywhere else in it opens the panel on the timers.
struct TimerPreview: View {
    static let width: CGFloat = 340

    @ObservedObject var timers: TimerController
    let onOpen: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(timers.rings.enumerated()), id: \.element.id) { index, ring in
                if index > 0 { Divider().opacity(0.4) }
                TimerRingRow(timers: timers, ring: ring)
            }
        }
        .padding(.horizontal, 6)
        .frame(width: Self.width)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }
}

/// One timer as a row: its ring, name and detail, time, and buttons to pause it, add a minute to a
/// countdown, or start the pomodoro's next part. With `removable`, a countdown can be removed too, and
/// the stopwatch can take a lap or be reset.
struct TimerRingRow: View {
    @ObservedObject var timers: TimerController
    let ring: TimerRing
    var removable = false

    var body: some View {
        HStack(spacing: 10) {
            TimerRingView(ring: ring).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(ring.title).font(.callout.weight(.semibold)).lineLimit(1)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Text(ring.time).font(.callout.weight(.semibold)).monospacedDigit()
                .foregroundStyle(ring.isPaused ? .secondary : .primary)
            actions
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .contain)
    }

    /// The round and what the user is focusing on, for the pomodoro.
    private var detail: String? {
        guard ring.id == TimerRing.focusID, let focus = timers.board.focus else { return nil }
        let round = L("Round %1$@ of %2$@", "\(focus.round)", "\(timers.plan.rounds)")
        return focus.label.isEmpty ? round : "\(round) · \(focus.label)"
    }

    @ViewBuilder
    private var actions: some View {
        switch ring.kind {
        case .focus, .rest:
            if ring.isFinished {
                TimerChipButton(title: L("Next"), symbol: "forward.end.fill") { timers.advanceFocus() }
            } else {
                pauseButton { timers.toggleFocusPause() }
            }
        case .countdown:
            if let id = UUID(uuidString: ring.id) {
                if !ring.isFinished { pauseButton { timers.toggleCountdownPause(id) } }
                TimerChipButton(title: "+1", symbol: nil) { timers.extendCountdown(id, by: 60) }
                    .accessibilityLabel(L("Add a minute"))
                if removable || ring.isFinished {
                    TimerChipButton(title: nil, symbol: "xmark") { timers.removeCountdown(id) }
                        .accessibilityLabel(L("Remove"))
                }
            }
        case .stopwatch:
            pauseButton { timers.toggleStopwatch() }
            if removable {
                TimerChipButton(title: L("Lap"), symbol: nil) { timers.lapStopwatch() }
                    .disabled(ring.isPaused)
                TimerChipButton(title: nil, symbol: "xmark") { timers.resetStopwatch() }
                    .accessibilityLabel(L("Reset"))
            }
        }
    }

    private func pauseButton(action: @escaping () -> Void) -> some View {
        TimerChipButton(title: nil, symbol: ring.isPaused ? "play.fill" : "pause.fill", action: action)
            .accessibilityLabel(ring.isPaused ? L("Resume") : L("Pause"))
    }
}

/// A small rounded button of the preview and the timers page.
struct TimerChipButton: View {
    let title: String?
    let symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.caption2) }
                if let title { Text(title).font(.caption.weight(.semibold)) }
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 26, minHeight: 22)
            .background(Capsule().fill(Color.primary.opacity(0.12)))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleButtonStyle(scale: 0.92))
    }
}

/// The timers' own menu bar item: the first timer's ring and time, and a ring for each other one.
enum TimerMenuBarImage {
    private static let height: CGFloat = 18
    private static let ring: CGFloat = 12
    private static let lineWidth: CGFloat = 1.8
    private static let spacing: CGFloat = 4

    /// Drawn when shown, so the text follows the menu bar's light or dark look. With no timers it is a
    /// plain timer symbol.
    static func make(_ rings: [TimerRing]) -> NSImage {
        guard let first = rings.first else {
            let image = NSImage(systemSymbolName: "timer", accessibilityDescription: L("Timers")) ?? NSImage()
            image.isTemplate = true
            return image
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let text = NSAttributedString(string: first.time, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        let others = Array(rings.dropFirst().prefix(TimerRings.maxShown - 1))
        let textSize = text.size()
        let width = ring + spacing + ceil(textSize.width) + CGFloat(others.count) * (ring + spacing)
        return NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            draw(first, at: 0)
            text.draw(at: NSPoint(x: ring + spacing, y: (height - textSize.height) / 2))
            var x = ring + spacing + ceil(textSize.width) + spacing
            for other in others {
                draw(other, at: x)
                x += ring + spacing
            }
            return true
        }
    }

    private static func draw(_ timer: TimerRing, at x: CGFloat) {
        let rect = NSRect(x: x + lineWidth / 2, y: (height - ring) / 2 + lineWidth / 2, width: ring - lineWidth, height: ring - lineWidth)
        let alpha: CGFloat = timer.isPaused ? 0.45 : 1
        let track = NSBezierPath(ovalIn: rect)
        track.lineWidth = lineWidth
        NSColor.labelColor.withAlphaComponent(0.22 * alpha).setStroke()
        track.stroke()
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: NSPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2,
            startAngle: 90, endAngle: 90 - 360 * max(0.02, timer.progress), clockwise: true
        )
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        timer.kind.nsColor.withAlphaComponent(alpha).setStroke()
        arc.stroke()
    }
}
