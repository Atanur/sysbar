import AppKit
import SwiftUI
import SysbarCore

/// The icons of the island's right ear that did not fit beside the others, in a small black bar under
/// the arrow while the pointer is on the arrow or on the bar. It never takes the keyboard.
@MainActor
final class OverflowPopup {
    private static let hideDelay: TimeInterval = 0.25
    private static let padding: CGFloat = 8
    private static let gapBelowStrip: CGFloat = 4

    private var panel: NSPanel?
    private var pendingHide: DispatchWorkItem?

    var isShown: Bool { panel != nil }

    /// Shows `entries` under `anchor` (the arrow's rect on screen).
    func show(_ entries: [IslandEntry], model: NotchFeatureModel, anchor: NSRect, scale: CGFloat, monochrome: Bool) {
        pendingHide?.cancel()
        guard panel == nil, !entries.isEmpty else { return }
        let side = NotchGeometry.featureIconSide(scale: scale)
        let width = NotchGeometry.earWidth(entries.map(\.core)) + 2 * Self.padding
        let height = side + 2 * Self.padding
        let content = HStack(spacing: NotchGeometry.featureIconGap) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                NotchItemView(
                    model: model, style: NotchItemStyle(slot: entry.core.slot, scale: scale, monochrome: monochrome)
                )
                .frame(width: entry.core.width, height: side)
            }
        }
        .padding(Self.padding)
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black))
        .environment(\.colorScheme, .dark)
        .onHover { [weak self] inside in inside ? self?.keep() : self?.scheduleHide() }

        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: content)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        var x = anchor.midX - width / 2
        if let frame = screen?.frame { x = min(max(x, frame.minX + 4), frame.maxX - width - 4) }
        panel.setFrame(
            NSRect(x: x, y: anchor.minY - Self.gapBelowStrip - height, width: width, height: height), display: true
        )
        panel.orderFrontRegardless()
        self.panel = panel
    }

    /// The pointer is on the arrow or the bar: it stays.
    func keep() { pendingHide?.cancel() }

    /// The pointer left the arrow or the bar: it goes a moment later, unless the pointer arrives on the other.
    func scheduleHide() {
        pendingHide?.cancel()
        let item = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hide() } }
        pendingHide = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: item)
    }

    func hide() {
        pendingHide?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}
