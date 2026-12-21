import Foundation
import SysbarCore

/// Everything the user can configure, persisted in `UserDefaults`. Views and the status item both
/// observe this one object, so a change in the settings window shows up immediately.
@MainActor
final class Preferences: ObservableObject {
    static let appRowRange = 3...10
    private static let defaultAppRows = 6

    private enum Key {
        static let menuBarMetrics = "menuBarMetrics"
        static let menuBarOrder = "menuBarOrder"
        static let visibleCards = "visibleCards"
        static let cardOrder = "cardOrder"
        static let cardLayout = "cardLayout"
        static let appColumns = "appColumns"
        static let showsApps = "showsApps"
        static let appRows = "appRows"
        static let coloredMenuBar = "coloredMenuBar"
        static let menuBarStyle = "menuBarStyle"
        static let batteryMenuBarThreshold = "batteryMenuBarThreshold"
        static let samplingInterval = "samplingInterval"
        static let monitoringEnabled = "monitoringEnabled"
        static let temperatureUnit = "temperatureUnit"
        static let setupCompleted = "setupCompleted"
        static let layoutVersion = "settingsLayoutVersion"
        static let remoteDevices = "remoteDevices"
        static let showsFanButton = "showsFanButton"
        static let showsKeepAwakeButton = "showsKeepAwakeButton"
        static let sysbarPlacement = "sysbarPlacement"
        static let notchDisplays = "notchDisplays"
        static let notchBackground = "notchBackground"
        static let notchIconStyle = "notchIconStyle"
        static let notchIconSize = "notchIconSize"
        static let notchOpening = "notchOpening"
        static let notchVisibility = "notchVisibility"
        static let notchLeftCount = "notchLeftCount"
        /// The icons the right ear used to leave out; only read, once, to migrate to `notchEars`.
        static let notchRightHidden = "notchRightHidden"
        static let notchEars = "notchEars"
        static let shelfEnabled = "shelfEnabled"
        static let shelfShake = "shelfShake"
        static let shelfSensitivity = "shelfSensitivity"
        static let shelfModifierEnabled = "shelfModifierEnabled"
        static let shelfModifier = "shelfModifier"
        static let shelfShortcuts = "shelfShortcuts"
        static let shelfNotchEnabled = "shelfNotchEnabled"
        static let shelfIgnoredApps = "shelfIgnoredApps"
        static let shelfHistory = "shelfHistory"
        static let clipboardHistoryEnabled = "clipboardHistoryEnabled"
        static let clipboardHistoryLimit = "clipboardHistoryLimit"
        static let clipboardIgnoredApps = "clipboardIgnoredApps"
        static let clipboardLocation = "clipboardLocation"
        static let clipboardRetention = "clipboardRetention"
        static let clipboardKinds = "clipboardKinds"
        static let clipboardKeepsDuplicates = "clipboardKeepsDuplicates"
        static let shelfLocation = "shelfLocation"
        static let shelfDefaultStash = "shelfDefaultStash"
        static let shelfDeleteMovesItems = "shelfDeleteMovesItems"
        static let keepAwakeMouseIdle = "keepAwakeMouseIdle"
        static let keepAwakeLowBattery = "keepAwakeLowBattery"
        static let heatWarning = "heatWarning"
        static let timerEnabled = "timerEnabled"
        static let timerPlan = "timerPlan"
        static let timerAutoAdvance = "timerAutoAdvance"
        static let timerPausesWhenAway = "timerPausesWhenAway"
        static let timerAwayMinutes = "timerAwayMinutes"
        static let timerAsksOnReturn = "timerAsksOnReturn"
        static let timerFocusMode = "timerFocusMode"
        static let timerSound = "timerSound"
        static let timerMenuBar = "timerMenuBar"
        static let timerKeepsAwake = "timerKeepsAwake"
        static let switcherEnabled = "switcherEnabled"
        static let commandBarEnabled = "commandBarEnabled"
        static let commandBarShortcut = "commandBarShortcut"
        static let commandBarUsage = "commandBarUsage"
        static let commandBarOffModules = "commandBarOffModules"
        static let commandBarAliases = "commandBarAliases"
        static let commandBarAppSlots = "commandBarAppSlots"
        static let commandBarQuickLinks = "commandBarQuickLinks"
        static let commandBarSnippets = "commandBarSnippets"
        static let commandBarTranslateTarget = "commandBarTranslateTarget"
        static let commandBarTranslateRecent = "commandBarTranslateRecent"
        static let commandBarFileSearch = "commandBarFileSearch"
        static let commandBarPinnedFolders = "commandBarPinnedFolders"
        static let commandBarNamedPorts = "commandBarNamedPorts"
        static let commandBarProcessSort = "commandBarProcessSort"
        static let commandBarProcessView = "commandBarProcessView"
        static let switcherShortcut = "switcherShortcut"
        static let arrangeEnabled = "arrangeEnabled"
        static let arrangeShortcuts = "arrangeShortcuts"
        static let arrangeModifiers = "arrangeModifiers"
        static let arrangeOffGroups = "arrangeOffGroups"
        static let arrangeGap = "arrangeGap"
        static let arrangeRestoresLayouts = "arrangeRestoresLayouts"
        static let switcherHiddenApps = "switcherHiddenApps"
        static let switcherPreviews = "switcherPreviews"
        static let dictationEnabled = "dictationEnabled"
        static let ocrEnabled = "ocrEnabled"
        static let keyboardLightEnabled = "keyboardLightEnabled"
        static let keyboardLightMode = "keyboardLightMode"
        static let keyboardLightIdleSeconds = "keyboardLightIdleSeconds"
        static let keyboardLightResting = "keyboardLightResting"
        static let keyboardLightTyping = "keyboardLightTyping"
        static let keyboardLightBreathLow = "keyboardLightBreathLow"
        static let keyboardLightBreathHigh = "keyboardLightBreathHigh"
        static let keyboardLightBreathSeconds = "keyboardLightBreathSeconds"
        static let keyboardLightFlashesForTimers = "keyboardLightFlashesForTimers"
        static let keyboardLightPulsesForHeat = "keyboardLightPulsesForHeat"
        static let keyboardLightDimsForRecording = "keyboardLightDimsForRecording"
        static let profiles = "profiles"
        /// Set once the starter profiles were put in, so deleting them all does not bring them back.
        static let profilesSeeded = "profilesSeeded"
        static let ocrShortcut = "ocrShortcut"
        static let ocrLanguages = "ocrLanguages"
        static let dictationTrigger = "dictationTrigger"
        static let dictationMode = "dictationMode"
        static let dictationLanguage = "dictationLanguage"
        static let dictationModel = "dictationModel"
        static let dictationSounds = "dictationSounds"
        static let dictationWords = "dictationWords"
        static let dictationReplacements = "dictationReplacements"
        static let dictationQuiet = "dictationQuiet"
        static let dictationStyle = "dictationStyle"
        static let meetingsEnabled = "meetingsEnabled"
        static let agentUsageEnabled = "agentUsageEnabled"
        static let agentUsage = "agentUsageSettings"
        static let meetingsKeepAudio = "meetingsKeepAudio"
        static let thisMacName = "thisMacName"
        static let searchesLocalNetwork = "searchesLocalNetwork"
        static let hiddenSuggestions = "hiddenSuggestions"
        static let colorPickerEnabled = "colorPickerEnabled"
        static let colorPickerShortcut = "colorPickerShortcut"
        static let colorPickerFormat = "colorPickerFormat"
        static let colorPickerHistory = "colorPickerHistory"
        static let colorPickerMenuBar = "colorPickerMenuBar"
    }

    private let defaults: UserDefaults

    /// Every metric in the menu bar's order; the pinned ones are shown. At least one stays pinned.
    @Published private(set) var menuBarArrangement: Arrangement<MenuBarMetric>
    /// Every metric in the popover's order; the visible ones become cards. May have none visible.
    @Published private(set) var cardArrangement: Arrangement<LocalCard>
    /// Columns of the apps table. Never empty.
    @Published private(set) var appColumns: [AppSortKey]
    /// Machines that can be monitored over SSH. Always valid: see `init`.
    @Published private(set) var devices: [RemoteDevice]

    @Published var cardLayout: CardLayoutMode {
        didSet { defaults.set(cardLayout.rawValue, forKey: Key.cardLayout) }
    }

