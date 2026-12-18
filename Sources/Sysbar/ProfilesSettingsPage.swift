import AppKit
import SwiftUI
import SysbarCore
import UniformTypeIdentifiers

/// Profiles in Settings: the list of profiles and, in a subpage each, its name, triggers and
/// actions. Profiles are automatic only: a profile with triggers turns on while any of them holds,
/// and one without triggers never turns on.
struct ProfilesSettingsPage: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var runtime: ProfilesController

    var body: some View {
        SettingsPageScaffold(page: .profiles, animating: AnyHashable(preferences.profiles.count)) {
            ProfilesListContent(preferences: preferences, runtime: runtime)
        }
    }
}

/// The list of profiles inside the page's scaffold, where `openSubpage` is in the environment.
/// Rows are dragged by their handle to a new place, which is also their order of precedence.
private struct ProfilesListContent: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var runtime: ProfilesController
    @Environment(\.openSubpage) private var openSubpage
    @State private var targeted: UUID?
    @State private var endTargeted = false

    private static let dragPrefix = "profile:"

    var body: some View {
        SettingsGroup(
            title: L("Profiles"),
            footer: L("A profile with triggers turns on while any of them is true and off when none is. A profile without triggers never turns on. Only one profile is on at a time: the first profile in the list whose triggers match wins. Drag a row to change its place.")
        ) {
            let profiles = preferences.profiles
            if profiles.isEmpty {
                SettingsRow(
                    title: L("No profiles yet"),
                    subtitle: L("Add one to switch keep awake, the keyboard light and the volume for you.")
                ) { EmptyView() }
            } else {
                ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                    if index > 0 { RowDivider() }
                    row(profile, index: index, profiles: profiles)
                }
                // Dropped here, a profile goes last.
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 20)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) { if endTargeted { ProfileDropLine() } }
                    .dropDestination(for: String.self) { dropped, _ in
                        guard let moved = Self.profileID(in: dropped) else { return false }
                        withAnimation(.snappy) { preferences.moveProfile(moved, before: nil) }
                        return true
                    } isTargeted: { endTargeted = $0 }
            }
            RowDivider()
            HStack(spacing: 14) {
                Button(L("Import…")) {
                    if let imported = ProfileFiles.choose() { preferences.appendProfiles(imported) }
                }
                Button(L("Export all…")) {
                    ProfileFiles.export(preferences.profiles, suggestedName: L("Sysbar profiles"))
                }
                .disabled(preferences.profiles.isEmpty)
                Spacer()
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            RowDivider()
            Button(action: addProfile) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").foregroundStyle(.tint)
                    Text(L("Add profile"))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("Creates a profile and opens its editor"))
        }
    }

    private func row(_ profile: Profile, index: Int, profiles: [Profile]) -> some View {
        ProfileListRow(
            profile: profile,
            isActive: runtime.isActive(profile.id),
            onOpen: { openEditor(profile) },
            onSetEnabled: { value in
                preferences.updateProfile(profile.id) { $0.isEnabled = value }
            }
        )
        .contentShape(Rectangle())
        .draggable(Self.dragPrefix + profile.id.uuidString) {
            Text(displayName(profile)).padding(.horizontal, 10).padding(.vertical, 6)
        }
        .overlay(alignment: .top) { if targeted == profile.id { ProfileDropLine() } }
        .dropDestination(for: String.self) { dropped, _ in
            guard let moved = Self.profileID(in: dropped) else { return false }
            withAnimation(.snappy) { preferences.moveProfile(moved, before: profile.id) }
            return true
        } isTargeted: { inside in
            if inside { targeted = profile.id } else if targeted == profile.id { targeted = nil }
        }
        .contextMenu {
            Button(L("Duplicate")) { preferences.duplicateProfile(profile.id) }
            Divider()
            Button(L("Move up")) {
                if index > 0 {
                    withAnimation(.snappy) { preferences.moveProfile(profile.id, before: profiles[index - 1].id) }
                }
            }.disabled(index == 0)
            Button(L("Move down")) {
                if index < profiles.count - 1 {
                    let next = index + 2 < profiles.count ? profiles[index + 2].id : nil
                    withAnimation(.snappy) { preferences.moveProfile(profile.id, before: next) }
                }
            }.disabled(index == profiles.count - 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: L("Move up")) {
            if index > 0 {
                withAnimation(.snappy) { preferences.moveProfile(profile.id, before: profiles[index - 1].id) }
            }
        }
        .accessibilityAction(named: L("Move down")) {
            if index < profiles.count - 1 {
                let next = index + 2 < profiles.count ? profiles[index + 2].id : nil
                withAnimation(.snappy) { preferences.moveProfile(profile.id, before: next) }
            }
        }
    }

    private func displayName(_ profile: Profile) -> String {
        let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("Untitled profile") : trimmed
    }

    private func addProfile() {
        let profile = Profile(name: L("New profile"))
        preferences.saveProfile(profile)
        openEditor(profile)
    }

    private func openEditor(_ profile: Profile) {
        openSubpage(Subpage(
            title: profile.name.isEmpty ? L("New profile") : profile.name,
            subtitle: L("Triggers and actions"),
            content: AnyView(ProfileEditorView(preferences: preferences, runtime: runtime, profileID: profile.id))
        ))
    }

    private static func profileID(in dropped: [String]) -> UUID? {
        dropped.first
            .flatMap { $0.hasPrefix(dragPrefix) ? String($0.dropFirst(dragPrefix.count)) : nil }
            .flatMap(UUID.init(uuidString:))
    }
}

