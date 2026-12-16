import AppKit
import ApplicationServices
import AVFoundation
import SysbarCore
import SwiftUI

/// The first-run welcome: a greeting, where Sysbar lives, which pages it has, the window features,
/// and the optional permissions. Each choice applies at once, so the top of the screen shows it while the window is open.
struct WelcomeView: View {
    static let size = CGSize(width: 600, height: 440)

    @ObservedObject var preferences: Preferences
    @ObservedObject var helper: HelperConnection
    @ObservedObject var keepAwake: KeepAwakeController
    let finish: () -> Void

    @State private var step = WelcomeStep.hello
    @State private var forward = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?
    @State private var isTrusted = AXIsProcessTrusted()
    @State private var canCapture = WindowPreviews.isAllowed
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    /// The steps whose list has been scrolled to its end, which they need before going on.
    @State private var reachedEnd: Set<WelcomeStep> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page.id(step).transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            Divider().opacity(0.6)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(WelcomeMaterial().ignoresSafeArea())
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // Back from System Settings, where the helper or Accessibility may have been allowed.
            helper.refreshState()
            keepAwake.refreshMouseAccess()
            isTrusted = AXIsProcessTrusted()
            canCapture = WindowPreviews.isAllowed
            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .hello: hello
        case .placement: placement
        case .features: features
        case .finish: finishing
        }
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .push(from: forward ? .trailing : .leading)
    }

    private func go(to target: WelcomeStep) {
        forward = target.rawValue > step.rawValue
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.4)) { step = target }
    }

    private func hasList(_ step: WelcomeStep) -> Bool { step == .features || step == .finish }

    private func listEnd(_ step: WelcomeStep) -> Binding<Bool> {
        Binding(get: { reachedEnd.contains(step) }, set: { if $0 { reachedEnd.insert(step) } })
    }

    private var footer: some View {
        HStack(spacing: 8) {
            WelcomePageDots(count: WelcomeStep.allCases.count, current: step.rawValue)
            Spacer()
            if let previous = step.previous {
                Button(L("Back")) { go(to: previous) }
                    .keyboardShortcut(.cancelAction)
            }
            Button(step.next == nil ? L("Open Sysbar") : L("Continue")) {
                if let next = step.next { go(to: next) } else { finish() }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(hasList(step) && !reachedEnd.contains(step))
            .help(hasList(step) && !reachedEnd.contains(step) ? L("Scroll to the end of the list to go on") : "")
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    // MARK: Pages

    private var hello: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
                .shadow(color: .black.opacity(0.35), radius: 14, y: 8)
                .accessibilityHidden(true)
            Text(L("Welcome to Sysbar"))
                .font(.system(size: 26, weight: .bold))
                .padding(.top, 10)
            Text(L("Your Mac at a glance, right where you look. Light on resources, out of the way until you need it."))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
                .padding(.top, 6)
            if Self.isAfterMove {
                Label(
                    L("Sysbar is now made of extensions. Your settings were set back so you can choose them again; your stashes, clipboard, calls and devices are all still here."),
                    systemImage: "puzzlepiece.extension"
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
                .padding(.top, 14)
            }
            WelcomeCarousel(features: FeatureID.allCases.filter(\.isOfferedHere))
                .padding(.top, 22)
                .padding(.horizontal, -44)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 44)
        .padding(.top, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(alignment: .top) { WelcomeGlow().offset(y: -90) }
    }

    private var placement: some View {
        stepPage(title: L("Where should Sysbar live?"), subtitle: L("You can change this any time in Settings.")) {
            HStack(spacing: 14) {
                PlacementCard(
                    title: Self.hasNotch ? L("Around the notch") : L("Top of screen"),
                    detail: Self.hasNotch
                        ? L("Readings sit either side of the notch. Rest the pointer there to open the panel.")
                        : L("A small capsule in the middle of the menu bar. Rest the pointer on it to open the panel."),
                    isSelected: preferences.sysbarPlacement == .notch
                ) {
                    ScreenPreview(placement: .notch, hasNotch: Self.hasNotch)
                } choose: {
                    preferences.sysbarPlacement = .notch
                }
                PlacementCard(
                    title: L("In the menu bar"),
                    detail: L("A compact item next to the clock. Click it to open the panel."),
                    isSelected: preferences.sysbarPlacement == .menuBar
                ) {
                    ScreenPreview(placement: .menuBar, hasNotch: Self.hasNotch)
                } choose: {
                    preferences.sysbarPlacement = .menuBar
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The lists of the extensions and of the permissions: a fixed height that scrolls, so they stay
    /// clear of the buttons at the bottom however many rows there are.
    private static let listHeight: CGFloat = 208

    /// Whether this welcome follows the move to extensions, which set the settings back.
    static var isAfterMove: Bool { UserDefaults.standard.bool(forKey: "welcomeAfterExtensionsMove") }

    /// Every official extension, each with what it may access and a switch; only System comes on.
    private var features: some View {
        stepPage(
            title: L("Choose your extensions"),
            subtitle: L("Sysbar comes with System only. Turn on what you want; add or remove them later in Settings › Extensions.")
        ) {
            WelcomeList(height: Self.listHeight, reachedEnd: listEnd(.features)) {
                    WelcomeRow(symbol: "gauge.with.dots.needle.33percent", title: L("System"), detail: FeatureID.system.summary) {
                        Text(L("Always on")).font(.callout).foregroundStyle(.secondary)
                    }
                    ForEach(FeatureID.allCases.filter { !$0.isAlwaysOn && $0.isOfferedHere }, id: \.self) { feature in
                        WelcomeDivider()
                        featureRow(feature)
                    }
            }
        }
    }

    private func featureRow(_ feature: FeatureID) -> some View {
                        WelcomeRow(symbol: feature.symbol, title: feature.title, detail: feature.summary) {
                            HStack(spacing: 8) {
                                HStack(spacing: 3) {
                                    ForEach(feature.uses, id: \.self) { use in
                                        AccessBadge(use: use, state: .disclosed, isOn: false)
                                    }
                                }
                                WelcomeSwitch(title: feature.title, isOn: Binding(
                                    get: { preferences.isOn(feature) }, set: { preferences.setOn(feature, $0) }
                                ))
                            }
                        }
    }

    private func askForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    private var finishing: some View {
        stepPage(title: L("A few finishing touches"), subtitle: L("What your extensions need from macOS, and a few options.")) {
            VStack(spacing: 12) {
                WelcomeList(height: Self.listHeight, reachedEnd: listEnd(.finish)) {
                    WelcomeRow(symbol: "power", title: L("Open at login"), detail: launchError ?? L("Start Sysbar with your Mac")) {
                        WelcomeSwitch(title: L("Open at login"), isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    }
                    shortcutRows
                    ForEach(neededAccess, id: \.access) { need in
                        WelcomeDivider()
                        WelcomeRow(
                            symbol: need.access.symbol, title: need.access.title,
                            detail: need.features.map(\.title).joined(separator: ", ")
                        ) { accessControl(need.access) }
                    }
                    if helper.isNeeded, helper.state != .unavailable, preferences.showsFanButton || preferences.showsKeepAwakeButton {
                        WelcomeDivider()
                        WelcomeRow(symbol: "fan", title: L("Fans and keeping awake"), detail: helperDetail) { helperControl }
                    }
                    if preferences.showsKeepAwakeButton {
                        WelcomeDivider()
                        WelcomeRow(symbol: "cursorarrow.motionlines", title: L("Keep awake with the mouse"), detail: L("Needs Accessibility access")) {
                            WelcomeSwitch(title: L("Keep awake with the mouse"), isOn: $keepAwake.movesMouse)
                        }
                    }
                }
                Label(L("Readings stay on this Mac."), systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    /// The keys of the extensions chosen, to set now: the Command Bar's, the Switcher's, the
    /// clipboard history's, and the keys Arrange is held with.
    @ViewBuilder
    private var shortcutRows: some View {
        if preferences.commandBarEnabled {
            WelcomeDivider()
            WelcomeRow(
                symbol: "command", title: L("Command Bar shortcut"),
                detail: L("With ⌘Space it takes Spotlight's shortcut, and gives it back when turned off.")
            ) {
                ShortcutRecorder(shortcut: $preferences.commandBarShortcut, needsModifier: true)
                    .controlSize(.small)
                    .environment(\.settingsRowTitle, L("Command Bar shortcut"))
            }
        }
        if preferences.switcherEnabled {
            WelcomeDivider()
            WelcomeRow(symbol: "rectangle.stack", title: L("Open the Switcher"), detail: L("Switcher")) {
                ShortcutRecorder(shortcut: $preferences.switcherShortcut, needsModifier: true)
                    .controlSize(.small)
                    .environment(\.settingsRowTitle, L("Open the Switcher"))
            }
        }
        if preferences.clipboardHistoryEnabled {
            WelcomeDivider()
            WelcomeRow(symbol: "doc.on.clipboard", title: L("Show Clipboard History"), detail: L("Clipboard")) {
                ShortcutRecorder(
                    shortcut: Binding(get: { preferences.clipboardShortcut }, set: { preferences.clipboardShortcut = $0 }),
                    needsModifier: true
                )
                .controlSize(.small)
                .environment(\.settingsRowTitle, L("Show Clipboard History"))
            }
        }
        if preferences.arrangeEnabled {
            WelcomeDivider()
            WelcomeRow(
                symbol: "rectangle.split.2x1", title: L("Arrange keys"),
                detail: L("%@ with ← puts a window on the left half", preferences.arrangeModifiers.display)
            ) {
                ModifierRecorder(modifiers: $preferences.arrangeModifiers)
                    .controlSize(.small)
                    .environment(\.settingsRowTitle, L("Arrange keys"))
            }
        }
    }

    /// The permissions macOS asks for, for the extensions chosen: each with the extensions that use it.
    private var neededAccess: [(access: FeatureAccess, features: [FeatureID])] {
        [FeatureAccess.accessibility, .screenRecording, .microphone, .systemAudio].compactMap { access in
            let users = FeatureID.allCases.filter { preferences.isOn($0) && $0.uses.contains { $0.access == access } }
            return users.isEmpty ? nil : (access, users)
        }
    }

    @ViewBuilder
    private func accessControl(_ access: FeatureAccess) -> some View {
        let allowed: Bool = switch access {
        case .accessibility: isTrusted
        case .screenRecording: canCapture
        case .microphone: microphone == .authorized
        default: false
        }
        if allowed {
            Label(L("On"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(.green)
        } else {
            switch access {
            case .accessibility:
                Button(L("Allow…"), action: askForAccessibility).controlSize(.small)
            case .screenRecording:
                Button(L("Allow…")) {
                    WindowPreviews.askForAccess()
                    canCapture = WindowPreviews.isAllowed
                }
                .controlSize(.small)
            case .microphone:
                Button(L("Allow…")) {
                    if microphone == .notDetermined {
                        Task {
                            _ = await DictationRecorder.requestAccess()
                            microphone = AVCaptureDevice.authorizationStatus(for: .audio)
                        }
                    } else {
                        Self.openPrivacy("Privacy_Microphone")
                    }
                }
                .controlSize(.small)
            default:
                // System audio has no question to ask ahead: macOS asks at the first recording, and its
                // switch is in System Settings.
                Button(L("Open Settings…")) { Self.openPrivacy("Privacy_AudioCapture") }.controlSize(.small)
            }
        }
    }

    private static func openPrivacy(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }

    private var helperDetail: String {
        helper.state == .needsApproval
            ? L("Allow it in System Settings → Login Items.")
            : L("Installs a small helper. macOS asks once.")
    }

    @ViewBuilder
    private var helperControl: some View {
        switch helper.state {
        case .ready:
            Label(L("On"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(.green)
        case .needsApproval:
            Button(L("Open System Settings")) { helper.openApprovalSettings() }.controlSize(.small)
        case .notInstalled, .unavailable:
            Button(L("Allow…")) { helper.install() }.controlSize(.small)
        }
    }

    private func stepPage<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            if let number = step.number {
                Text(L("Step %1$@ of %2$@", "\(number)", "\(WelcomeStep.choiceCount)"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            Text(title)
                .font(.title2.weight(.bold))
                .padding(.top, 4)
            Text(subtitle)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            content()
                .padding(.top, 20)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 44)
        .padding(.top, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.set(enabled)
            launchError = nil
        } catch {
            launchError = L("Could not change the setting: %@", error.localizedDescription)
        }
        launchAtLogin = LaunchAtLogin.isEnabled
    }

    private static var hasNotch: Bool { NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } }
}

// MARK: - Parts

/// The window's material: the desktop shows through, as in System Settings.
private struct WelcomeMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A soft light behind the app icon, in the colours of its bars.
private struct WelcomeGlow: View {
    var body: some View {
        Ellipse()
            .fill(RadialGradient(
                colors: [Color.green.opacity(0.16), Color.yellow.opacity(0.08), .clear],
                center: .center, startRadius: 0, endRadius: 210
            ))
            .frame(width: 440, height: 280)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct WelcomePageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Color.primary : Color.primary.opacity(0.2))
                    .frame(width: index == current ? 18 : 6, height: 6)
            }
        }
        .animation(.smooth(duration: 0.3), value: current)
        .accessibilityElement()
        .accessibilityLabel(L("Page %1$@ of %2$@", "\(current + 1)", "\(count)"))
    }
}

/// A rounded, faintly filled surface for the welcome's cards and lists.
/// A list of rows at a fixed height that scrolls, with a note at its foot until it has been scrolled
/// to its end, which `reachedEnd` then says; a list that fits says so at once.
private struct WelcomeList<Content: View>: View {
    let height: CGFloat
    @Binding var reachedEnd: Bool
    @ViewBuilder let content: Content

    private static var space: String { "welcomeList" }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                content
                Color.clear.frame(height: 1).background(GeometryReader { geometry in
                    Color.clear.preference(key: WelcomeListEndKey.self, value: geometry.frame(in: .named(Self.space)).maxY)
                })
            }
        }
        .coordinateSpace(name: Self.space)
        .onPreferenceChange(WelcomeListEndKey.self) { end in
            if end <= height + 2, !reachedEnd { reachedEnd = true }
        }
        .scrollIndicators(.visible)
        .frame(height: height)
        .overlay(alignment: .bottom) {
            if !reachedEnd {
                Label(L("Scroll to see the rest"), systemImage: "chevron.down")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: reachedEnd)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .modifier(WelcomeSurface())
    }
}

private struct WelcomeListEndKey: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct WelcomeSurface: ViewModifier {
    var isSelected = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(shape.fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1))
    }
}

/// Every extension as a card, drifting slowly sideways and starting over, with the edges faded; with
/// Reduce Motion on, the same cards in a row that is scrolled by hand.
private struct WelcomeCarousel: View {
    let features: [FeatureID]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var paused = false
    @State private var pausedAt: Date?
    @State private var shift: TimeInterval = 0

    private static let cardWidth: CGFloat = 170
    private static let cardHeight: CGFloat = 108
    private static let spacing: CGFloat = 10
    /// Points per second.
    private static let speed: CGFloat = 24

    var body: some View {
        Group {
            if reduceMotion {
                ScrollView(.horizontal) { row(features).padding(.horizontal, 44) }
                    .scrollIndicators(.hidden)
            } else {
                TimelineView(.animation(paused: paused)) { context in
                    let cycle = CGFloat(features.count) * (Self.cardWidth + Self.spacing)
                    let elapsed = (pausedAt ?? context.date).timeIntervalSinceReferenceDate - shift
                    let offset = (CGFloat(elapsed) * Self.speed).truncatingRemainder(dividingBy: cycle)
                    row(features + features)
                        .offset(x: -offset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onHover(perform: hover)
            }
        }
        .frame(height: Self.cardHeight)
        .clipped()
        .mask(
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                startPoint: .leading, endPoint: .trailing
            )
        )
        .accessibilityElement(children: .contain)
    }

    /// Resting the pointer on it stops it, so a card can be read; it goes on from where it stopped.
    private func hover(_ inside: Bool) {
        if inside {
            pausedAt = Date()
            paused = true
        } else if let pausedAt {
            shift += Date().timeIntervalSince(pausedAt)
            self.pausedAt = nil
            paused = false
        }
    }

    private func row(_ items: [FeatureID]) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, feature in
                WelcomeHighlight(symbol: feature.symbol, title: feature.title, detail: feature.summary)
                    .frame(width: Self.cardWidth, height: Self.cardHeight)
            }
        }
    }
}

private struct WelcomeHighlight: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
                .frame(height: 22)
                .padding(.bottom, 4)
            Text(title).font(.callout.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .modifier(WelcomeSurface())
    }
}

/// One way for Sysbar to show itself: a picture of the screen's top, a title and a line about it.
private struct PlacementCard<Preview: View>: View {
    let title: String
    let detail: String
    let isSelected: Bool
    @ViewBuilder let preview: () -> Preview
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 0) {
                preview()
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.callout.weight(.semibold))
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.6))
                }
                .padding(.top, 10)
                .padding(.bottom, 4)
            }
            .multilineTextAlignment(.leading)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .modifier(WelcomeSurface(isSelected: isSelected))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The top of a screen with Sysbar in a place: around the notch, or as an item in the menu bar with
/// its panel open below it.
private struct ScreenPreview: View {
    let placement: SysbarPlacement
    let hasNotch: Bool

    private static let menuBarHeight: CGFloat = 16

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [Color(red: 0.29, green: 0.36, blue: 0.58), Color(red: 0.16, green: 0.18, blue: 0.30), Color(red: 0.45, green: 0.25, blue: 0.38)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            menuBar
            if placement == .notch { island } else { menuBarPanel }
        }
        .frame(height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .environment(\.colorScheme, .dark)
        .accessibilityHidden(true)
    }

    private var menuBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "apple.logo").font(.system(size: 8))
            Text(verbatim: "Finder").fontWeight(.bold)
            Text(verbatim: "File")
            Spacer()
            if placement == .menuBar {
                LevelBars(height: 8)
                Text(verbatim: "32%")
            }
            Text(verbatim: "10:41")
        }
        .font(.system(size: 8))
        .foregroundStyle(.white.opacity(0.88))
        .padding(.horizontal, 8)
        .frame(height: Self.menuBarHeight)
        .background(.black.opacity(0.35))
        .overlay {
            if hasNotch, placement == .menuBar { notchShape.fill(.black).frame(width: 46, height: Self.menuBarHeight) }
        }
    }

    private var notchShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: 7, bottomTrailingRadius: 7, style: .continuous)
    }

    private var island: some View {
        VStack(spacing: 6) {
            HStack {
                LevelBars(height: 8)
                Spacer()
                Text(verbatim: "48°").font(.system(size: 8, weight: .semibold)).foregroundStyle(.green)
            }
            .padding(.horizontal, 9)
            .frame(width: 124, height: Self.menuBarHeight)
            .background(notchShape.fill(.black))
            Image(systemName: "cursorarrow")
                .font(.system(size: 11))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 1)
                .offset(x: 6)
        }
    }

    private var menuBarPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach([0.6, 1, 0.8, 0.45], id: \.self) { share in
                Capsule().fill(.white.opacity(0.16)).frame(width: 74 * share, height: 4)
            }
        }
        .padding(8)
        .frame(width: 92, height: 60, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color(white: 0.12).opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, Self.menuBarHeight + 3)
        .padding(.trailing, 22)
    }
}

/// The app's three level bars, as Sysbar shows them in the menu bar.
private struct LevelBars: View {
    let height: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            bar(0.5, .green)
            bar(0.9, .yellow)
            bar(0.65, .red)
        }
        .frame(height: height, alignment: .bottom)
    }

    private func bar(_ share: CGFloat, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 2.5, height: height * share)
    }
}

/// A hairline between the rows of a list, starting after the rows' symbols, as in System Settings.
private struct WelcomeDivider: View {
    var body: some View {
        Divider().padding(.leading, 50)
    }
}

private struct WelcomeRow<Trailing: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

private struct WelcomeSwitch: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
    }
}
