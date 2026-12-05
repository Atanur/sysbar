import AppKit
import SysbarCore

/// Sysbar's own commands that belong to no module: opening it, its settings, quitting. Each module
/// adds its commands itself.
@MainActor
struct CommandBarActions {
    let open: () -> Void
    let settings: () -> Void

    func items() -> [CommandItem] {
        [
            item("open", L("Open Sysbar"), "gauge.with.dots.needle.33percent", perform: open),
            item("settings", L("Sysbar Settings"), "gearshape", keywords: ["settings", "preferences"], perform: settings),
            item("quit", L("Quit Sysbar"), "xmark.circle") { NSApp.terminate(nil) },
        ]
    }

    private func item(
        _ id: String, _ title: String, _ symbol: String, keywords: [String] = [], perform: @escaping @MainActor () -> Void
    ) -> CommandItem {
        CommandItem(
            id: "sysbar:\(id)", title: title, subtitle: "Sysbar", icon: .symbol(symbol), keywords: keywords + ["sysbar"],
            action: .perform(perform)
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
