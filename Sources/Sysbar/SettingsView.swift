import AppKit
import SysbarCore
import SwiftUI

@MainActor
extension SettingsPage {
    /// Title of a fixed page. Device pages are titled with the device's name instead; see `SettingsView`.
    var title: String {
        switch self {
        case .thisMac: L("This Mac")
        case .device: L("Device")
        case .findDevices: L("Find devices")
        case .devices: L("Devices")
        case .system: L("Monitoring")
        case .notch: SysbarPlace.current.title
        case .fans: L("Temperature and fans")
        case .keepAwake: L("Keep awake")
        case .shelf: Stash.title
        case .clipboard: L("Clipboard")
        case .timer: L("Timers")
        case .switcher: L("Switcher")
        case .commandBar: L("Command Bar")
        case .arrange: L("Arrange")
        case .dictation: L("Dictation")
        case .meetings: L("Meetings")
        case .agentUsage: L("Agent usage")
        case .textRecognition: L("Text from screen")
        case .keyboardLight: L("Keyboard light")
        case .colorPicker: L("Color picker")
        case .profiles: L("Profiles")
        case .general: L("General")
        case .extensions: L("Extensions")
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.name ?? id
        case .about: L("About")
        }
    }

    var subtitle: String {
        switch self {
        case .thisMac, .device: ""
        case .findDevices: L("Macs on this network and machines in your Tailscale")
        case .devices: L("This Mac and the machines Sysbar watches over SSH")
        case .system: L("What the readouts show and how they look, in the menu bar, beside the notch and in the panel")
        case .notch: SysbarPlace.current.subtitle
        case .fans: L("Temperature readings and fan control")
        case .keepAwake: L("Keeps the Mac from sleeping")
        case .shelf: L("Keeps files and copies close at hand")
        case .clipboard: L("Keeps what you copy, on this Mac only")
        case .timer: L("Focus rounds, countdowns and a stopwatch")
        case .switcher: L("Every open window under the notch, with a shortcut")
        case .commandBar: L("Apps, files, tools and Sysbar's actions, from one shortcut")
        case .arrange: L("Moves and sizes the front window with shortcuts")
        case .dictation: L("Speak, and the words are typed where you are")
        case .meetings: L("Record calls and write them down on this Mac")
        case .agentUsage: L("How much of your coding tools' limits is used, by kind of limit")
        case .textRecognition: L("Reads the text in a region you draw")
        case .keyboardLight: L("Makes the keyboard backlight react to what you do")
        case .colorPicker: L("Picks a color from the screen, copies it in the format you choose and keeps a history")
        case .profiles: L("Turns Sysbar's settings on and off for you, by charger, app, time and more")
        case .general: L("Language, startup, updates and reset")
        case .extensions: L("Every feature, and whether it is on")
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.description ?? ""
        case .about: L("What's new, help, privacy and data sources")
        }
    }

    var symbol: String {
        switch self {
        case .thisMac: "laptopcomputer"
        case .device: "server.rack"
        case .findDevices: "antenna.radiowaves.left.and.right"
        case .devices: "server.rack"
        case .system: "gauge.with.dots.needle.33percent"
        case .notch: SysbarPlace.current.symbol
        case .fans: "fan"
        case .keepAwake: KeepAwakeController.hasLid ? "laptopcomputer" : "cup.and.saucer"
        case .shelf: Stash.symbol
        case .clipboard: "doc.on.clipboard"
        case .timer: "timer"
        case .switcher: "rectangle.stack"
        case .commandBar: "command"
        case .arrange: "rectangle.split.2x1"
        case .dictation: "mic"
        case .meetings: "person.2.wave.2"
        case .agentUsage: "speedometer"
        case .textRecognition: "text.viewfinder"
        case .keyboardLight: "light.max"
        case .colorPicker: "eyedropper"
        case .profiles: "slider.horizontal.3"
        case .general: "gearshape"
        case .extensions: "puzzlepiece.extension"
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.symbol ?? "puzzlepiece.extension"
        case .about: "info.circle"
        }
    }
}

@MainActor
extension SettingsPage {
    /// The name its pages' back buttons carry.
    var backTitle: String { title }
}

/// Where Sysbar lives now, which names the sidebar's second row and its page: the menu bar, the
/// notch, or the top of a screen without a notch.
@MainActor
enum SysbarPlace {
    case menuBar, notch, topOfScreen

