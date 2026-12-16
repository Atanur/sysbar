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
        case .system: L("System")
        case .notch: L("Notch")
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
        case .general: L("General")
        case .extensions: L("All Extensions")
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.name ?? id
        case .about: L("About")
        }
    }

    var subtitle: String {
        switch self {
        case .thisMac, .device: ""
        case .findDevices: L("Macs on this network and machines in your Tailscale")
        case .system: L("What the readouts show and how they look, in the menu bar, beside the notch and in the panel")
        case .notch: L("The island at the top of the screen: displays, background, ears and icons")
        case .fans: L("Temperature readings and fan control, in their own tab")
        case .keepAwake: L("Keeps the Mac from sleeping, in its own tab")
        case .shelf: L("Keeps files and copies close at hand")
        case .clipboard: L("Keeps what you copy, on this Mac only")
        case .timer: L("Focus rounds, countdowns and a stopwatch, in their own tab")
        case .switcher: L("Every open window under the notch, with a shortcut")
        case .commandBar: L("Apps, files, tools and Sysbar's actions, from one shortcut")
        case .arrange: L("Moves and sizes the front window with shortcuts")
        case .dictation: L("Speak, and the words are typed where you are")
        case .meetings: L("Record calls and write them down on this Mac")
        case .agentUsage: L("How much of your coding tools' limits is used, by kind of limit")
        case .textRecognition: L("Reads the text in a region you draw")
        case .keyboardLight: L("Turns the keyboard backlight on and off")
        case .general: L("Where Sysbar lives, language, startup, updates and reset")
        case .extensions: L("Every feature, what it uses, and whether it is on")
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.description ?? ""
        case .about: L("What's new, help, privacy and data sources")
        }
    }

    var symbol: String {
        switch self {
        case .thisMac: "laptopcomputer"
        case .device: "server.rack"
        case .findDevices: "antenna.radiowaves.left.and.right"
        case .system: "gauge.with.dots.needle.33percent"
        case .notch: "macbook"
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
        case .general: "gearshape"
        case .extensions: "puzzlepiece.extension"
        case .addedExtension(let id): ExtensionManager.shared.manifest(for: id)?.symbol ?? "puzzlepiece.extension"
        case .about: "info.circle"
        }
    }
}

extension SettingsSection {
    /// The header's title; empty for a section without a header.
    var title: String {
        switch self {
        case .features: L("Extensions")
        case .devices: L("Devices")
        case .app: ""
        }
    }
}

