import AppKit
import SysbarCore

/// Meetings: asks to record a call, records both sides, and writes it down on this Mac. Its glyph
/// shows by the notch while it records, writes or is done, or in a menu bar item when Sysbar is there.
@MainActor
final class MeetingsModule: NSObject, SysbarModule {
    let feature = FeatureID.meetings
    private unowned let host: ModuleHost
    private var menuBarItem: NSStatusItem?

    private(set) lazy var controller = MeetingController(preferences: host.preferences) { [weak self] activity in
        self?.show(activity)
    }

    init(host: ModuleHost) {
        self.host = host
    }

    func sync() {
        controller.sync()
        if controller.activity != nil || menuBarItem != nil { show(controller.activity) }
    }

    func appWillTerminate() { controller.appWillTerminate() }

    /// The recorded calls. The speech models stay while Dictation is on, which uses them too.
    var dataFolders: [URL] {
        [MeetingStore.directory] + (host.preferences.dictationEnabled ? [] : [DictationModelStore.directory])
    }

    var notchStatuses: [NotchStatusInfo] {
        guard let activity = controller.activity else { return [] }
        return [NotchStatusInfo(status: .meeting, title: L("Meetings"), value: Self.text(activity))]
    }

    func statusClicked(_ status: NotchStatus) -> Bool {
        guard status == .meeting else { return false }
        clicked()
        return true
    }

    func commandItems() -> [CommandItem] {
        guard case .recording(let app) = controller.activity else { return [] }
        return [sysbarCommand("meeting.stop", L("Stop Recording the %@ Call", app), "stop.circle", keywords: ["meeting", "call", "record"]) {
            [weak self] in self?.controller.stop()
        }]
    }

    /// A click on its glyph: stops the recording, shows the calls while one is written down, or opens
    /// the one just written down.
    private func clicked() {
        switch controller.activity {
        case .recording: controller.stop()
        case .writing: host.openSettings(page: .meetings)
        case .ready: controller.openReady()
        case nil: break
        }
    }

    @objc private func menuBarItemClicked() { clicked() }

    /// Its state, by the notch, or in the menu bar when Sysbar is there.
    private func show(_ activity: MeetingActivity?) {
        host.island.meeting = activity
        host.moduleChanged()
        guard !host.isInIsland, let activity else {
            menuBarItem.map(NSStatusBar.system.removeStatusItem)
            menuBarItem = nil
            return
        }
        let item = menuBarItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menuBarItem = item
        item.button?.target = self
        item.button?.action = #selector(menuBarItemClicked)
        let symbol = switch activity {
        case .recording: "record.circle"
        case .writing: "waveform"
        case .ready: "checkmark.circle"
        }
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: L("Meetings"))
        // The menu bar draws template images in its own ink; the recording light stays red.
        if case .recording = activity {
            image = NSImage(systemSymbolName: "record.circle.fill", accessibilityDescription: L("Meetings"))?
                .withSymbolConfiguration(.init(paletteColors: [.white, .systemRed]))
            image?.isTemplate = false
        }
        item.button?.image = image
        item.button?.imagePosition = .imageLeading
        item.button?.title = if case let .writing(_, progress) = activity {
            progress.formatted(.percent.precision(.fractionLength(0)))
        } else { "" }
        item.button?.toolTip = Self.text(activity)
    }

    /// What it is doing, in words for the tooltip and VoiceOver.
    static func text(_ activity: MeetingActivity) -> String {
        switch activity {
        case let .recording(app): L("Recording the %@ call. Click to stop.", app)
        case let .writing(app, progress):
            L("Writing down the %@ call", app) + " · " + progress.formatted(.percent.precision(.fractionLength(0)))
        case let .ready(_, app): L("The %@ call is written down. Click to open it.", app)
        }
    }
}