    @Published var showsApps: Bool {
        didSet { defaults.set(showsApps, forKey: Key.showsApps) }
    }

    @Published var appRows: Int {
        didSet {
            let clamped = min(max(appRows, Self.appRowRange.lowerBound), Self.appRowRange.upperBound)
            if clamped != appRows { appRows = clamped }
            defaults.set(clamped, forKey: Key.appRows)
        }
    }

    @Published var coloredMenuBar: Bool {
        didSet { defaults.set(coloredMenuBar, forKey: Key.coloredMenuBar) }
    }

    @Published var menuBarStyle: MenuBarStyle {
        didSet { defaults.set(menuBarStyle.rawValue, forKey: Key.menuBarStyle) }
    }

    /// Charge, in percent, at or below which the battery joins the menu bar while unplugged; zero is off.
    @Published var batteryMenuBarThreshold: Int {
        didSet { defaults.set(batteryMenuBarThreshold, forKey: Key.batteryMenuBarThreshold) }
    }

    @Published var samplingInterval: TimeInterval {
        didSet { defaults.set(samplingInterval, forKey: Key.samplingInterval) }
    }

    /// Whether the readouts and their sampling are on. Off stops every sample and drops the history,
    /// as turning any other extension off does; it is on by default, as Sysbar's readouts are.
    @Published var monitoringEnabled: Bool {
        didSet { defaults.set(monitoringEnabled, forKey: Key.monitoringEnabled) }
    }

    @Published var temperatureUnit: TemperatureUnit {
        didSet { defaults.set(temperatureUnit.rawValue, forKey: Key.temperatureUnit) }
    }

    /// True once the user has seen the first-run welcome.
    @Published var setupCompleted: Bool {
        didSet { defaults.set(setupCompleted, forKey: Key.setupCompleted) }
    }

    /// The temperature and fan button in the popover's top bar.
    @Published var showsFanButton: Bool {
        didSet { defaults.set(showsFanButton, forKey: Key.showsFanButton) }
    }

    /// The keep-awake-with-the-lid-closed button in the popover's top bar.
    @Published var showsKeepAwakeButton: Bool {
        didSet { defaults.set(showsKeepAwakeButton, forKey: Key.showsKeepAwakeButton) }
    }

    /// The stored key of `sysbarPlacement`, for titles that name the place without holding the preferences.
    static let placementKey = Key.sysbarPlacement

    /// Where Sysbar shows itself: its menu bar item, or around the notch (a capsule at the top of a
    /// screen without one). Only one of them at a time.
    @Published var sysbarPlacement: SysbarPlacement {
        didSet { defaults.set(sysbarPlacement.rawValue, forKey: Key.sysbarPlacement) }
    }

    /// Which displays get an island while Sysbar is at the top of the screen.
    @Published var notchDisplays: NotchDisplayChoice {
        didSet { defaults.set(notchDisplays.rawValue, forKey: Key.notchDisplays) }
    }
    /// What fills the island, whether its icons keep their colours and how big they are, and what opens it.
    @Published var notchBackground: NotchBackground {
        didSet { defaults.set(notchBackground.rawValue, forKey: Key.notchBackground) }
    }
    @Published var notchIconStyle: NotchIconStyle {
        didSet { defaults.set(notchIconStyle.rawValue, forKey: Key.notchIconStyle) }
    }
    @Published var notchIconSize: NotchIconSize {
        didSet { defaults.set(notchIconSize.rawValue, forKey: Key.notchIconSize) }
    }
    @Published var notchOpening: NotchOpening {
        didSet { defaults.set(notchOpening.rawValue, forKey: Key.notchOpening) }
    }
    /// Whether the island is always there or only while the pointer is on it. In full screen it is the latter regardless.
    @Published var notchVisibility: NotchIslandVisibility {
        didSet { defaults.set(notchVisibility.rawValue, forKey: Key.notchVisibility) }
    }
    /// How many readouts the island's left ear shows at most, 0 for none; which ones, and in what
    /// order, the Readouts page decides. What each ear holds, in what order, and which items show only
    /// while the island is open.
    @Published var notchLeftCount: Int {
        didSet {
            // Assigning a @Published property from its own didSet runs the setter again; only a value
            // out of range is assigned, and the clamped one settles it.
            let clamped = Self.clampedEarCount(notchLeftCount)
            if clamped != notchLeftCount { notchLeftCount = clamped }
            defaults.set(notchLeftCount, forKey: Key.notchLeftCount)
        }
    }
    @Published var notchEars: NotchEarLayout {
        didSet { if let data = try? JSONEncoder().encode(notchEars) { defaults.set(data, forKey: Key.notchEars) } }
    }

    static let earCountRange = 0...4
    static func clampedEarCount(_ count: Int) -> Int { min(max(count, earCountRange.lowerBound), earCountRange.upperBound) }

    /// The stash: named collections of files and text, with a picker that opens while files are dragged,
    /// and its tab in the popover. Off until the user turns it on.
    @Published var shelfEnabled: Bool {
        didSet { defaults.set(shelfEnabled, forKey: Key.shelfEnabled) }
    }

    /// Shaking the pointer during a file drag opens the stash picker, and how hard that shake must be.
    @Published var shelfShake: Bool {
        didSet { defaults.set(shelfShake, forKey: Key.shelfShake) }
    }
    @Published var shelfSensitivity: DragShake.Sensitivity {
        didSet { defaults.set(shelfSensitivity.rawValue, forKey: Key.shelfSensitivity) }
    }

    /// Holding a key during a file drag opens the stash picker, and which key.
    @Published var shelfModifierEnabled: Bool {
        didSet { defaults.set(shelfModifierEnabled, forKey: Key.shelfModifierEnabled) }
    }
    @Published var shelfModifier: ShelfModifier {
        didSet { defaults.set(shelfModifier.rawValue, forKey: Key.shelfModifier) }
    }

    /// Global shortcuts by action: "new", "clipboard" and "history".
    @Published var shelfShortcuts: [String: KeyShortcut] {
        didSet { defaults.set(try? JSONEncoder().encode(shelfShortcuts), forKey: Key.shelfShortcuts) }
    }

    /// Dragging files onto the island at the top of the screen opens the stash picker in it.
    @Published var shelfNotchEnabled: Bool {
        didSet { defaults.set(shelfNotchEnabled, forKey: Key.shelfNotchEnabled) }
    }

    /// Bundle identifiers of apps whose drags never open the stash picker.
    @Published var shelfIgnoredApps: [String] {
        didSet { defaults.set(shelfIgnoredApps, forKey: Key.shelfIgnoredApps) }
    }

    /// Shelves put away before stashes were named, newest first. Read once, to carry their files over to
    /// the main stash; the saved value is left alone.
    var legacyShelfHistory: [ShelfRecord] {
        defaults.data(forKey: Key.shelfHistory).flatMap { try? JSONDecoder().decode([ShelfRecord].self, from: $0) } ?? []
    }

    /// The folder the stashes' own folder sits in; empty is the default, `StorageLocation.defaultParent`.
    /// Changed only by `ShelfController.relocate`, which moves the file first.
    @Published var shelfLocation: String {
        didSet { defaults.set(shelfLocation, forKey: Key.shelfLocation) }
    }
    /// The stash the Add Clipboard to Stash shortcut uses (a stash id); empty means the last one used.
    @Published var shelfDefaultStash: String {
        didSet { defaults.set(shelfDefaultStash, forKey: Key.shelfDefaultStash) }
    }
    /// Deleting a stash moves its items to Main (the default) or deletes them with it.
    @Published var shelfDeleteMovesItems: Bool {
        didSet { defaults.set(shelfDeleteMovesItems, forKey: Key.shelfDeleteMovesItems) }
    }