    static var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }

    /// Where Sysbar lives now, read from the saved choice wherever a title needs it.
    static var current: SysbarPlace {
        of(SysbarPlacement(rawValue: UserDefaults.standard.string(forKey: Preferences.placementKey) ?? "") ?? .menuBar)
    }

    static func of(_ placement: SysbarPlacement) -> SysbarPlace {
        switch placement {
        case .menuBar: .menuBar
        case .notch: hasNotch ? .notch : .topOfScreen
        }
    }

    var title: String {
        switch self {
        case .menuBar: L("Menu bar")
        case .notch: L("Notch")
        case .topOfScreen: L("Top of screen")
        }
    }

    var subtitle: String {
        switch self {
        case .menuBar: L("Where Sysbar lives, and how its readouts look there")
        case .notch: L("Where Sysbar lives, and what sits beside the notch")
        case .topOfScreen: L("Where Sysbar lives, and what sits in its capsule")
        }
    }

    var symbol: String {
        switch self {
        case .menuBar: "rectangle.topthird.inset.filled"
        case .notch: "macbook"
        case .topOfScreen: "macbook"
        }
    }
}

/// The page shown in the settings window, and how to open the panel on a tab. Held outside the view
/// so the menu, the panel and the Command Bar can open the window straight onto a given page.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selection: SettingsPage = .start
    var openTab: (PopoverSection) -> Void = { _ in }
}

