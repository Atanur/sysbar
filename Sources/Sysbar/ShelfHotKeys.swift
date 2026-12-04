import AppKit
import Carbon.HIToolbox
import SysbarCore

/// Global shortcuts for the stash, the clipboard history, the switcher and Arrange, registered together by the app. Carbon hot
/// keys need no permission and fire in any app.
@MainActor
final class ShelfHotKeys {
    static let newShelf: UInt32 = 1
    static let newShelfFromClipboard: UInt32 = 2
    static let clipboardHistory: UInt32 = 3
    static let switcher: UInt32 = 4
    static let switcherBackward: UInt32 = 5
    static let dictation: UInt32 = 6
    static let commandBar: UInt32 = 7
    /// The command bar's quick keys, its modifiers with 1 to 5, one per app slot.
    static let commandBarSlotBase: UInt32 = 40
    /// The keys 1 to 5 on the number row.
    static let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23]
    /// Arrange's shortcuts start here, one per placement in its declared order.
    static let arrangeBase: UInt32 = 100

    static func arrange(_ placement: ArrangePlacement) -> UInt32 {
        arrangeBase + UInt32(ArrangePlacement.allCases.firstIndex(of: placement) ?? 0)
    }

    static func placement(for id: UInt32) -> ArrangePlacement? {
        guard id >= arrangeBase else { return nil }
        let index = Int(id - arrangeBase)
        return ArrangePlacement.allCases.indices.contains(index) ? ArrangePlacement.allCases[index] : nil
    }

    private static weak var current: ShelfHotKeys?

    private let onTrigger: (UInt32) -> Void
    /// A shortcut's key was let go, for the ones that act while held.
    private let onRelease: (UInt32) -> Void
    private var handler: EventHandlerRef?
    private var registered: [EventHotKeyRef] = []
    private var applied: [UInt32: KeyShortcut] = [:]
    /// The shortcuts that could not be registered, as another app already owns them.
    private(set) var failed: Set<UInt32> = []

    init(onTrigger: @escaping (UInt32) -> Void, onRelease: @escaping (UInt32) -> Void = { _ in }) {
        self.onTrigger = onTrigger
        self.onRelease = onRelease
        Self.current = self
    }

    /// Registers exactly these shortcuts, replacing the earlier ones. Nothing happens when they are unchanged.
    func apply(_ shortcuts: [UInt32: KeyShortcut]) {
        guard shortcuts != applied else { return }
        applied = shortcuts
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        failed = []
        guard !shortcuts.isEmpty else { return }
        if handler == nil {
            var specs = [
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
            ]
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &id
                )
                let number = id.id
                let released = GetEventKind(event) == UInt32(kEventHotKeyReleased)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let keys = ShelfHotKeys.current else { return }
                        released ? keys.onRelease(number) : keys.onTrigger(number)
                    }
                }
                return noErr
            }, specs.count, &specs, nil, &handler)
        }
        for (number, shortcut) in shortcuts {
            var ref: EventHotKeyRef?
            // A shortcut another app already owns fails here; the feature just does not get it.
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode), Self.carbonModifiers(shortcut.modifiers),
                EventHotKeyID(signature: OSType(0x5342_5348), id: number), GetApplicationEventTarget(), 0, &ref
            )
            if status == noErr, let ref { registered.append(ref) } else { failed.insert(number) }
        }
    }

    private static func carbonModifiers(_ raw: UInt) -> UInt32 {
        let flags = NSEvent.ModifierFlags(rawValue: raw)
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }
}