    /// Keeps what is copied, on this Mac only, for the history panel and the Clipboard tab. Off until
    /// the user turns it on; independent of the stash. Turning it off deletes the history.
    @Published var clipboardHistoryEnabled: Bool {
        didSet { defaults.set(clipboardHistoryEnabled, forKey: Key.clipboardHistoryEnabled) }
    }
    /// How many copied items are kept; one of `ClipboardHistory.limits`.
    @Published var clipboardHistoryLimit: Int {
        didSet { defaults.set(clipboardHistoryLimit, forKey: Key.clipboardHistoryLimit) }
    }
    /// Bundle identifiers of apps whose copies are never kept.
    @Published var clipboardIgnoredApps: [String] {
        didSet { defaults.set(clipboardIgnoredApps, forKey: Key.clipboardIgnoredApps) }
    }
    /// The folder the history's own folder sits in; empty is the default. Changed only by
    /// `ClipboardController.relocate`, which moves the history first.
    @Published var clipboardLocation: String {
        didSet { defaults.set(clipboardLocation, forKey: Key.clipboardLocation) }
    }
    /// How long copies are kept, counted from the last copy.
    @Published var clipboardRetention: ClipboardRetention {
        didSet { defaults.set(clipboardRetention.rawValue, forKey: Key.clipboardRetention) }
    }
    /// Which kinds of copies are recorded.
    @Published var clipboardKinds: Set<ClipboardKind> {
        didSet { defaults.set(ClipboardRecording.stored(clipboardKinds), forKey: Key.clipboardKinds) }
    }
    /// A repeated copy is kept as another item, instead of moving the first one to the top.
    @Published var clipboardKeepsDuplicates: Bool {
        didSet { defaults.set(clipboardKeepsDuplicates, forKey: Key.clipboardKeepsDuplicates) }
    }

    /// The Show Clipboard History shortcut. Kept with the other shortcuts, under the name the stash
    /// gave it, so a shortcut recorded before the clipboard had its own page still works.
    var clipboardShortcut: KeyShortcut? {
        get { shelfShortcuts["history"] }
        set { shelfShortcuts["history"] = newValue }
    }

    /// What the Keep awake switch starts, and the duration last picked from the menu (for `lastUsed`).
    /// Seconds without input before the cursor moves, and the charge at or below which keeping awake ends on battery.
    @Published var keepAwakeMouseIdle: Double {
        didSet { defaults.set(keepAwakeMouseIdle, forKey: Key.keepAwakeMouseIdle) }
    }
    @Published var keepAwakeLowBattery: Int {
        didSet { defaults.set(keepAwakeLowBattery, forKey: Key.keepAwakeLowBattery) }
    }
    /// How early the heat warning comes.
    @Published var heatWarning: HeatWarning {
        didSet { defaults.set(heatWarning.rawValue, forKey: Key.heatWarning) }
    }

    /// Profiles: named bundles of triggers and actions that switch Sysbar's settings and extensions
    /// for the user. They live in the sidebar as part of Sysbar, not as an extension.
    @Published var profiles: [Profile] {
        didSet { persistProfiles() }
    }

    /// The window switcher, under the notch. Off until the user turns it on.
    @Published var switcherEnabled: Bool {
        didSet { defaults.set(switcherEnabled, forKey: Key.switcherEnabled) }
    }
    /// What opens the switcher; ⌘Tab until another is recorded, nil once it is cleared.
    @Published var switcherShortcut: KeyShortcut? {
        didSet { defaults.set(try? JSONEncoder().encode(switcherShortcut), forKey: Key.switcherShortcut) }
    }