/// The blue line that shows where a dragged row will land.
private struct ProfileDropLine: View {
    var body: some View {
        Capsule().fill(Color.accentColor).frame(height: 3).padding(.horizontal, 8).offset(y: -1.5)
            .allowsHitTesting(false)
    }
}

/// One profile in the list: its name and what it watches and does, its switch, a drag handle and
/// a chevron into its editor.
private struct ProfileListRow: View {
    let profile: Profile
    let isActive: Bool
    let onOpen: () -> Void
    let onSetEnabled: (Bool) -> Void

    private var displayName: String {
        let trimmed = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("Untitled profile") : trimmed
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    IconTile(symbol: "slider.horizontal.3", size: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(displayName).lineLimit(1)
                            if profile.isEnabled && isActive {
                                badge(L("On"), tint: .accentColor)
                            }
                        }
                        Text(ProfileText.triggers(profile.triggers))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        Text(ProfileText.actions(profile.actions))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer(minLength: 12)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("Opens its editor"))
            RowToggle(isOn: Binding(get: { profile.isEnabled }, set: onSetEnabled))
                .environment(\.settingsRowTitle, displayName)
                .help(L("Enabled"))
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .help(L("Drag to change the order"))
                .accessibilityHidden(true)
            Button(action: onOpen) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 16, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private func badge(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(tint.opacity(0.14)))
    }
}

