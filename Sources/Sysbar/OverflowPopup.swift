import AppKit
import SwiftUI
import SysbarCore

/// The icons of the island's right ear that did not fit beside the others, in a small black capsule beside
/// the arrow, in the strip's row, which grows out of the arrow while the pointer is on the arrow or on the bar. It never takes the keyboard.
@MainActor
final class OverflowPopup {
    private static let hideDelay: TimeInterval = 0.25
    private static let padding: CGFloat = 8
    private static let gapBesideArrow: CGFloat = 4
    private static let motion: TimeInterval = 0.18

    private var panel: NSPanel?
    private var pendingHide: DispatchWorkItem?

    var isShown: Bool { panel != nil }

    /// Shows `entries` to the right of `anchor` (the arrow's rect on screen), in the strip's row.
    func show(_ entries: [IslandEntry], model: NotchFeatureModel, anchor: NSRect, scale: CGFloat, monochrome: Bool) {
        let side = NotchGeometry.featureIconSide(scale: scale)
        let width = NotchGeometry.earWidth(entries.map(\.core))
        let row = HStack(spacing: NotchGeometry.featureIconGap) {
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                NotchItemView(
                    model: model, style: NotchItemStyle(slot: entry.core.slot, scale: scale, monochrome: monochrome)
                )
                .frame(width: entry.core.width, height: side)
            }
        }
        present(AnyView(row), width: width, contentHeight: side, anchor: anchor, toTheLeft: false, isEmpty: entries.isEmpty)
    }

    /// Shows the readouts that did not fit, as `image` (at its own size times `scale`), to the left of `anchor`.
    func show(readouts image: NSImage, anchor: NSRect, scale: CGFloat) {
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let view = Image(nsImage: image).resizable().foregroundStyle(.white).frame(width: size.width, height: size.height)
        present(AnyView(view), width: size.width, contentHeight: size.height, anchor: anchor, toTheLeft: true, isEmpty: false)
    }

    private func present(
        _ inner: AnyView, width contentWidth: CGFloat, contentHeight: CGFloat, anchor: NSRect, toTheLeft: Bool, isEmpty: Bool
    ) {
        pendingHide?.cancel()
        guard panel == nil, !isEmpty else { return }
        let width = contentWidth + 2 * Self.padding
        let height = max(contentHeight + 2 * Self.padding, anchor.height)
        let content = inner
            .padding(Self.padding)
            .frame(width: width, height: height)
            .background(Capsule().fill(Color.black))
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
        let host = NSHostingView(rootView: content)
        host.wantsLayer = true
        panel.contentView = host
        panel.contentView?.layer?.masksToBounds = true
        let edge = toTheLeft ? anchor.minX - Self.gapBesideArrow : anchor.maxX + Self.gapBesideArrow
        let target = NSRect(x: toTheLeft ? edge - width : edge, y: anchor.midY - height / 2, width: width, height: height)
        // It grows out of the arrow: the same height, no width, and fades in.
        panel.setFrame(NSRect(x: edge - (toTheLeft ? 1 : 0), y: target.minY, width: 1, height: height), display: true)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.motion
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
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
        guard let closing = panel else { return }
        panel = nil
        let collapsed = NSRect(x: closing.frame.midX, y: closing.frame.minY, width: 1, height: closing.frame.height)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.motion
            closing.animator().setFrame(collapsed, display: true)
            closing.animator().alphaValue = 0
        }, completionHandler: { closing.orderOut(nil) })
    }
}
