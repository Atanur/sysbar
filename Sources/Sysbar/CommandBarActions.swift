import SysbarCore

/// Sysbar's own actions in the command bar, for the features turned on now. What they do is left to
/// `perform`, which the app gives, so this only says what is offered and how it is named.
@MainActor
struct CommandBarActions {
    enum Action {
        case section(PopoverSection)
        case arrange(ArrangePlacement)
        case clipboardHistory, newStash, clipboardToStash
        case startFocus, stopFocus, stopwatch
        case keepAwake(KeepAwakeDuration)
        case stopKeepingAwake
        case stopRecording
        case settings, quit
    }

    let preferences: Preferences
    let timers: TimerController
    let keepAwake: KeepAwakeController
    let meetings: MeetingController
    let perform: (Action) -> Void

    func items() -> [CommandItem] {
        var items = [
            item("open", L("Open Sysbar"), "gauge.with.dots.needle.33percent", .section(.system)),
            item("settings", L("Sysbar Settings"), "gearshape", .settings, keywords: ["settings", "preferences"]),
            item("quit", L("Quit Sysbar"), "xmark.circle", .quit),
        ]
        if preferences.timerEnabled { items += timerItems() }
        if preferences.showsKeepAwakeButton { items += keepAwakeItems() }
        if preferences.clipboardHistoryEnabled {
            items.append(item("clipboard", L("Show Clipboard History"), "doc.on.clipboard", .clipboardHistory, keywords: ["clipboard", "paste"]))
        }
        if preferences.shelfEnabled {
            items.append(item("stash.new", L("New Stash"), Stash.symbol, .newStash, keywords: ["stash"]))
            items.append(item("stash.clipboard", L("Add Clipboard to Stash"), Stash.symbol, .clipboardToStash, keywords: ["stash", "clipboard"]))
        }
        if preferences.arrangeEnabled { items += arrangeItems() }
        if case .recording(let app) = meetings.activity {
            items.append(item("meeting.stop", L("Stop Recording the %@ Call", app), "stop.circle", .stopRecording, keywords: ["meeting", "call", "record"]))
        }
        return items
    }

    private func timerItems() -> [CommandItem] {
        var items = [item("timers", L("Timers"), "timer", .section(.timer), keywords: ["timer", "countdown"])]
        items.append(timers.isFocusing
            ? item("focus.stop", L("Stop Focus"), "stop.circle", .stopFocus, keywords: ["focus", "pomodoro"])
            : item("focus.start", L("Start Focus"), "brain.head.profile", .startFocus, keywords: ["focus", "pomodoro"]))
        let running = timers.board.stopwatch?.clock.isRunning == true
        items.append(item(
            "stopwatch", running ? L("Pause the Stopwatch") : L("Start the Stopwatch"), "stopwatch", .stopwatch,
            keywords: ["stopwatch", L("Stopwatch")]
        ))
        return items
    }

    private func keepAwakeItems() -> [CommandItem] {
        let words = ["keep awake", "caffeinate", "awake", L("Keep awake")]
        var items = [
            item("awake.1h", L("Keep Awake for 1 Hour"), "cup.and.saucer", .keepAwake(.oneHour), keywords: words),
            item("awake.4h", L("Keep Awake for 4 Hours"), "cup.and.saucer", .keepAwake(.fourHours), keywords: words),
            item("awake.on", L("Keep Awake Until Turned Off"), "cup.and.saucer", .keepAwake(.untilOff), keywords: words),
        ]
        if keepAwake.isActive {
            items.append(item("awake.stop", L("Stop Keeping Awake"), "moon.zzz", .stopKeepingAwake, keywords: words))
        }
        return items
    }

    private func arrangeItems() -> [CommandItem] {
        ArrangePlacement.allCases.filter { preferences.isArrangeGroupOn($0.group) }.map { placement in
            CommandItem(
                id: "sysbar:arrange.\(placement.rawValue)", title: placement.title, subtitle: L("Arrange"),
                icon: .symbol(placement.group.commandSymbol), keywords: ["window", "arrange", L("Arrange")],
                action: .perform { perform(.arrange(placement)) }
            )
        }
    }

    private func item(_ id: String, _ title: String, _ symbol: String, _ action: Action, keywords: [String] = []) -> CommandItem {
        CommandItem(
            id: "sysbar:\(id)", title: title, subtitle: "Sysbar", icon: .symbol(symbol), keywords: keywords + ["sysbar"],
            action: .perform { perform(action) }
        )
    }
}

extension ArrangePlacement.Group {
    var commandSymbol: String {
        switch self {
        case .halves: "rectangle.split.2x1"
        case .quarters: "rectangle.split.2x2"
        case .thirds: "rectangle.split.3x1"
        case .whole: "macwindow"
        case .displays: "display.2"
        case .tiling: "square.grid.2x2"
        case .layouts: "rectangle.3.group"
        }
    }
}
