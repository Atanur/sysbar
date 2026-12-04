import AppKit
import SysbarCore

/// Arrange's menu, from the island's button: every placement, in its groups, for the front window.
/// Sysbar's panel does not take the focus, so the front window is still the one it moves.
@MainActor
final class ArrangeMenu: NSObject {
    private let perform: (ArrangePlacement) -> Void

    init(perform: @escaping (ArrangePlacement) -> Void) {
        self.perform = perform
    }

    /// Opens the menu under the pointer.
    func show() {
        let menu = NSMenu(title: L("Arrange"))
        for (index, group) in ArrangePlacement.Group.allCases.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title: group.title))
            for placement in ArrangePlacement.allCases where placement.group == group {
                let item = NSMenuItem(title: placement.title, action: #selector(picked(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = placement.rawValue
                menu.addItem(item)
            }
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    @objc private func picked(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let placement = ArrangePlacement(rawValue: raw) else { return }
        perform(placement)
    }
}
