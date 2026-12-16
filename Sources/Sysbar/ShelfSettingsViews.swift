import AppKit
import SwiftUI
import SysbarCore
import UniformTypeIdentifiers

extension ShelfModifier {
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .shift: .shift
        case .option: .option
        case .control: .control
        case .command: .command
        }
    }

    var title: String {
        switch self {
        case .shift: "⇧ " + L("Shift")
        case .option: "⌥ " + L("Option")
        case .control: "⌃ " + L("Control")
        case .command: "⌘ " + L("Command")
        }
    }
}

extension DragShake.Sensitivity {
    var title: String {
        switch self {
        case .low: L("Low")
        case .standard: L("Default")
        case .high: L("High")
        }
    }
}

/// Records a global shortcut: click, then press the keys. Escape cancels; Delete, or the ✕ beside it, removes it.
struct ShortcutRecorder: View {
    @Binding var shortcut: KeyShortcut?
    /// A function key alone is refused too, for a shortcut whose modifiers have to be held.
    var needsModifier = false
    @State private var recording = false
    @State private var monitor: Any?
    @Environment(\.settingsRowTitle) private var title

    var body: some View {
        HStack(spacing: 6) {
            Button(recording ? L("Type shortcut…") : shortcut?.display ?? L("Record shortcut")) {
                recording ? stop() : start()
            }
            // Named after what it sets; the key combination is its value.
            .accessibilityLabel(title.isEmpty ? L("Record shortcut") : title)
            .accessibilityValue(shortcut?.display ?? "")
            // Without a shortcut a feature is still there, in the Command Bar and the island.
            if shortcut != nil, !recording {
                Button {
                    shortcut = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L("Remove shortcut"))
                .accessibilityLabel(L("Remove shortcut"))
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.keyCode {
        case 53: return stop()
        // Delete alone clears; with modifiers it is a shortcut like any other.
        case 51, 117 where flags.isEmpty:
            shortcut = nil
            return stop()
        default: break
        }
        let key = Self.name(of: event)
        // A bare letter or ⇧ plus a letter would swallow typing in every app.
        let isFunctionKey = key.hasPrefix("F") && key.count > 1 && !needsModifier
        guard isFunctionKey || !flags.intersection([.command, .option, .control]).isEmpty else {
            return NSSound.beep()
        }
        shortcut = KeyShortcut(keyCode: event.keyCode, modifiers: flags.rawValue, key: key)
        stop()
    }

    static func name(of event: NSEvent) -> String {
        let names: [UInt16: String] = [
            49: "Space", 36: "↩", 48: "⇥", 51: "⌫", 117: "⌦", 123: "←", 124: "→", 125: "↓", 126: "↑",
            122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
            98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
        ]
        return names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "?"
    }
}

/// Records the modifiers a set of shortcuts is held with: click, hold the keys, let go. Two or three
/// of ⌃⌥⇧⌘ are taken; anything else beeps and waits for another try. Escape cancels.
struct ModifierRecorder: View {
    @Binding var modifiers: ArrangeModifiers
    @State private var recording = false
    /// The most keys held at once in this try, kept until all are let go.
    @State private var held: NSEvent.ModifierFlags = []
    @State private var monitor: Any?
    @Environment(\.settingsRowTitle) private var title

    var body: some View {
        Button(recording ? (held.isEmpty ? L("Hold keys…") : Self.text(held)) : modifiers.display) {
            recording ? stop() : start()
        }
        .monospacedDigit()
        .accessibilityLabel(title.isEmpty ? L("Record keys") : title)
        .accessibilityValue(modifiers.display)
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        held = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        recording = false
        held = []
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func handle(_ event: NSEvent) {
        if event.type == .keyDown {
            return event.keyCode == 53 ? stop() : NSSound.beep()
        }
        let now = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if now.isEmpty {
            guard let recorded = ArrangeModifiers(flags: held.rawValue) else {
                held = []
                return NSSound.beep()
            }
            modifiers = recorded
            stop()
        } else {
            held.formUnion(now)
        }
    }

    private static func text(_ flags: NSEvent.ModifierFlags) -> String {
        KeyShortcut(keyCode: 0, modifiers: flags.rawValue, key: "").display
    }
}

/// Apps the stash or the clipboard history leaves alone, by bundle identifier.
struct IgnoredAppsSheet: View {
    @Binding var apps: [String]
    let message: String
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Ignored applications")).font(.headline)
            Text(message)
                .font(.callout).foregroundStyle(.secondary)
            List {
                ForEach(apps, id: \.self) { identifier in
                    HStack {
                        let app = Self.location(of: identifier)
                        Image(nsImage: app.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage())
                            .resizable().frame(width: 20, height: 20)
                        Text(app.map { FileManager.default.displayName(atPath: $0.path) } ?? identifier)
                        Spacer()
                        Button(L("Remove")) { apps.removeAll { $0 == identifier } }
                    }
                }
            }
            .frame(height: 160)
            HStack {
                Menu(L("Add application…")) {
                    ForEach(runningApps, id: \.identifier) { app in
                        Button(app.name) { apps.append(app.identifier) }
                    }
                    if !runningApps.isEmpty { Divider() }
                    Button(L("Choose…"), action: add)
                }
                .fixedSize()
                Spacer()
                Button(L("Done"), action: onDone).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private var runningApps: [(identifier: String, name: String)] { IgnoredApps.running(excluding: apps) }

    private static func location(of identifier: String) -> URL? { IgnoredApps.location(of: identifier) }

    private func add() { IgnoredApps.choose(into: &apps) }
}

/// What both editors of an ignored-apps list share.
enum IgnoredApps {
    /// The open apps not in the list yet, by name, for adding one without looking for it on disk.
    static func running(excluding apps: [String]) -> [(identifier: String, name: String)] {
        let own = Bundle.main.bundleIdentifier
        var seen = Set(apps)
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> (identifier: String, name: String)? in
                guard let identifier = app.bundleIdentifier, identifier != own, seen.insert(identifier).inserted else { return nil }
                return (identifier, app.localizedName ?? identifier)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func location(of identifier: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier)
    }

    /// Asks for applications in an open panel and adds the ones not in the list yet.
    @MainActor
    static func choose(into apps: inout [String]) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let identifier = Bundle(url: url)?.bundleIdentifier,
                  !apps.contains(identifier) else { continue }
            apps.append(identifier)
        }
    }
}

/// The ignored apps as a page of the settings: one row per app with Remove, and a menu to add one.
struct IgnoredAppsList: View {
    @Binding var apps: [String]

    var body: some View {
        SettingsGroup {
            if apps.isEmpty {
                SettingsRow(title: L("No applications")) { EmptyView() }
            }
            ForEach(Array(apps.enumerated()), id: \.element) { index, identifier in
                if index > 0 { RowDivider() }
                let app = IgnoredApps.location(of: identifier)
                SettingsRow(title: app.map { FileManager.default.displayName(atPath: $0.path) } ?? identifier) {
                    Button(L("Remove")) { apps.removeAll { $0 == identifier } }
                }
            }
        }
        SettingsGroup {
            let running = IgnoredApps.running(excluding: apps)
            SettingsRow(title: L("Add application…")) {
                Menu(L("Add application…")) {
                    ForEach(running, id: \.identifier) { app in
                        Button(app.name) { apps.append(app.identifier) }
                    }
                    if !running.isEmpty { Divider() }
                    Button(L("Choose…")) { IgnoredApps.choose(into: &apps) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }
}