/// Marks the Menu Bar or Notch page in the sidebar while Sysbar lives there.
private struct InUseTag: View {
    var body: some View {
        Text(L("In use"))
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

/// The page shown in the settings window. Held outside the view so the menu and the popover can
/// open the window straight onto a given page.
@MainActor
final class SettingsNavigation: ObservableObject {
    @Published var selection: SettingsPage = .start
}

/// The settings window: a grouped sidebar of pages on the left, the selected page on the right.
/// The devices section lists this Mac and every remote device, and its add button adds another.
/// Quitting the app lives at the bottom of the sidebar rather than in the popover.
struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let updater: UpdateChecker
    let helper: HelperConnection
    let keepAwake: KeepAwakeController
    let shelf: ShelfController
    let clipboard: ClipboardController
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject private var extensions = ExtensionManager.shared
    @StateObject private var statuses = DeviceStatusStore()
    /// A new device in the editor, before it is saved.
    @State private var adding: RemoteDevice?
    /// The add button's hover highlight, so its small symbol has a clear, comfortable target.
    @State private var addHovered = false
    /// Sidebar sections folded away by their chevron.
    @State private var collapsed: Set<SettingsSection> = []

    private var deviceIDs: [UUID] { preferences.devices.map(\.id) }

    /// The selection, with a removed device's page replaced by this Mac's.
    private var shown: SettingsPage {
        let page = navigation.selection.resolved(deviceIDs: deviceIDs)
        if case .addedExtension(let id) = page, extensions.manifest(for: id) == nil { return .extensions }
        return page
    }

    /// A section's pages as the sidebar lists them: a feature's only while it is on, and after the
    /// built-in ones, a page for each added extension that is on.
    private func sidebarPages(_ section: SettingsSection) -> [SettingsPage] {
        let pages = section.pages(deviceIDs: deviceIDs).filter(preferences.lists)
        guard section == .features else { return pages }
        return pages + extensions.entries.filter(extensions.isOn).map { .addedExtension($0.id) }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $navigation.selection) {
                    // Headers are plain rows rather than `Section` headers: the native ones show
                    // their chevron only on hover and push the add button aside to make room.
                    ForEach(SettingsSection.allCases, id: \.self) { section in
                        if section.hasHeader {
                            sectionHeader(section)
                                .selectionDisabled()
                                .listRowSeparator(.hidden)
                        } else if section != SettingsSection.allCases.first {
                            // A section without a header still stands apart from the one above.
                            Color.clear.frame(height: 4)
                                .selectionDisabled()
                                .listRowSeparator(.hidden)
                                .accessibilityHidden(true)
                        }
                        if !collapsed.contains(section) {
                            ForEach(sidebarPages(section), id: \.self) { page in
                                sidebarRow(page).tag(page)
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .motion(.easeInOut(duration: 0.18), value: collapsed)
                sidebarFooter
            }
            .background(SidebarMaterial().ignoresSafeArea())
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            // A soft cross-fade between pages.
            ZStack {
                page.id(shown).transition(.opacity)
            }
            .motion(.easeInOut(duration: 0.18), value: shown)
            .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        }
        .frame(minWidth: 760, minHeight: 520)
        // A removed device's page gives way to this Mac's, in the sidebar too.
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

    /// A section's title, with the add button (Devices only) and an always-visible chevron at fixed
    /// widths on the right, so nothing moves when the pointer passes over them.
    private func sectionHeader(_ section: SettingsSection) -> some View {
        let isExpanded = !collapsed.contains(section)
        return HStack(spacing: 6) {
            Button {
                toggle(section)
            } label: {
                Text(section.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(section.title)
            .accessibilityValue(isExpanded ? L("Expanded") : L("Collapsed"))
            .accessibilityAddTraits(.isHeader)
            if section == .devices {
                addMenu
            }
            Button {
                toggle(section)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .padding(.top, 8)
    }

    private func toggle(_ section: SettingsSection) {
        if collapsed.contains(section) {
            collapsed = collapsed.subtracting([section])
        } else {
            collapsed = collapsed.union([section])
        }
    }

    private var addMenu: some View {
        Menu {
            Button(L("Add manually…")) { adding = .blank }
            Button(L("Find on this network…")) { navigation.selection = .findDevices }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(addHovered ? 0.10 : 0.04)))
                .contentShape(Circle())
        }
        // The button style draws the label as SwiftUI does, in its secondary colour in both
        // appearances; `.borderlessButton` turned it into a fixed image, black in dark mode.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { addHovered = $0 }
        .motion(.easeOut(duration: 0.12), value: addHovered)
        .help(L("Add device"))
        .accessibilityLabel(L("Add device"))
    }

    private func sidebarRow(_ page: SettingsPage) -> some View {
        // Same plain grey symbol as the page headers, instead of the sidebar's default
        // accent-coloured icons.
        Label {
            HStack {
                Text(title(of: page)).lineLimit(1)
                if case .device(let id) = page, let status = statuses.status(of: id) {
                    Spacer(minLength: 4)
                    StatusDot(status: status)
                } else if let placement = page.placement, placement == preferences.sysbarPlacement {
                    Spacer(minLength: 4)
                    InUseTag()
                }
            }
        } icon: {
            // Scaled down so the symbol stands no taller than the title beside it.
            Image(systemName: symbol(of: page))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(.secondary)
                .font(.body)
                .imageScale(.small)
                .frame(width: 16)
        }
    }

    private func symbol(of page: SettingsPage) -> String {
        if case .device(let id) = page, let device = preferences.device(id: id) { return device.icon.symbol }
        return page.symbol
    }

    private func title(of page: SettingsPage) -> String {
        switch page {
        case .thisMac: preferences.thisMacTitle
        case .device(let id): preferences.device(id: id)?.name ?? page.title
        default: page.title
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
                Text("v\(AppIdentity.shortVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private var page: some View {
        switch shown {
        case .thisMac: ThisMacPage(preferences: preferences)
        case .device(let id):
            if let device = preferences.device(id: id) {
                RemoteDevicePage(device: device, preferences: preferences, statuses: statuses)
            }
        case .findDevices: FindDevicesPage(preferences: preferences) { adding = $0 }
        case .system: SystemSettingsPage(preferences: preferences) { navigation.selection = .thisMac }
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
        case .agentUsage: AgentUsageSettingsPage(preferences: preferences) { navigation.selection = .notch }
        case .textRecognition: TextRecognitionSettingsPage(preferences: preferences)
        case .keyboardLight: KeyboardLightSettingsPage(preferences: preferences)
        case .general: GeneralSettingsPage(preferences: preferences, updater: updater)
        case .extensions: ExtensionsPage(preferences: preferences, helper: helper) { navigation.selection = $0 }
        case .addedExtension(let id): AddedExtensionPage(extensions: .shared, id: id) { navigation.selection = .extensions }
        case .about: AboutPage(updater: updater, preferences: preferences)
        }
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