/// The settings window: five fixed rows in the sidebar, the selected page on the right. An
/// extension's page opens from the Extensions list and a device's from the Devices list, each with a
/// back button, while their row stays selected in the sidebar.
struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let updater: UpdateChecker
    let helper: HelperConnection
    let keepAwake: KeepAwakeController
    let shelf: ShelfController
    let clipboard: ClipboardController
    let profiles: ProfilesController
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject private var extensions = ExtensionManager.shared
    @StateObject private var statuses = DeviceStatusStore()
    @StateObject private var permissions: PermissionWatch
    /// A new device in the editor, before it is saved.
    @State private var adding: RemoteDevice?

    init(
        preferences: Preferences, updater: UpdateChecker, helper: HelperConnection, keepAwake: KeepAwakeController,
        shelf: ShelfController, clipboard: ClipboardController, profiles: ProfilesController,
        navigation: SettingsNavigation
    ) {
        self.preferences = preferences
        self.updater = updater
        self.helper = helper
        self.keepAwake = keepAwake
        self.shelf = shelf
        self.clipboard = clipboard
        self.profiles = profiles
        self.navigation = navigation
        _permissions = StateObject(wrappedValue: PermissionWatch(preferences: preferences, helper: helper))
    }

    /// Space between the window's buttons and the first sidebar row.
    private static let sidebarTopInset: CGFloat = 12

    private var deviceIDs: [UUID] { preferences.devices.map(\.id) }

    /// The selection, with a removed device's or extension's page replaced by its list.
    private var shown: SettingsPage {
        let page = navigation.selection.resolved(deviceIDs: deviceIDs)
        if case .addedExtension(let id) = page, extensions.manifest(for: id) == nil { return .extensions }
        return page
    }

    /// The sidebar's selection: the row of the page shown. Picking a row shows that row's page.
    private var sidebarSelection: Binding<SettingsPage> {
        Binding(
            get: { shown.sidebarRow },
            set: { row in if row != shown.sidebarRow || row != shown { navigation.selection = row } }
        )
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: sidebarSelection) {
                    ForEach(SettingsPage.sidebar, id: \.self) { page in
                        sidebarRow(page).tag(page)
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                // Room under the window's buttons, so the first row does not sit right against them.
                .padding(.top, Self.sidebarTopInset)
                sidebarFooter
            }
            .background(SidebarMaterial().ignoresSafeArea())
            .navigationSplitViewColumnWidth(min: 200, ideal: 210, max: 260)
        } detail: {
            // A soft cross-fade between pages.
            ZStack {
                page.id(shown).transition(.opacity)
            }
            .motion(.easeInOut(duration: 0.18), value: shown)
            .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        }
        .frame(minWidth: 760, minHeight: 520)
        .environment(\.openSettingsPage) { navigation.selection = $0 }
        .environment(\.openPanelTab) { navigation.openTab($0) }
        .environmentObject(permissions)
        .onAppear { permissions.start() }
        .onDisappear { permissions.stop() }
        // A removed device's page gives way to the Devices list.
        .onChange(of: deviceIDs) { _, ids in navigation.selection = navigation.selection.resolved(deviceIDs: ids) }
        .sheet(item: $adding) { device in
            DeviceEditor(
                device: device,
                onSave: { saved in
                    preferences.saveDevice(saved)
                    adding = nil
                    navigation.selection = .device(saved.id)
                },
                onCancel: { adding = nil }
            )
        }
    }

    private func sidebarRow(_ page: SettingsPage) -> some View {
        let place = SysbarPlace.of(preferences.sysbarPlacement)
        return Label {
            HStack {
                Text(page == .notch ? place.title : page.title).lineLimit(1)
                if page == .extensions, !permissions.lacking.isEmpty {
                    Spacer(minLength: 4)
                    NeedsPermissionMark()
                }
            }
        } icon: {
            // Scaled down so the symbol stands no taller than the title beside it.
            Image(systemName: page == .notch ? place.symbol : page.symbol)
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.secondary)
                .font(.body)
                .imageScale(.small)
                .frame(width: 16)
        }
    }

    /// Quit and the version, on one line at the bottom of the sidebar.
    private var sidebarFooter: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label(L("Quit"), systemImage: "power")
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Quits the app; the menu bar readout disappears too"))
                Spacer(minLength: 0)
                // A test build says so, in red, so it is never mistaken for the release.
                Text("v\(AppIdentity.shortVersion)\(AppIdentity.isBeta ? "-beta" : "")")
                    .font(.caption2)
                    .foregroundStyle(AppIdentity.isBeta ? AnyShapeStyle(Color.red) : AnyShapeStyle(.tertiary))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var page: some View {
        switch shown {
        case .devices: DevicesPage(preferences: preferences, statuses: statuses) { adding = .blank }
        case .thisMac: ThisMacPage(preferences: preferences)
        case .device(let id):
            if let device = preferences.device(id: id) {
                RemoteDevicePage(device: device, preferences: preferences, statuses: statuses)
            }
        case .findDevices: FindDevicesPage(preferences: preferences) { adding = $0 }
        case .system: SystemSettingsPage(preferences: preferences)
        case .notch: NotchSettingsPage(preferences: preferences)
        case .fans: FansPage(preferences: preferences, helper: helper)
        case .keepAwake: KeepAwakePage(preferences: preferences, keepAwake: keepAwake, helper: helper)
        case .shelf: ShelfPage(preferences: preferences, shelf: shelf)
        case .clipboard: ClipboardSettingsPage(preferences: preferences, clipboard: clipboard)
        case .timer: TimerSettingsPage(preferences: preferences)
        case .switcher: SwitcherSettingsPage(preferences: preferences)
        case .commandBar: CommandBarSettingsPage(preferences: preferences)
        case .arrange: ArrangeSettingsPage(preferences: preferences)
        case .dictation: DictationSettingsPage(preferences: preferences, models: .shared)
        case .meetings: MeetingsSettingsPage(preferences: preferences, store: .shared)
        case .agentUsage: AgentUsageSettingsPage(preferences: preferences)
        case .textRecognition: TextRecognitionSettingsPage(preferences: preferences)
        case .keyboardLight: KeyboardLightSettingsPage(preferences: preferences)
        case .colorPicker: ColorPickerSettingsPage(preferences: preferences)
        case .profiles: ProfilesSettingsPage(preferences: preferences, runtime: profiles)
        case .general: GeneralSettingsPage(preferences: preferences, updater: updater)
        case .extensions: ExtensionsPage(preferences: preferences, helper: helper)
        case .addedExtension(let id): AddedExtensionPage(extensions: .shared, preferences: preferences, id: id) { navigation.selection = .extensions }
        case .about: AboutPage(updater: updater, preferences: preferences)
        }
    }
}

/// The orange mark of an extension that lacks a permission it needs, in the list and the sidebar.
struct NeedsPermissionMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.circle.fill")
            .foregroundStyle(.orange)
            .help(L("Needs a permission to work"))
            .accessibilityLabel(L("Needs a permission to work"))
    }
}

/// The native sidebar material, drawn behind the header, list and footer. The window is made
/// non-opaque so the desktop shows through it, as it does in System Settings.
private struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