/// A profile's own page: name, enabled, its triggers, its actions and deleting it.
private struct ProfileEditorView: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var runtime: ProfilesController
    let profileID: UUID
    @Environment(\.dismissSubpage) private var dismissSubpage
    @State private var showingPicker = false

    var body: some View {
        Group {
            if let profile = preferences.profile(id: profileID) {
                content(profile)
            } else {
                SettingsGroup {
                    SettingsRow(title: L("This profile was removed.")) { EmptyView() }
                }
            }
        }
        .sheet(isPresented: $showingPicker) {
            ProfileActionPicker(preferences: preferences, runtime: runtime, profileID: profileID, isPresented: $showingPicker)
        }
    }

    @ViewBuilder
    private func content(_ profile: Profile) -> some View {
        SettingsGroup {
            SettingsRow(title: L("Name")) {
                TextField(L("Profile name"), text: Binding(
                    get: { preferences.profile(id: profileID)?.name ?? "" },
                    set: { value in preferences.updateProfile(profileID) { $0.name = value } }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .accessibilityLabel(L("Name"))
            }
            RowDivider(inset: 12)
            SettingsRow(title: L("Enabled"), subtitle: L("Off keeps it in the list without turning it on")) {
                RowToggle(isOn: Binding(
                    get: { preferences.profile(id: profileID)?.isEnabled ?? false },
                    set: { value in preferences.updateProfile(profileID) { $0.isEnabled = value } }
                ))
            }
        }

        SettingsGroup(
            title: L("Triggers"),
            footer: L("The profile turns on while any of these is true, and off when none is. Without triggers it never turns on. A schedule whose start and end are the same time lasts all day.")
        ) {
            ForEach(Array(profile.triggers.enumerated()), id: \.offset) { index, trigger in
                if index > 0 { RowDivider() }
                ProfileTriggerRow(
                    trigger: trigger,
                    onChange: { changed in
                        preferences.updateProfile(profileID) { current in
                            guard index < current.triggers.count else { return }
                            current.triggers[index] = changed
                        }
                    },
                    onRemove: {
                        preferences.updateProfile(profileID) { current in
                            guard index < current.triggers.count else { return }
                            current.triggers.remove(at: index)
                        }
                    }
                )
            }
            if !profile.triggers.isEmpty { RowDivider() }
            addMenu(L("Add trigger")) {
                ForEach(ProfileTrigger.Kind.allCases, id: \.rawValue) { kind in
                    Button(ProfileText.triggerKindTitle(kind)) {
                        preferences.updateProfile(profileID) { $0.triggers.append(.defaultValue(for: kind)) }
                    }
                }
            }
        }

        SettingsGroup(
            title: L("Actions"),
            footer: L("Leaving a profile puts back what it changed: the keyboard light, volume, keep awake, fans, timers and extensions return to how they were. A shortcut is only run when the profile turns on and is not undone.")
        ) {
            ForEach(Array(profile.actions.enumerated()), id: \.offset) { index, action in
                if index > 0 { RowDivider() }
                ProfileActionRow(
                    preferences: preferences,
                    action: action,
                    onChange: { changed in
                        preferences.updateProfile(profileID) { current in
                            guard index < current.actions.count else { return }
                            current.actions[index] = changed
                        }
                    },
                    onRemove: {
                        preferences.updateProfile(profileID) { current in
                            guard index < current.actions.count else { return }
                            current.actions.remove(at: index)
                        }
                    }
                )
            }
            let hasNewActions = runtime.actionOptions.contains { option in
                !profile.actions.contains { $0.target == option.target }
            }
            if hasNewActions {
                if !profile.actions.isEmpty { RowDivider() }
                Button {
                    showingPicker = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").foregroundStyle(.tint)
                        Text(L("Add action"))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Opens the list of actions"))
            }
        }

        SettingsGroup {
            SettingsRow(title: L("Duplicate"), subtitle: L("Adds a copy below, off, to edit")) {
                Button(L("Duplicate")) {
                    preferences.duplicateProfile(profileID)
                    dismissSubpage()
                }
            }
            RowDivider(inset: 12)
            SettingsRow(title: L("Export"), subtitle: L("Saves this profile to a file")) {
                Button(L("Export…")) {
                    ProfileFiles.export([profile], suggestedName: profile.name.isEmpty ? L("Profile") : profile.name)
                }
            }
            RowDivider(inset: 12)
            SettingsRow(title: L("Delete profile"), subtitle: L("Turns it off and removes its triggers and actions")) {
                Button(L("Delete…"), role: .destructive) {
                    preferences.deleteProfile(profileID)
                    dismissSubpage()
                }
            }
        }
    }

    private func addMenu<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Menu(content: content) {
                Label(title, systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(title)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}

/// One trigger in the editor: its kind on the left, its settings beside it and a remove button.
private struct ProfileTriggerRow: View {
    let trigger: ProfileTrigger
    let onChange: (ProfileTrigger) -> Void
    let onRemove: () -> Void

    private var title: String { ProfileText.triggerKindTitle(trigger.kind) }

    var body: some View {
        switch trigger {
        case .pluggedIn, .onBattery, .externalDisplayConnected, .externalDisplayDisconnected, .always:
            SettingsRow(title: title) { removeButton }
        case .batteryBelow(let percent):
            SettingsRow(title: title) {
                HStack(spacing: 8) {
                    percentPicker(L("Battery at or below"), percent, choices: ProfileTrigger.batteryPercentChoices) {
                        onChange(.batteryBelow(percent: $0))
                    }
                    removeButton
                }
            }
        case .batteryAbove(let percent):
            SettingsRow(title: title) {
                HStack(spacing: 8) {
                    percentPicker(L("Battery at or above"), percent, choices: ProfileTrigger.batteryPercentChoices) {
                        onChange(.batteryAbove(percent: $0))
                    }
                    removeButton
                }
            }
        case .idleAtLeast(let minutes):
            SettingsRow(title: title) {
                HStack(spacing: 8) {
                    Picker(L("Idle for at least"), selection: Binding(
                        get: { minutes },
                        set: { onChange(.idleAtLeast(minutes: $0)) }
                    )) {
                        ForEach(minuteChoices(including: minutes), id: \.self) { value in
                            Text(L("%@ min", "\(value)")).tag(value)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                    removeButton
                }
            }
        case .appOpen(let app):
            SettingsRow(title: L("App is open"), subtitle: app.name.isEmpty ? L("No app chosen") : app.name) {
                HStack(spacing: 8) {
                    Button(L("Choose App…"), action: chooseApp)
                    removeButton
                }
            }
        case .schedule(let schedule):
            scheduleRow(schedule)
        }
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .help(L("Remove %@", title))
        .accessibilityLabel(L("Remove %@", title))
    }

    private func percentPicker(
        _ label: String, _ current: Int, choices: [Int], set: @escaping (Int) -> Void
    ) -> some View {
        let values = choices.contains(current) ? choices : (choices + [current]).sorted()
        return Picker(label, selection: Binding(get: { current }, set: set)) {
            ForEach(values, id: \.self) { value in
                Text("\(value)%").tag(value)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .fixedSize()
        .accessibilityLabel(label)
    }

    private func minuteChoices(including current: Int) -> [Int] {
        let choices = ProfileTrigger.idleMinuteChoices
        return choices.contains(current) ? choices : (choices + [current]).sorted()
    }

    private func chooseApp() {
        if let app = ProfileAppChooser.choose() { onChange(.appOpen(app)) }
    }

    private func scheduleRow(_ schedule: ProfileSchedule) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("Schedule"))
                Spacer()
                removeButton
            }
            HStack(spacing: 4) {
                ForEach(ProfileWeekday.ordered(for: .current), id: \.self) { weekday in
                    dayButton(weekday, isOn: schedule.weekdays.contains(weekday)) {
                        var days = schedule.weekdays
                        if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
                        onChange(.schedule(ProfileSchedule(
                            weekdays: days, startMinute: schedule.startMinute, endMinute: schedule.endMinute
                        )))
                    }
                }
            }
            HStack(spacing: 10) {
                Text(L("From")).foregroundStyle(.secondary)
                DatePicker(L("From"), selection: timeBinding(schedule.startMinute) { minute in
                    onChange(.schedule(ProfileSchedule(
                        weekdays: schedule.weekdays, startMinute: minute, endMinute: schedule.endMinute
                    )))
                }, displayedComponents: .hourAndMinute)
                .labelsHidden()
                Text(L("To")).foregroundStyle(.secondary)
                DatePicker(L("To"), selection: timeBinding(schedule.endMinute) { minute in
                    onChange(.schedule(ProfileSchedule(
                        weekdays: schedule.weekdays, startMinute: schedule.startMinute, endMinute: minute
                    )))
                }, displayedComponents: .hourAndMinute)
                .labelsHidden()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func dayButton(_ weekday: ProfileWeekday, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(ProfileText.weekdaySymbol(weekday))
                .font(.caption.weight(isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(minWidth: 30)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isOn ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ProfileText.weekdayName(weekday))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func timeBinding(_ minute: Int, set: @escaping (Int) -> Void) -> Binding<Date> {
        profileTimeBinding(minute, set: set)
    }
}

/// Lets the user pick an app to watch, for triggers and for keep awake's "while an app is open".
@MainActor
enum ProfileAppChooser {
    static func choose() -> ProfileApp? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = L("Choose an app")
        panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        return ProfileApp(bundleID: Bundle(url: url)?.bundleIdentifier ?? "", name: name)
    }
}

/// A time of day, as minutes after midnight, for a `DatePicker` showing hours and minutes.
func profileTimeBinding(_ minute: Int, set: @escaping (Int) -> Void) -> Binding<Date> {
    let calendar = Calendar.current
    return Binding(
        get: {
            calendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: minute / 60, minute: minute % 60)) ?? Date()
        },
        set: { date in
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            set((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
        }
    )
}

/// One action in the editor: what it controls and its setting, with a remove button.
private struct ProfileActionRow: View {
    @ObservedObject var preferences: Preferences
    let action: ProfileAction
    let onChange: (ProfileAction) -> Void
    let onRemove: () -> Void

    var body: some View {
        if case .runScripts(let lines) = action {
            ProfileScriptsEditor(lines: lines, onChange: { onChange(.runScripts($0)) }, onRemove: onRemove)
        } else if case .appearance(let appearance) = action {
            ProfileAppearanceEditor(
                preferences: preferences, appearance: appearance,
                onChange: { onChange(.appearance($0)) }, onRemove: onRemove
            )
        } else {
            row
        }
    }

    private var row: some View {
        SettingsRow(title: ProfileText.rowTitle(action)) {
            HStack(spacing: 8) {
                controls
                Button(action: onRemove) {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(L("Remove %@", ProfileText.actionTitle(action)))
                .accessibilityLabel(L("Remove %@", ProfileText.actionTitle(action)))
            }
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch action {
        case .keyboardLightMode:
            EmptyView()
        case .keepAwake:
            // Each way of keeping awake is its own action; the title says which, nothing to set.
            EmptyView()
        case .keepAwakeUntil(let minute):
            DatePicker(L("Until a time…"), selection: profileTimeBinding(minute) { onChange(.keepAwakeUntil(minuteOfDay: $0)) },
                       displayedComponents: .hourAndMinute)
                .labelsHidden()
                .accessibilityLabel(L("Until a time…"))
        case .keepAwakeWhileApp(let app):
            Button(app.name.isEmpty ? L("Choose an app") : app.name) {
                if let chosen = ProfileAppChooser.choose() { onChange(.keepAwakeWhileApp(chosen)) }
            }
            .accessibilityLabel(L("While an app is open"))
        case .keepAwakeMovesMouse(let isOn):
            Picker(L("Move the mouse when idle"), selection: Binding(
                get: { isOn },
                set: { onChange(.keepAwakeMovesMouse($0)) }
            )) {
                Text(L("On")).tag(true)
                Text(L("Off")).tag(false)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        case .keyboardLight(let light):
            let choices: [Int] = {
                let base = [10, 25, 50, 75, 100]
                if case .on(let percent) = light, !base.contains(percent) {
                    return (base + [percent]).sorted()
                }
                return base
            }()
            Menu {
                Button(ProfileText.keyboardLightTitle(.off)) { onChange(.keyboardLight(.off)) }
                ForEach(choices, id: \.self) { percent in
                    Button(ProfileText.keyboardLightTitle(.on(percent: percent))) {
                        onChange(.keyboardLight(.on(percent: percent)))
                    }
                }
            } label: {
                Text(ProfileText.keyboardLightTitle(light))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(L("Keyboard light"))
        case .fan(let fan):
            let choices: [Int] = {
                let base = Array(stride(from: 20, through: 100, by: 10))
                if case .manual(let percent) = fan, !base.contains(percent) {
                    return (base + [percent]).sorted()
                }
                return base
            }()
            Menu {
                Button(ProfileText.fanTitle(.automatic)) { onChange(.fan(.automatic)) }
                ForEach(choices, id: \.self) { percent in
                    Button(ProfileText.fanTitle(.manual(percent: percent))) {
                        onChange(.fan(.manual(percent: percent)))
                    }
                }
            } label: {
                Text(ProfileText.fanTitle(fan))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityLabel(L("Fans"))
        case .timer(let timer):
            Picker(L("Timer"), selection: Binding(
                get: { timer },
                set: { onChange(.timer($0)) }
            )) {
                ForEach(ProfileTimer.allCases, id: \.self) { value in
                    Text(ProfileText.timerTitle(value)).tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(L("Timer"))
        case .extensionSet(let features):
            ProfileExtensionSetControl(preferences: preferences, features: features) { onChange(.extensionSet($0)) }
        case .appearance, .runScripts, .wifi, .bluetooth, .lowPowerMode, .mirrorDisplays, .mainDisplay, .audioOutput, .audioInput:
            EmptyView()
        case .switchExtension(let feature, let isOn):
            Picker(L("Enabled"), selection: Binding(
                get: { isOn },
                set: { onChange(.switchExtension(feature: feature, isOn: $0)) }
            )) {
                Text(L("On")).tag(true)
                Text(L("Off")).tag(false)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(L("Enabled"))
        case .displayBrightness(let percent):
            let choices: [Int] = {
                let base = Array(stride(from: 10, through: 100, by: 10))
                return base.contains(percent) ? base : (base + [percent]).sorted()
            }()
            Picker(L("Display brightness"), selection: Binding(
                get: { percent },
                set: { onChange(.displayBrightness(percent: $0)) }
            )) {
                ForEach(choices, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(L("Display brightness"))
        case .volume(let percent):
            let choices: [Int] = {
                let base = Array(stride(from: 0, through: 100, by: 10))
                return base.contains(percent) ? base : (base + [percent]).sorted()
            }()
            Picker(L("Volume"), selection: Binding(
                get: { percent },
                set: { onChange(.volume(percent: $0)) }
            )) {
                ForEach(choices, id: \.self) { value in
                    Text("\(value)%").tag(value)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(L("Volume"))
        case .runShortcut(let name):
            ShortcutChoice(name: name) { onChange(.runShortcut($0)) }
        }
    }
}

/// A text field that only commits a shortcut name when editing ends, so typing in the active
/// profile's editor cannot run half-typed names.
struct ShortcutNameField: View {
    let name: String
    let onCommit: (String) -> Void
    @State private var draft: String
    @FocusState private var focused: Bool

    init(name: String, onCommit: @escaping (String) -> Void) {
        self.name = name
        self.onCommit = onCommit
        _draft = State(initialValue: name)
    }

    var body: some View {
        TextField(L("Shortcut name"), text: $draft)
            .textFieldStyle(.roundedBorder)
            .frame(width: 180)
            .focused($focused)
            .onSubmit(commit)
            .onChange(of: focused) { _, isFocused in
                if !isFocused { commit() }
            }
            .onChange(of: name) { _, newValue in
                if !focused { draft = newValue }
            }
            .onDisappear(perform: commit)
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != name else { return }
        onCommit(trimmed)
    }
}

/// The sheet opened by "Add action": a searchable, grouped list of what the extensions and
/// Sysbar's own actions offer, each with an icon and a line about what it does. Actions already
/// in the profile are marked Added and cannot be picked again.
private struct ProfileActionPicker: View {
    @ObservedObject var preferences: Preferences
    @ObservedObject var runtime: ProfilesController
    let profileID: UUID
    @Binding var isPresented: Bool
    @State private var search = ""

    private var filteredOptions: [ProfileActionOption] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let options = runtime.actionOptions
        guard !query.isEmpty else { return options }
        return options.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.subtitle.localizedCaseInsensitiveContains(query)
                || $0.group.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Add action")).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(L("Cancel")) { isPresented = false }
                    .keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L("Search actions"), text: $search)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))

            let options = filteredOptions
            if options.isEmpty {
                Text(L("No action matches “%@”", search))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ForEach(ProfileActionGroup.allCases) { group in
                            let inGroup = options.filter { $0.group == group }
                            if !inGroup.isEmpty {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.leading, 4)
                                        .accessibilityAddTraits(.isHeader)
                                    VStack(spacing: 0) {
                                        ForEach(Array(inGroup.enumerated()), id: \.element.id) { index, option in
                                            if index > 0 { RowDivider() }
                                            optionRow(option)
                                        }
                                    }
                                    .settingsCard()
                                }
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.automatic)
            }
        }
        .padding(20)
        .frame(width: 480, height: 540)
    }

    private func optionRow(_ option: ProfileActionOption) -> some View {
        let added = preferences.profile(id: profileID)?.actions.contains { $0.variant == option.action.variant } ?? false
        return Button {
            preferences.updateProfile(profileID) { $0.setAction(option.action) }
            isPresented = false
        } label: {
            HStack(spacing: 10) {
                IconTile(symbol: option.symbol, size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                    if !option.subtitle.isEmpty {
                        Text(option.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 12)
                if added {
                    Label(L("Added"), systemImage: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .opacity(added ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(added)
        .accessibilityHint(added ? L("Already in this profile") : L("Adds this action to the profile"))
    }
}

/// Words for triggers, actions and the little pieces they are made of, shared by the list and the
/// editor and written through `L(...)` so they translate.
@MainActor
enum ProfileText {
    static func triggers(_ triggers: [ProfileTrigger]) -> String {
        guard !triggers.isEmpty else { return L("No triggers") }
        return triggers.map(trigger).joined(separator: L(" or "))
    }

    static func trigger(_ trigger: ProfileTrigger) -> String {
        switch trigger {
        case .pluggedIn: L("Charger plugged in")
        case .onBattery: L("On battery")
        case .batteryBelow(let percent): L("Battery at or below %@%%", "\(percent)")
        case .batteryAbove(let percent): L("Battery at or above %@%%", "\(percent)")
        case .appOpen(let app): app.name.isEmpty ? L("An app is open") : L("App is open: %@", app.name)
        case .schedule(let schedule):
            L("%1$@, %2$@–%3$@", days(schedule.weekdays), clock(schedule.startMinute), clock(schedule.endMinute))
        case .externalDisplayConnected: L("External display connected")
        case .externalDisplayDisconnected: L("No external display")
        case .idleAtLeast(let minutes): L("Idle for at least %@ min", "\(minutes)")
        case .always: L("Always, when no profile above matches")
        }
    }

    static func actions(_ actions: [ProfileAction]) -> String {
        guard !actions.isEmpty else { return L("Changes nothing") }
        return actions.map(action).joined(separator: ", ")
    }

    static func action(_ action: ProfileAction) -> String {
        switch action {
        case .keepAwake(let choice):
            return keepAwakeTitle(choice)
        case .keepAwakeUntil(let minute):
            return L("Keep awake until %@", clock(minute))
        case .keepAwakeWhileApp(let app):
            return app.name.isEmpty ? L("While an app is open") : L("Keep awake while %@ is open", app.name)
        case .keepAwakeMovesMouse:
            return L("Move the mouse when idle")
        case .keyboardLight(let light):
            return keyboardLightTitle(light)
        case .keyboardLightMode(let mode):
            return "\(L("Keyboard light")): \(mode.title)"
        case .fan(let fan):
            return fanTitle(fan)
        case .timer(let timer):
            return timerTitle(timer)
        case .switchExtension(let feature, let isOn):
            return L("Extension %@: %@", feature.title, isOn ? L("On") : L("Off"))
        case .extensionSet(let features):
            return L("Extensions on: %@", features.map(\.title).sorted().joined(separator: ", "))
        case .appearance:
            return L("Notch and menu bar")
        case .wifi(let isOn):
            return isOn ? L("Wi-Fi on") : L("Wi-Fi off")
        case .bluetooth(let isOn):
            return isOn ? L("Bluetooth on") : L("Bluetooth off")
        case .lowPowerMode(let isOn):
            return isOn ? L("Low Power Mode on") : L("Low Power Mode off")
        case .mirrorDisplays(let isOn):
            return isOn ? L("Mirror displays") : L("Stop mirroring")
        case .mainDisplay(_, let name):
            return name.isEmpty ? L("Main display") : L("Main display: %@", name)
        case .audioOutput(_, let name):
            return name.isEmpty ? L("Sound output") : L("Sound output: %@", name)
        case .audioInput(_, let name):
            return name.isEmpty ? L("Sound input") : L("Sound input: %@", name)
        case .runScripts(let lines):
            let count = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
            return count == 1 ? L("Run 1 script") : L("Run %@ scripts", "\(count)")
        case .displayBrightness(let percent):
            return L("Display brightness %@%%", "\(percent)")
        case .volume(let percent):
            return L("Volume %@%%", "\(percent)")
        case .runShortcut(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? L("Run a shortcut") : L("Run shortcut “%@”", trimmed)
        }
    }

    static func triggerKindTitle(_ kind: ProfileTrigger.Kind) -> String {
        switch kind {
        case .pluggedIn: L("Charger plugged in")
        case .onBattery: L("On battery")
        case .batteryBelow: L("Battery level below")
        case .batteryAbove: L("Battery level above")
        case .appOpen: L("App is open")
        case .schedule: L("Schedule")
        case .externalDisplayConnected: L("External display connected")
        case .externalDisplayDisconnected: L("No external display")
        case .idleAtLeast: L("Idle for a while")
        case .always: L("Always")
        }
    }

    static func actionTitle(_ action: ProfileAction) -> String {
        switch action {
        case .keepAwake, .keepAwakeUntil, .keepAwakeWhileApp: L("Keep awake")
        case .keepAwakeMovesMouse: L("Move the mouse when idle")
        case .keyboardLight, .keyboardLightMode: L("Keyboard light")
        case .fan: L("Fans")
        case .timer: L("Timers")
        case .switchExtension(let feature, _): feature.title
        case .extensionSet: L("Extensions that are on")
        case .appearance: L("Notch and menu bar")
        case .wifi: L("Wi-Fi")
        case .bluetooth: L("Bluetooth")
        case .lowPowerMode: L("Low Power Mode")
        case .mirrorDisplays: L("Displays")
        case .mainDisplay: L("Main display")
        case .audioOutput: L("Sound output")
        case .audioInput: L("Sound input")
        case .runScripts: L("Run scripts")
        case .volume: L("Volume")
        case .displayBrightness: L("Display brightness")
        case .runShortcut: L("Run a shortcut")
        }
    }

    /// What the action row says on its left: keep awake's ways say the whole choice, the others name
    /// the setting and leave its value to the control beside it.
    static func rowTitle(_ action: ProfileAction) -> String {
        switch action {
        case .keepAwake, .keepAwakeUntil, .keepAwakeWhileApp, .keyboardLightMode, .wifi, .bluetooth, .lowPowerMode, .mirrorDisplays, .mainDisplay, .audioOutput, .audioInput:
            Self.action(action)
        default: actionTitle(action)
        }
    }

    static func fanTitle(_ fan: ProfileFan) -> String {
        switch fan {
        case .automatic: L("Fans automatic")
        case .manual(let percent): L("Fans %@%%", "\(percent)")
        }
    }

    static func timerTitle(_ timer: ProfileTimer) -> String {
        switch timer {
        case .startFocus: L("Start Focus")
        case .stopFocus: L("Stop Focus")
        }
    }

    static func keepAwakeTitle(_ choice: ProfileKeepAwake) -> String {
        switch choice {
        case .off: L("Keep awake off")
        case .untilTurnedOff: L("Keep awake until turned off")
        case .whilePluggedIn: L("Keep awake while plugged in")
        case .oneHour: L("Keep awake for 1 hour")
        case .fourHours: L("Keep awake for 4 hours")
        }
    }

    static func keyboardLightTitle(_ light: ProfileKeyboardLight) -> String {
        switch light {
        case .off: L("Keyboard light off")
        case .on(let percent): L("Keyboard light %@%%", "\(percent)")
        }
    }

    static func days(_ weekdays: Set<ProfileWeekday>) -> String {
        if weekdays.count == ProfileWeekday.allCases.count { return L("Every day") }
        guard !weekdays.isEmpty else { return L("No days") }
        let names = ProfileWeekday.ordered(for: .current).filter { weekdays.contains($0) }.map(weekdaySymbol)
        return names.joined(separator: ", ")
    }

    static func weekdaySymbol(_ weekday: ProfileWeekday) -> String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let index = weekday.rawValue - 1
        return index >= 0 && index < symbols.count ? symbols[index] : ""
    }

    static func weekdayName(_ weekday: ProfileWeekday) -> String {
        let symbols = Calendar.current.weekdaySymbols
        let index = weekday.rawValue - 1
        return index >= 0 && index < symbols.count ? symbols[index] : ""
    }

    static func clock(_ minute: Int) -> String {
        String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