    /// The command bar: apps, Sysbar's actions, system commands and sums, from one shortcut. Off until
    /// the user turns it on.
    @Published var commandBarEnabled: Bool {
        didSet { defaults.set(commandBarEnabled, forKey: Key.commandBarEnabled) }
    }
    /// What opens the command bar; ⌥Space until another is recorded, nil once it is cleared.
    @Published var commandBarShortcut: KeyShortcut? {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarShortcut), forKey: Key.commandBarShortcut) }
    }
    /// How often each command was run, so the ones used most come first. Not published: counting a
    /// use changes nothing on screen.
    var commandBarUsage: CommandUsage {
        get { defaults.data(forKey: Key.commandBarUsage).flatMap { try? JSONDecoder().decode(CommandUsage.self, from: $0) } ?? CommandUsage() }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.commandBarUsage) }
    }
    /// The parts of the command bar turned off; every part is on until it is turned off.
    @Published var commandBarOffModules: Set<CommandModule> {
        didSet { defaults.set(commandBarOffModules.map(\.rawValue).sorted(), forKey: Key.commandBarOffModules) }
    }
    /// Words typed to reach a command at once, word → command id.
    @Published var commandBarAliases: [String: String] {
        didSet { defaults.set(commandBarAliases, forKey: Key.commandBarAliases) }
    }
    /// The apps the command bar's modifier and 1 to 5 open, by path; empty for a free slot.
    @Published var commandBarAppSlots: [String] {
        didSet { defaults.set(commandBarAppSlots, forKey: Key.commandBarAppSlots) }
    }
    /// Keywords added to the built-in web searches.
    @Published var commandBarQuickLinks: [QuickLink] {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarQuickLinks), forKey: Key.commandBarQuickLinks) }
    }
    @Published var commandBarSnippets: [CommandSnippet] {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarSnippets), forKey: Key.commandBarSnippets) }
    }
    /// The language Translate turns text into, a Google code such as "tr".
    @Published var commandBarTranslateTarget: String {
        didSet { defaults.set(commandBarTranslateTarget, forKey: Key.commandBarTranslateTarget) }
    }
    /// The two languages Translate used most recently and its last pair, for the Recent menus.
    @Published var commandBarTranslateRecent: TranslateRecents {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarTranslateRecent), forKey: Key.commandBarTranslateRecent) }
    }
    /// How file and folder search narrows what Spotlight finds.
    @Published var commandBarFileSearch: CommandFileSearchSettings {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarFileSearch), forKey: Key.commandBarFileSearch) }
    }
    /// Folders kept at the top of folder search, by path.
    @Published var commandBarPinnedFolders: [String] {
        didSet { defaults.set(commandBarPinnedFolders, forKey: Key.commandBarPinnedFolders) }
    }
    /// Labels the user gave ports, shown beside each port in the Listening Ports list.
    @Published var commandBarNamedPorts: [NamedPort] {
        didSet { defaults.set(try? JSONEncoder().encode(commandBarNamedPorts), forKey: Key.commandBarNamedPorts) }
    }
    /// Whether the process list sorts by CPU or by memory.
    @Published var commandBarProcessSort: ProcessSort {
        didSet { defaults.set(commandBarProcessSort.rawValue, forKey: Key.commandBarProcessSort) }
    }
    /// Whether the process list shows one row for each app or one for each process.
    @Published var commandBarProcessView: ProcessGroupingMode {
        didSet { defaults.set(commandBarProcessView.rawValue, forKey: Key.commandBarProcessView) }
    }

    /// Exactly `appSlotCount` slots, padded with free ones.
    private static func slots(_ stored: [String]) -> [String] {
        Array((stored + Array(repeating: "", count: appSlotCount)).prefix(appSlotCount))
    }

    func isCommandModuleOn(_ module: CommandModule) -> Bool {
        commandBarEnabled && !commandBarOffModules.contains(module)
    }

    static let appSlotCount = 5

    /// The language Translate starts with: the Mac's first preferred language Google has.
    static var defaultTranslateTarget: String {
        Locale.preferredLanguages.map(TranslateMode.googleCode).first { GoogleTranslate.languages.contains($0) } ?? "en"
    }

    /// Apps the switcher leaves out, by bundle identifier.
    @Published var switcherHiddenApps: [String] {
        didSet { defaults.set(switcherHiddenApps, forKey: Key.switcherHiddenApps) }
    }
    /// Pictures of the windows in the switcher instead of the apps' icons; needs Screen Recording.
    @Published var switcherPreviews: Bool {
        didSet { defaults.set(switcherPreviews, forKey: Key.switcherPreviews) }
    }

    /// Switching the keyboard backlight from Sysbar. Off until the user turns it on.
    @Published var keyboardLightEnabled: Bool {
        didSet { defaults.set(keyboardLightEnabled, forKey: Key.keyboardLightEnabled) }
    }
    /// What drives the keyboard light: the user, or a mode.
    @Published var keyboardLightMode: KeyboardLightMode {
        didSet { defaults.set(keyboardLightMode.rawValue, forKey: Key.keyboardLightMode) }
    }
    /// Seconds without input before "Off when idle" puts the light out.
    @Published var keyboardLightIdleSeconds: Int {
        didSet { defaults.set(keyboardLightIdleSeconds, forKey: Key.keyboardLightIdleSeconds) }
    }
    /// "Typing glow": the light's brightness at rest and while typing, in percent.
    @Published var keyboardLightResting: Int {
        didSet { defaults.set(keyboardLightResting, forKey: Key.keyboardLightResting) }
    }
    @Published var keyboardLightTyping: Int {
        didSet { defaults.set(keyboardLightTyping, forKey: Key.keyboardLightTyping) }
    }
    /// "Breathing": the light's lowest and highest brightness, in percent, and how long one breath takes.
    @Published var keyboardLightBreathLow: Int {
        didSet { defaults.set(keyboardLightBreathLow, forKey: Key.keyboardLightBreathLow) }
    }
    @Published var keyboardLightBreathHigh: Int {
        didSet { defaults.set(keyboardLightBreathHigh, forKey: Key.keyboardLightBreathHigh) }
    }
    @Published var keyboardLightBreathSeconds: Int {
        didSet { defaults.set(keyboardLightBreathSeconds, forKey: Key.keyboardLightBreathSeconds) }
    }
    /// What the keyboard light says for Sysbar's other features, in any mode.
    @Published var keyboardLightFlashesForTimers: Bool {
        didSet { defaults.set(keyboardLightFlashesForTimers, forKey: Key.keyboardLightFlashesForTimers) }
    }
    @Published var keyboardLightPulsesForHeat: Bool {
        didSet { defaults.set(keyboardLightPulsesForHeat, forKey: Key.keyboardLightPulsesForHeat) }
    }
    @Published var keyboardLightDimsForRecording: Bool {
        didSet { defaults.set(keyboardLightDimsForRecording, forKey: Key.keyboardLightDimsForRecording) }
    }
    /// Reading the text in a region of the screen. Off until the user turns it on.
    @Published var ocrEnabled: Bool {
        didSet { defaults.set(ocrEnabled, forKey: Key.ocrEnabled) }
    }
    /// The global shortcut that starts a selection.
    @Published var ocrShortcut: KeyShortcut? {
        didSet { defaults.set(ocrShortcut.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.ocrShortcut) }
    }
    /// Languages to read, as Vision's codes, in the order chosen. Empty detects the language.
    @Published var ocrLanguages: [String] {
        didSet { defaults.set(ocrLanguages, forKey: Key.ocrLanguages) }
    }

    /// Dictation: speak while the shortcut is held, and the words are typed. Off until the user turns it on.
    @Published var dictationEnabled: Bool {
        didSet { defaults.set(dictationEnabled, forKey: Key.dictationEnabled) }
    }
    @Published var dictationTrigger: DictationTrigger {
        didSet { defaults.set(try? JSONEncoder().encode(dictationTrigger), forKey: Key.dictationTrigger) }
    }
    @Published var dictationMode: DictationMode {
        didSet { defaults.set(dictationMode.rawValue, forKey: Key.dictationMode) }
    }
    /// The language spoken, a two-letter code, or empty for the model to tell.
    @Published var dictationLanguage: String {
        didSet { defaults.set(dictationLanguage, forKey: Key.dictationLanguage) }
    }
    /// The catalog id of the model to use.
    @Published var dictationModel: String {
        didSet { defaults.set(dictationModel, forKey: Key.dictationModel) }
    }
    /// A short sound when recording starts and stops.
    @Published var dictationSounds: Bool {
        didSet { defaults.set(dictationSounds, forKey: Key.dictationSounds) }
    }
    /// Names and words the model should expect and spell as written here.
    @Published var dictationWords: [String] {
        didSet { defaults.set(dictationWords, forKey: Key.dictationWords) }
    }
    /// Fixes for what the model keeps getting wrong, applied in order.
    @Published var dictationReplacements: [DictationReplacement] {
        didSet { defaults.set(try? JSONEncoder().encode(dictationReplacements), forKey: Key.dictationReplacements) }
    }
    /// How the text reads: its capitals and punctuation.
    @Published var dictationStyle: DictationStyle {
        didSet { defaults.set(dictationStyle.rawValue, forKey: Key.dictationStyle) }
    }
    /// What happens to the Mac's sound while recording.
    @Published var dictationQuiet: DictationQuiet {
        didSet { defaults.set(dictationQuiet.rawValue, forKey: Key.dictationQuiet) }
    }

    /// Meetings: ask to record calls, and write them down on this Mac. Off until the user turns it on.
    @Published var meetingsEnabled: Bool {
        didSet { defaults.set(meetingsEnabled, forKey: Key.meetingsEnabled) }
    }
    /// Agent usage: how much of the coding tools' limits is used, in a tab and on the island. Off until
    /// the user turns it on.
    @Published var agentUsageEnabled: Bool {
        didSet { defaults.set(agentUsageEnabled, forKey: Key.agentUsageEnabled) }
    }
    /// How often it reads, which tools it shows, used or left, and when a limit counts as high.
    @Published var agentUsage: AgentUsageSettings {
        didSet { if let data = try? JSONEncoder().encode(agentUsage) { defaults.set(data, forKey: Key.agentUsage) } }
    }
    /// Keep the recordings once they are written down, instead of deleting them.
    @Published var meetingsKeepAudio: Bool {
        didSet { defaults.set(meetingsKeepAudio, forKey: Key.meetingsKeepAudio) }
    }

    /// Arrange: shortcuts that move and size the front window. Off until the user turns it on.
    @Published var arrangeEnabled: Bool {
        didSet { defaults.set(arrangeEnabled, forKey: Key.arrangeEnabled) }
    }
    /// Shortcuts changed from the defaults, by placement; a placement whose shortcut was cleared is here as nil.
    @Published var arrangeShortcuts: [String: KeyShortcut?] {
        didSet { defaults.set(try? JSONEncoder().encode(arrangeShortcuts), forKey: Key.arrangeShortcuts) }
    }

    /// The keys Arrange's shortcuts are held with, unless one was recorded on its own.
    @Published var arrangeModifiers: ArrangeModifiers {
        didSet { defaults.set(Int(arrangeModifiers.flags), forKey: Key.arrangeModifiers) }
    }
    /// The groups of placements turned off, whose shortcuts are not registered.
    @Published var arrangeOffGroups: Set<ArrangePlacement.Group> {
        didSet { defaults.set(arrangeOffGroups.map(\.rawValue).sorted(), forKey: Key.arrangeOffGroups) }
    }

    /// The room, in points, Arrange leaves between windows and around the screen's edges.
    @Published var arrangeGap: Int {
        didSet { defaults.set(arrangeGap, forKey: Key.arrangeGap) }
    }
    /// Puts the windows back where a saved layout has them when the same displays are connected again.
    @Published var arrangeRestoresLayouts: Bool {
        didSet { defaults.set(arrangeRestoresLayouts, forKey: Key.arrangeRestoresLayouts) }
    }

    /// The Mac's own language when the models are rated in it, otherwise empty, for the model to tell.
    static var defaultDictationLanguage: String {
        let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? ""
        return DictationCatalog.ratedLanguages.contains(code) ? code : ""
    }

    /// The placement's shortcut: the one recorded, none once cleared, otherwise the default held with
    /// the chosen keys.
    func arrangeShortcut(_ placement: ArrangePlacement) -> KeyShortcut? {
        if let stored = arrangeShortcuts[placement.rawValue] { return stored }
        return placement.defaultShortcut(base: arrangeModifiers)
    }

    func isArrangeGroupOn(_ group: ArrangePlacement.Group) -> Bool { !arrangeOffGroups.contains(group) }

    func setArrangeGroup(_ group: ArrangePlacement.Group, on: Bool) {
        if on { arrangeOffGroups.remove(group) } else { arrangeOffGroups.insert(group) }
    }

    func setArrangeShortcut(_ shortcut: KeyShortcut?, for placement: ArrangePlacement) {
        arrangeShortcuts[placement.rawValue] = .some(shortcut)
    }

    /// Timers: a pomodoro, countdowns and a stopwatch, with a tab of their own. Off until the user turns them on.
    @Published var timerEnabled: Bool {
        didSet { defaults.set(timerEnabled, forKey: Key.timerEnabled) }
    }
    /// How long focus and the breaks last, and how many rounds come before a long break.
    @Published var timerPlan: FocusPlan {
        didSet { if let data = try? JSONEncoder().encode(timerPlan) { defaults.set(data, forKey: Key.timerPlan) } }
    }
    /// The next part of the pomodoro starts by itself when one ends, instead of waiting for a click.
    @Published var timerAutoAdvance: Bool {
        didSet { defaults.set(timerAutoAdvance, forKey: Key.timerAutoAdvance) }
    }
    /// Focus and the stopwatch pause while nobody uses the Mac, after this many minutes, and whether
    /// coming back asks what to do with the time away.
    @Published var timerPausesWhenAway: Bool {
        didSet { defaults.set(timerPausesWhenAway, forKey: Key.timerPausesWhenAway) }
    }
    @Published var timerAwayMinutes: Int {
        didSet { defaults.set(timerAwayMinutes, forKey: Key.timerAwayMinutes) }
    }
    @Published var timerAsksOnReturn: Bool {
        didSet { defaults.set(timerAsksOnReturn, forKey: Key.timerAsksOnReturn) }
    }
    /// A macOS Focus is turned on for focus rounds, through the user's shortcuts.
    @Published var timerFocusMode: Bool {
        didSet { defaults.set(timerFocusMode, forKey: Key.timerFocusMode) }
    }
    /// The system sound played when a timer ends; empty plays none.
    @Published var timerSound: String {
        didSet { defaults.set(timerSound, forKey: Key.timerSound) }
    }
    /// When the timers have an item of their own in the menu bar, with Sysbar there.
    @Published var timerMenuBar: TimerMenuBarItem {
        didSet { defaults.set(timerMenuBar.rawValue, forKey: Key.timerMenuBar) }
    }
    /// The Mac does not go to sleep on its own while a timer runs.
    @Published var timerKeepsAwake: Bool {
        didSet { defaults.set(timerKeepsAwake, forKey: Key.timerKeepsAwake) }
    }

    /// The name the user gave this Mac; empty shows "This Mac". See `thisMacTitle`.
    @Published var thisMacName: String {
        didSet {
            let normalized = LocalDeviceName.normalized(thisMacName)
            if normalized != thisMacName { thisMacName = normalized }
            defaults.set(normalized, forKey: Key.thisMacName)
        }
    }

    /// True once the user has asked to look for devices on this network, so Settings › Devices
    /// listens for them each time it opens. Off at first, because listening needs a macOS permission.
    @Published var searchesLocalNetwork: Bool {
        didSet { defaults.set(searchesLocalNetwork, forKey: Key.searchesLocalNetwork) }
    }

    /// Found devices the user does not want suggested, by `DeviceDiscovery.Found.id`.
    @Published var hiddenSuggestions: [String] {
        didSet { defaults.set(hiddenSuggestions, forKey: Key.hiddenSuggestions) }
    }

    /// The color picker: picking a color from the screen, its history and how it is copied. Off
    /// until the user turns it on.
    @Published var colorPickerEnabled: Bool {
        didSet { defaults.set(colorPickerEnabled, forKey: Key.colorPickerEnabled) }
    }
    /// The global shortcut that opens the system color sampler, nil until one is recorded.
    @Published var colorPickerShortcut: KeyShortcut? {
        didSet { defaults.set(colorPickerShortcut.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.colorPickerShortcut) }
    }
    /// The format picked and copied colors are written in.
    @Published var colorPickerFormat: ColorFormat {
        didSet { defaults.set(colorPickerFormat.rawValue, forKey: Key.colorPickerFormat) }
    }
    /// The colors picked lately, with favorites and groups. Kept on this Mac only.
    @Published var colorPickerHistory: ColorHistory {
        didSet { defaults.set(try? JSONEncoder().encode(colorPickerHistory), forKey: Key.colorPickerHistory) }
    }
    /// An eyedropper button in the menu bar that starts the sampler.
    @Published var colorPickerMenuBar: Bool {
        didSet { defaults.set(colorPickerMenuBar, forKey: Key.colorPickerMenuBar) }
    }

    /// This Mac's tab and row title: its given name, or "This Mac".
    var thisMacTitle: String {
        LocalDeviceName.display(thisMacName, fallback: L("This Mac"))
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuBarArrangement = Arrangement(
            storedOrder: defaults.stringArray(forKey: Key.menuBarOrder),
            storedSelection: defaults.stringArray(forKey: Key.menuBarMetrics),
            defaultSelection: MenuBarMetric.defaults, emptyMeansDefault: true
        )
        cardArrangement = Arrangement(
            storedOrder: defaults.stringArray(forKey: Key.cardOrder),
            storedSelection: defaults.stringArray(forKey: Key.visibleCards),
            defaultSelection: LocalCard.defaults, emptyMeansDefault: false
        )
        cardLayout = defaults.string(forKey: Key.cardLayout).flatMap(CardLayoutMode.init(rawValue:)) ?? .automatic
        let storedColumns: [AppSortKey]? = OrderedSelection.ordered(fromStored: defaults.stringArray(forKey: Key.appColumns))
        appColumns = (storedColumns?.isEmpty == false ? storedColumns : nil) ?? AppSortKey.allCases
        showsApps = defaults.object(forKey: Key.showsApps) as? Bool ?? true
        appRows = defaults.object(forKey: Key.appRows) as? Int ?? Self.defaultAppRows
        coloredMenuBar = defaults.object(forKey: Key.coloredMenuBar) as? Bool ?? true
        menuBarStyle = defaults.string(forKey: Key.menuBarStyle).flatMap(MenuBarStyle.init(rawValue:)) ?? .barsAndValues
        batteryMenuBarThreshold = BatteryMenuBar.normalized(defaults.object(forKey: Key.batteryMenuBarThreshold) as? Int)
        samplingInterval = SamplingInterval.normalized(defaults.double(forKey: Key.samplingInterval))
        monitoringEnabled = defaults.object(forKey: Key.monitoringEnabled) as? Bool ?? true
        temperatureUnit = defaults.string(forKey: Key.temperatureUnit).flatMap(TemperatureUnit.init(rawValue:))
            ?? .regionDefault
        setupCompleted = defaults.bool(forKey: Key.setupCompleted)
        showsFanButton = defaults.object(forKey: Key.showsFanButton) as? Bool ?? false
        showsKeepAwakeButton = defaults.object(forKey: Key.showsKeepAwakeButton) as? Bool ?? false
        sysbarPlacement = defaults.string(forKey: Key.sysbarPlacement).flatMap(SysbarPlacement.init(rawValue:)) ?? .menuBar
        notchDisplays = defaults.string(forKey: Key.notchDisplays).flatMap(NotchDisplayChoice.init(rawValue:)) ?? .builtIn
        notchBackground = NotchBackground.stored(defaults.string(forKey: Key.notchBackground))
        notchIconStyle = defaults.string(forKey: Key.notchIconStyle).flatMap(NotchIconStyle.init(rawValue:)) ?? .colored
        notchIconSize = defaults.string(forKey: Key.notchIconSize).flatMap(NotchIconSize.init(rawValue:)) ?? .medium
        notchOpening = defaults.string(forKey: Key.notchOpening).flatMap(NotchOpening.init(rawValue:)) ?? .click
        notchVisibility = defaults.string(forKey: Key.notchVisibility).flatMap(NotchIslandVisibility.init(rawValue:)) ?? .always
        notchLeftCount = Self.clampedEarCount(defaults.object(forKey: Key.notchLeftCount) as? Int ?? NotchGeometry.leftEarReadouts)
        // Icons hidden under the old right-ear switches were hidden on the closed island only.
        notchEars = defaults.data(forKey: Key.notchEars).flatMap { try? JSONDecoder().decode(NotchEarLayout.self, from: $0) }
            ?? .migrated(hiddenFeatures: defaults.stringArray(forKey: Key.notchRightHidden) ?? [])
        shelfEnabled = defaults.bool(forKey: Key.shelfEnabled)
        shelfShake = defaults.object(forKey: Key.shelfShake) as? Bool ?? true
        shelfSensitivity = defaults.string(forKey: Key.shelfSensitivity).flatMap(DragShake.Sensitivity.init(rawValue:)) ?? .standard
        shelfModifierEnabled = defaults.object(forKey: Key.shelfModifierEnabled) as? Bool ?? true
        shelfModifier = defaults.string(forKey: Key.shelfModifier).flatMap(ShelfModifier.init(rawValue:)) ?? .shift
        shelfShortcuts = defaults.data(forKey: Key.shelfShortcuts)
            .flatMap { try? JSONDecoder().decode([String: KeyShortcut].self, from: $0) } ?? [:]
        shelfNotchEnabled = defaults.object(forKey: Key.shelfNotchEnabled) as? Bool ?? true
        shelfIgnoredApps = defaults.stringArray(forKey: Key.shelfIgnoredApps) ?? []
        clipboardHistoryEnabled = defaults.bool(forKey: Key.clipboardHistoryEnabled)
        clipboardHistoryLimit = ClipboardHistory.normalizedLimit(defaults.object(forKey: Key.clipboardHistoryLimit) as? Int)
        clipboardIgnoredApps = defaults.stringArray(forKey: Key.clipboardIgnoredApps) ?? ClipboardPrivacy.defaultIgnoredApps
        clipboardLocation = defaults.string(forKey: Key.clipboardLocation) ?? ""
        clipboardRetention = ClipboardRetention.normalized(defaults.string(forKey: Key.clipboardRetention))
        clipboardKinds = ClipboardRecording.normalized(stored: defaults.stringArray(forKey: Key.clipboardKinds))
        clipboardKeepsDuplicates = defaults.bool(forKey: Key.clipboardKeepsDuplicates)
        shelfLocation = defaults.string(forKey: Key.shelfLocation) ?? ""
        shelfDefaultStash = defaults.string(forKey: Key.shelfDefaultStash) ?? ""
        shelfDeleteMovesItems = defaults.object(forKey: Key.shelfDeleteMovesItems) as? Bool ?? true
        keepAwakeMouseIdle = MouseWander.normalizedIdle(defaults.object(forKey: Key.keepAwakeMouseIdle) as? Double)
        keepAwakeLowBattery = KeepAwakePolicy.normalizedLowBattery(defaults.object(forKey: Key.keepAwakeLowBattery) as? Int)
        heatWarning = HeatWarning.normalized(defaults.string(forKey: Key.heatWarning))
        timerEnabled = defaults.bool(forKey: Key.timerEnabled)
        timerPlan = defaults.data(forKey: Key.timerPlan).flatMap { try? JSONDecoder().decode(FocusPlan.self, from: $0) } ?? .standard
        timerAutoAdvance = defaults.bool(forKey: Key.timerAutoAdvance)
        timerPausesWhenAway = defaults.object(forKey: Key.timerPausesWhenAway) as? Bool ?? true
        timerAwayMinutes = TimerAwayPolicy.normalizedMinutes(defaults.object(forKey: Key.timerAwayMinutes) as? Int)
        timerAsksOnReturn = defaults.object(forKey: Key.timerAsksOnReturn) as? Bool ?? true
        timerFocusMode = defaults.bool(forKey: Key.timerFocusMode)
        timerSound = defaults.string(forKey: Key.timerSound) ?? TimerSound.standard
        timerMenuBar = defaults.string(forKey: Key.timerMenuBar).flatMap(TimerMenuBarItem.init(rawValue:)) ?? .whileRunning
        timerKeepsAwake = defaults.bool(forKey: Key.timerKeepsAwake)
        switcherEnabled = defaults.bool(forKey: Key.switcherEnabled)
        arrangeEnabled = defaults.bool(forKey: Key.arrangeEnabled)
        arrangeShortcuts = defaults.data(forKey: Key.arrangeShortcuts)
            .flatMap { try? JSONDecoder().decode([String: KeyShortcut?].self, from: $0) } ?? [:]
        arrangeModifiers = (defaults.object(forKey: Key.arrangeModifiers) as? Int)
            .flatMap { ArrangeModifiers(flags: UInt($0)) } ?? .standard
        arrangeOffGroups = Set((defaults.stringArray(forKey: Key.arrangeOffGroups) ?? []).compactMap(ArrangePlacement.Group.init(rawValue:)))
        arrangeGap = ArrangeGap.clamped(defaults.integer(forKey: Key.arrangeGap))
        arrangeRestoresLayouts = defaults.bool(forKey: Key.arrangeRestoresLayouts)
        switcherHiddenApps = defaults.stringArray(forKey: Key.switcherHiddenApps) ?? []
        dictationEnabled = defaults.bool(forKey: Key.dictationEnabled)
        ocrEnabled = defaults.bool(forKey: Key.ocrEnabled)
        keyboardLightEnabled = defaults.bool(forKey: Key.keyboardLightEnabled)
        keyboardLightMode = defaults.string(forKey: Key.keyboardLightMode).flatMap(KeyboardLightMode.init(rawValue:)) ?? .manual
        keyboardLightIdleSeconds = KeyboardLightSettings.idleSeconds(
            defaults.object(forKey: Key.keyboardLightIdleSeconds) as? Int ?? KeyboardLightSettings.defaultIdleSeconds)
        keyboardLightResting = defaults.object(forKey: Key.keyboardLightResting) as? Int ?? KeyboardLightSettings.defaultResting
        keyboardLightTyping = defaults.object(forKey: Key.keyboardLightTyping) as? Int ?? KeyboardLightSettings.defaultTyping
        keyboardLightBreathLow = defaults.object(forKey: Key.keyboardLightBreathLow) as? Int ?? KeyboardLightSettings.defaultBreathLow
        keyboardLightBreathHigh = defaults.object(forKey: Key.keyboardLightBreathHigh) as? Int ?? KeyboardLightSettings.defaultBreathHigh
        keyboardLightBreathSeconds = defaults.object(forKey: Key.keyboardLightBreathSeconds) as? Int ?? KeyboardLightSettings.defaultBreathSeconds
        keyboardLightFlashesForTimers = defaults.object(forKey: Key.keyboardLightFlashesForTimers) as? Bool ?? true
        keyboardLightPulsesForHeat = defaults.object(forKey: Key.keyboardLightPulsesForHeat) as? Bool ?? true
        keyboardLightDimsForRecording = defaults.object(forKey: Key.keyboardLightDimsForRecording) as? Bool ?? true
        profiles = defaults.data(forKey: Key.profiles)
            .flatMap { try? JSONDecoder().decode([Profile].self, from: $0) }?.map { $0.normalized() } ?? []
        ocrShortcut = defaults.data(forKey: Key.ocrShortcut).flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }
        ocrLanguages = defaults.stringArray(forKey: Key.ocrLanguages) ?? []
        dictationTrigger = defaults.data(forKey: Key.dictationTrigger)
            .flatMap { try? JSONDecoder().decode(DictationTrigger.self, from: $0) } ?? .standard
        dictationMode = defaults.string(forKey: Key.dictationMode).flatMap(DictationMode.init(rawValue:)) ?? .hold
        dictationLanguage = defaults.string(forKey: Key.dictationLanguage) ?? Preferences.defaultDictationLanguage
        dictationModel = defaults.string(forKey: Key.dictationModel) ?? DictationCatalog.recommended
        dictationSounds = defaults.object(forKey: Key.dictationSounds) as? Bool ?? true
        dictationWords = defaults.stringArray(forKey: Key.dictationWords) ?? []
        dictationReplacements = defaults.data(forKey: Key.dictationReplacements)
            .flatMap { try? JSONDecoder().decode([DictationReplacement].self, from: $0) } ?? []
        dictationQuiet = defaults.string(forKey: Key.dictationQuiet).flatMap(DictationQuiet.init(rawValue:)) ?? .lower
        dictationStyle = defaults.string(forKey: Key.dictationStyle).flatMap(DictationStyle.init(rawValue:)) ?? .formal
        meetingsEnabled = defaults.bool(forKey: Key.meetingsEnabled)
        meetingsKeepAudio = defaults.bool(forKey: Key.meetingsKeepAudio)
        agentUsageEnabled = defaults.bool(forKey: Key.agentUsageEnabled)
        agentUsage = defaults.data(forKey: Key.agentUsage).flatMap { try? JSONDecoder().decode(AgentUsageSettings.self, from: $0) } ?? .standard
        switcherPreviews = defaults.bool(forKey: Key.switcherPreviews)
        switcherShortcut = defaults.data(forKey: Key.switcherShortcut)
            .map { (try? JSONDecoder().decode(KeyShortcut?.self, from: $0)) ?? .commandTab } ?? .commandTab
        commandBarEnabled = defaults.bool(forKey: Key.commandBarEnabled)
        commandBarShortcut = defaults.data(forKey: Key.commandBarShortcut)
            .map { (try? JSONDecoder().decode(KeyShortcut?.self, from: $0)) ?? .commandSpace } ?? .commandSpace
        commandBarOffModules = Set((defaults.stringArray(forKey: Key.commandBarOffModules) ?? []).compactMap(CommandModule.init(rawValue:)))
        commandBarAliases = defaults.dictionary(forKey: Key.commandBarAliases) as? [String: String] ?? [:]
        commandBarAppSlots = Self.slots(defaults.stringArray(forKey: Key.commandBarAppSlots) ?? [])
        commandBarQuickLinks = defaults.data(forKey: Key.commandBarQuickLinks)
            .flatMap { try? JSONDecoder().decode([QuickLink].self, from: $0) } ?? []
        commandBarSnippets = defaults.data(forKey: Key.commandBarSnippets)
            .flatMap { try? JSONDecoder().decode([CommandSnippet].self, from: $0) } ?? []
        commandBarTranslateTarget = defaults.string(forKey: Key.commandBarTranslateTarget) ?? Self.defaultTranslateTarget
        commandBarTranslateRecent = defaults.data(forKey: Key.commandBarTranslateRecent)
            .flatMap { try? JSONDecoder().decode(TranslateRecents.self, from: $0) } ?? TranslateRecents()
        commandBarFileSearch = defaults.data(forKey: Key.commandBarFileSearch)
            .flatMap { try? JSONDecoder().decode(CommandFileSearchSettings.self, from: $0) } ?? .standard
        commandBarPinnedFolders = defaults.stringArray(forKey: Key.commandBarPinnedFolders) ?? []
        commandBarNamedPorts = NamedPort.normalized(
            defaults.data(forKey: Key.commandBarNamedPorts)
                .flatMap { try? JSONDecoder().decode([NamedPort].self, from: $0) } ?? []
        )
        commandBarProcessSort = defaults.string(forKey: Key.commandBarProcessSort)
            .flatMap(ProcessSort.init(rawValue:)) ?? .cpu
        commandBarProcessView = defaults.string(forKey: Key.commandBarProcessView)
            .flatMap(ProcessGroupingMode.init(rawValue:)) ?? .apps
        thisMacName = LocalDeviceName.normalized(defaults.string(forKey: Key.thisMacName) ?? "")
        searchesLocalNetwork = defaults.bool(forKey: Key.searchesLocalNetwork)
        hiddenSuggestions = defaults.stringArray(forKey: Key.hiddenSuggestions) ?? []
        colorPickerEnabled = defaults.bool(forKey: Key.colorPickerEnabled)
        colorPickerShortcut = defaults.data(forKey: Key.colorPickerShortcut)
            .flatMap { try? JSONDecoder().decode(KeyShortcut.self, from: $0) }
        colorPickerFormat = defaults.string(forKey: Key.colorPickerFormat).flatMap(ColorFormat.init(rawValue:)) ?? .hex
        colorPickerHistory = defaults.data(forKey: Key.colorPickerHistory)
            .flatMap { try? JSONDecoder().decode(ColorHistory.self, from: $0) } ?? ColorHistory()
        colorPickerMenuBar = defaults.bool(forKey: Key.colorPickerMenuBar)
        // Anything that fails validation is dropped, so edited or corrupt stored data can never
        // put an option-like value into an ssh command line.
        devices = Self.decodeDevices(defaults.data(forKey: Key.remoteDevices)).filter { $0.problems.isEmpty }
        seedExampleProfilesIfNeeded()
    }

    // MARK: Menu bar and cards

    /// Metrics pinned to the menu bar, in their order. Never empty.
    var menuBarMetrics: [MenuBarMetric] { menuBarArrangement.selected }
    /// Cards shown in the popover, in their order. May be empty.
    var visibleCards: [LocalCard] { cardArrangement.selected }

    func isPinned(_ metric: MenuBarMetric) -> Bool {
        menuBarArrangement.contains(metric)
    }

    /// The last pinned metric cannot be removed.
    func isPinLocked(_ metric: MenuBarMetric) -> Bool {
        isPinned(metric) && menuBarMetrics.count == 1
    }

    func togglePin(_ metric: MenuBarMetric) {
        setMenuBar(menuBarArrangement.toggling(metric, minimum: 1))
    }

    func movePin(_ metric: MenuBarMetric, to target: MenuBarMetric) {
        setMenuBar(menuBarArrangement.moving(metric, to: target))
    }

    func movePin(_ metric: MenuBarMetric, by offset: Int) {
        setMenuBar(menuBarArrangement.moving(metric, by: offset))
    }

    func isCardVisible(_ card: LocalCard) -> Bool {
        cardArrangement.contains(card)
    }

    func toggleCard(_ card: LocalCard) {
        setCards(cardArrangement.toggling(card, minimum: 0))
    }

    func moveCard(_ card: LocalCard, to target: LocalCard) {
        setCards(cardArrangement.moving(card, to: target))
    }

    func moveCard(_ card: LocalCard, by offset: Int) {
        setCards(cardArrangement.moving(card, by: offset))
    }

    private func setMenuBar(_ arrangement: Arrangement<MenuBarMetric>) {
        menuBarArrangement = arrangement
        defaults.set(arrangement.storedSelection, forKey: Key.menuBarMetrics)
        defaults.set(arrangement.storedOrder, forKey: Key.menuBarOrder)
    }

    private func setCards(_ arrangement: Arrangement<LocalCard>) {
        cardArrangement = arrangement
        defaults.set(arrangement.storedSelection, forKey: Key.visibleCards)
        defaults.set(arrangement.storedOrder, forKey: Key.cardOrder)
    }

    // MARK: Reset

    /// Puts every setting on this object back to its default. Remote devices, this Mac's name and
    /// the device suggestions stay unless `keepingDevices` is false; the first-run welcome is not shown again.
    /// The settings' layout: 1 is the one where only System comes with Sysbar and every other feature
    /// is an extension turned on by choice.
    static let layoutVersion = 1

    /// Moves settings from before extensions to their layout, once: everything is set back, every
    /// extension is off, and the welcome opens to choose them again. The device list, and what the
    /// features kept (stashes, the clipboard's history, recorded calls, speech models), stay. True
    /// when it did, so the welcome can say why it is back.
    @discardableResult
    func moveToExtensionsLayout() -> Bool {
        guard defaults.integer(forKey: Key.layoutVersion) < Self.layoutVersion else { return false }
        defaults.set(Self.layoutVersion, forKey: Key.layoutVersion)
        guard setupCompleted else { return false }
        resetToDefaults(keepingDevices: true)
        for feature in FeatureID.allCases { setOn(feature, false) }
        // Community extensions are chosen again too: each is off until turned on in Settings.
        defaults.removeObject(forKey: "extensionGrants")
        setupCompleted = false
        defaults.set(true, forKey: "welcomeAfterExtensionsMove")
        return true
    }

    func resetToDefaults(keepingDevices: Bool) {
        setMenuBar(Arrangement(order: MenuBarMetric.allCases, selected: MenuBarMetric.defaults))
        setCards(Arrangement(order: LocalCard.allCases, selected: LocalCard.defaults))
        cardLayout = .automatic
        appColumns = AppSortKey.allCases
        defaults.set(OrderedSelection.storedValue(of: appColumns), forKey: Key.appColumns)
        showsApps = true
        appRows = Self.defaultAppRows
        coloredMenuBar = true
        menuBarStyle = .barsAndValues
        batteryMenuBarThreshold = BatteryMenuBar.defaultThreshold
        samplingInterval = SamplingInterval.defaultSeconds
        monitoringEnabled = true
        temperatureUnit = .regionDefault
        showsFanButton = false
        showsKeepAwakeButton = false
        sysbarPlacement = .menuBar
        notchDisplays = .builtIn
        notchBackground = .automatic
        notchIconStyle = .colored
        notchIconSize = .medium
        notchOpening = .click
        notchVisibility = .always
        notchLeftCount = NotchGeometry.leftEarReadouts
        notchEars = .standard
        shelfEnabled = false
        shelfShake = true
        shelfSensitivity = .standard
        shelfModifierEnabled = true
        shelfModifier = .shift
        shelfShortcuts = [:]
        shelfNotchEnabled = true
        shelfIgnoredApps = []
        shelfDefaultStash = ""
        shelfDeleteMovesItems = true
        // Whether the history is on, and where it and the stashes are kept, stay: turning it off deletes
        // it, and another folder would leave the data behind.
        clipboardHistoryLimit = ClipboardHistory.defaultLimit
        clipboardIgnoredApps = ClipboardPrivacy.defaultIgnoredApps
        clipboardRetention = .forever
        clipboardKinds = Set(ClipboardKind.allCases)
        clipboardKeepsDuplicates = false
        keepAwakeMouseIdle = MouseWander.idleSecondsBeforeMoving
        keepAwakeLowBattery = KeepAwakePolicy.lowBatteryPercent
        heatWarning = .standard
        timerEnabled = false
        timerPlan = .standard
        timerAutoAdvance = false
        timerPausesWhenAway = true
        timerAwayMinutes = TimerAwayPolicy.defaultMinutes
        timerAsksOnReturn = true
        timerFocusMode = false
        timerSound = TimerSound.standard
        timerMenuBar = .whileRunning
        timerKeepsAwake = false
        switcherEnabled = false
        switcherShortcut = .commandTab
        commandBarEnabled = false
        commandBarShortcut = .commandSpace
        defaults.removeObject(forKey: Key.commandBarUsage)
        commandBarOffModules = []
        commandBarAliases = [:]
        commandBarAppSlots = Self.slots([])
        commandBarQuickLinks = []
        commandBarSnippets = []
        commandBarTranslateTarget = Self.defaultTranslateTarget
        commandBarTranslateRecent = TranslateRecents()
        commandBarFileSearch = .standard
        commandBarPinnedFolders = []
        commandBarNamedPorts = []
        commandBarProcessSort = .cpu
        commandBarProcessView = .apps
        arrangeEnabled = false
        arrangeShortcuts = [:]
        arrangeModifiers = .standard
        arrangeOffGroups = []
        arrangeGap = 0
        arrangeRestoresLayouts = false
        switcherHiddenApps = []
        ocrEnabled = false
        keyboardLightEnabled = false
        keyboardLightMode = .manual
        keyboardLightIdleSeconds = KeyboardLightSettings.defaultIdleSeconds
        keyboardLightResting = KeyboardLightSettings.defaultResting
        keyboardLightTyping = KeyboardLightSettings.defaultTyping
        keyboardLightBreathLow = KeyboardLightSettings.defaultBreathLow
        keyboardLightBreathHigh = KeyboardLightSettings.defaultBreathHigh
        keyboardLightBreathSeconds = KeyboardLightSettings.defaultBreathSeconds
        keyboardLightFlashesForTimers = true
        keyboardLightPulsesForHeat = true
        keyboardLightDimsForRecording = true
        profiles = []
        defaults.removeObject(forKey: Key.profilesSeeded)
        ocrShortcut = nil
        ocrLanguages = []
        dictationEnabled = false
        dictationTrigger = .standard
        dictationMode = .hold
        dictationLanguage = Preferences.defaultDictationLanguage
        dictationModel = DictationCatalog.recommended
        dictationSounds = true
        dictationWords = []
        dictationReplacements = []
        dictationQuiet = .lower
        dictationStyle = .formal
        meetingsEnabled = false
        meetingsKeepAudio = false
        agentUsageEnabled = false
        agentUsage = .standard
        switcherPreviews = false
        colorPickerEnabled = false
        colorPickerShortcut = nil
        colorPickerFormat = .hex
        colorPickerHistory = ColorHistory()
        defaults.removeObject(forKey: Key.colorPickerHistory)
        colorPickerMenuBar = false
        if !keepingDevices {
            thisMacName = ""
            searchesLocalNetwork = false
            hiddenSuggestions = []
            devices = []
            persistDevices()
        }
    }

    // MARK: Apps table columns

    func isColumnVisible(_ column: AppSortKey) -> Bool {
        appColumns.contains(column)
    }

    func isColumnLocked(_ column: AppSortKey) -> Bool {
        isColumnVisible(column) && appColumns.count == 1
    }

    func toggleColumn(_ column: AppSortKey) {
        appColumns = OrderedSelection.toggling(column, in: appColumns, minimum: 1)
        defaults.set(OrderedSelection.storedValue(of: appColumns), forKey: Key.appColumns)
    }

    // MARK: Remote devices

    func device(id: UUID) -> RemoteDevice? {
        devices.first { $0.id == id }
    }

    /// Adds the device, or replaces the one with the same id. Invalid devices are ignored.
    func saveDevice(_ device: RemoteDevice) {
        guard device.problems.isEmpty else { return }
        if let index = devices.firstIndex(where: { $0.id == device.id }) {
            devices = devices.enumerated().map { $0.offset == index ? device : $0.element }
        } else {
            devices = devices + [device]
        }
        persistDevices()
    }

    func deleteDevice(id: UUID) {
        devices = devices.filter { $0.id != id }
        persistDevices()
    }

    private func persistDevices() {
        if let data = try? JSONEncoder().encode(devices) {
            defaults.set(data, forKey: Key.remoteDevices)
        }
    }

    private static func decodeDevices(_ data: Data?) -> [RemoteDevice] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([RemoteDevice].self, from: data)) ?? []
    }

    // MARK: Profiles

    func profile(id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }

    /// Adds the profile at the end of the list, or replaces the one with the same id.
    func saveProfile(_ profile: Profile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
    }

    /// Changes a profile in place, ignoring an id that is no longer in the list.
    func updateProfile(_ id: UUID, _ change: (inout Profile) -> Void) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        var profile = profiles[index]
        change(&profile)
        profiles[index] = profile
    }

    /// Adds a copy of the profile right below it, off, and returns it.
    @discardableResult
    func duplicateProfile(_ id: UUID) -> Profile? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        let copy = profiles[index].duplicated()
        var list = profiles
        list.insert(copy, at: index + 1)
        profiles = list
        return copy
    }

    /// Adds profiles read from a file at the end of the list.
    func appendProfiles(_ imported: [Profile]) {
        guard !imported.isEmpty else { return }
        profiles = profiles + imported
    }

    func deleteProfile(_ id: UUID) {
        profiles.removeAll { $0.id == id }
    }

    /// Moves a profile one place earlier (-1) or later (+1) in the list, which is also their order
    /// of precedence when more than one matches.
    func moveProfile(_ id: UUID, by offset: Int) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard profiles.indices.contains(target) else { return }
        var copy = profiles
        copy.swapAt(index, target)
        profiles = copy
    }

    /// Moves a profile in front of another one, or to the end when `targetID` is nil. Used by
    /// dragging a row to a new place in the list.
    func moveProfile(_ draggedID: UUID, before targetID: UUID?) {
        guard draggedID != targetID,
              let from = profiles.firstIndex(where: { $0.id == draggedID }) else { return }
        var copy = profiles
        let moved = copy.remove(at: from)
        if let targetID, let to = copy.firstIndex(where: { $0.id == targetID }) {
            copy.insert(moved, at: to)
        } else {
            copy.append(moved)
        }
        if copy != profiles { profiles = copy }
    }

    /// Puts the starter profiles in the first time Sysbar runs with Profiles, switched off so
    /// nothing changes until the user turns one on. Once seeded they never come back after being deleted.
    private func seedExampleProfilesIfNeeded() {
        guard profiles.isEmpty, !defaults.bool(forKey: Key.profilesSeeded) else { return }
        defaults.set(true, forKey: Key.profilesSeeded)
        profiles = Profile.examples()
    }

    private func persistProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Key.profiles)
        }
    }
}

extension MenuBarMetric {
    /// Full name used in the settings window.
    var displayName: String {
        switch self {
        case .cpu: L("Processor (CPU)")
        case .gpu: L("Graphics (GPU)")
        case .memory: L("Memory (RAM)")
        case .power: L("Power")
        case .disk: L("Disk")
        case .network: L("Network")
        }
    }
}

extension LocalCard {
    /// Full name used in the settings window.
    var displayName: String { metric?.displayName ?? L("Load average") }
}

extension AppSortKey {
    /// Column heading in the apps table and name in the settings window.
    var columnTitle: String {
        switch self {
        case .cpu: L("CPU")
        case .memory: L("RAM")
        case .gpu: L("GPU")
        case .power: L("Power")
        case .network: L("Network")
        }
    }

    /// A narrower heading for the table, where "Network" plus the sort mark does not fit.
    var headerTitle: String {
        self == .network ? L("Net") : columnTitle
    }
}
