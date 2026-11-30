import AppKit
import Combine
import SysbarCore

/// The timers' own menu bar item, beside Sysbar's, while Sysbar is in the menu bar: the first timer's
/// ring and time, and a ring for each other one. It exists only while Settings shows it.
@MainActor
final class TimerStatusItem: NSObject {
    private let timers: TimerController
    private var item: NSStatusItem?
    private var subscription: AnyCancellable?
    /// A click on it: the panel opens on the Timers tab, under this item.
    var onClick: (NSStatusBarButton) -> Void = { _ in }

    init(timers: TimerController) {
        self.timers = timers
        super.init()
    }

    func setShown(_ shown: Bool) {
        guard shown != (item != nil) else { return }
        guard shown else {
            subscription = nil
            item.map(NSStatusBar.system.removeStatusItem)
            item = nil
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.setAccessibilityLabel(L("Timers"))
        self.item = item
        // The tick moves `now` once a second; the item is drawn on the next turn, with the new values.
        subscription = timers.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.redraw() } }
        }
        redraw()
    }

    private func redraw() {
        guard let button = item?.button else { return }
        let rings = timers.rings
        button.image = TimerMenuBarImage.make(rings)
        let description = rings.map { "\($0.title) \($0.time)" }.joined(separator: ", ")
        button.toolTip = description.isEmpty ? L("Timers") : description
        button.setAccessibilityValue(description)
    }

    @objc private func clicked() {
        guard let button = item?.button else { return }
        onClick(button)
    }
}
