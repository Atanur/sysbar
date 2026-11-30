import AppKit
import ApplicationServices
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
        }
    }

    @ViewBuilder
    private var page: some View {
        switch step {
        case .hello: hello
        case .placement: placement
        case .features: features
        case .windows: windows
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
            HStack(spacing: 10) {
                WelcomeHighlight(symbol: "cpu", title: L("System"), detail: L("Load, memory, heat and fans"))
                WelcomeHighlight(symbol: "tray.and.arrow.down", title: L("Stash & Clipboard"), detail: L("Files kept close, recent copies"))
                WelcomeHighlight(symbol: "timer", title: L("Timers"), detail: L("Focus rounds and countdowns"))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 26)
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

    private var features: some View {
        stepPage(title: L("Pick what you want to see"), subtitle: L("Each one is a page in the panel. You can turn them on or off later.")) {
            VStack(spacing: 0) {
                WelcomeRow(symbol: "cpu", title: L("System"), detail: L("CPU, memory, disk, network, heat and fans")) {
                    Text(L("Always on")).font(.callout).foregroundStyle(.secondary)
                }
                WelcomeDivider()
                WelcomeRow(symbol: "tray.and.arrow.down", title: L("Stash"), detail: L("A place to keep files close at hand")) {
                    WelcomeSwitch(title: L("Stash"), isOn: $preferences.shelfEnabled)
                }
                WelcomeDivider()
                WelcomeRow(symbol: "doc.on.clipboard", title: L("Clipboard"), detail: L("The last things you copied, one click away")) {
                    WelcomeSwitch(title: L("Clipboard"), isOn: $preferences.clipboardHistoryEnabled)
                }
                WelcomeDivider()
                WelcomeRow(symbol: "timer", title: L("Timers"), detail: L("Focus rounds and countdowns")) {
                    WelcomeSwitch(title: L("Timers"), isOn: $preferences.timerEnabled)
                }
            }
            .modifier(WelcomeSurface())
        }
    }

    /// The Switcher and Arrange, with the keys Arrange is held with, and the permission both need.
    private var windows: some View {
        stepPage(title: L("Switch and arrange windows"), subtitle: L("Both work from the keyboard. You can change them later in Settings.")) {
            VStack(spacing: 0) {
                WelcomeRow(symbol: "rectangle.stack", title: L("Switcher"), detail: L("Every window under the notch, with ⌘⇥")) {
                    WelcomeSwitch(title: L("Switcher"), isOn: $preferences.switcherEnabled)
                }
                WelcomeDivider()
                WelcomeRow(symbol: "rectangle.split.2x1", title: L("Arrange"), detail: L("Halves, thirds and corners of the screen")) {
                    WelcomeSwitch(title: L("Arrange"), isOn: $preferences.arrangeEnabled)
                }
                if preferences.arrangeEnabled {
                    WelcomeDivider()
                    WelcomeRow(
                        symbol: "command", title: L("Arrange keys"),
                        detail: L("%@ with ← puts a window on the left half", preferences.arrangeModifiers.display)
                    ) {
                        ModifierRecorder(modifiers: $preferences.arrangeModifiers)
                            .controlSize(.small)
                            .environment(\.settingsRowTitle, L("Arrange keys"))
                    }
                }
                if preferences.switcherEnabled || preferences.arrangeEnabled {
                    WelcomeDivider()
                    WelcomeRow(symbol: "lock", title: L("Accessibility"), detail: L("Lets Sysbar see other apps' windows and move them.")) {
                        if isTrusted {
                            Label(L("On"), systemImage: "checkmark").font(.callout.weight(.medium)).foregroundStyle(.green)
                        } else {
                            Button(L("Allow…"), action: askForAccessibility).controlSize(.small)
                        }
                    }
                }
            }
            .modifier(WelcomeSurface())
        }
    }

    private func askForAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        isTrusted = AXIsProcessTrustedWithOptions(options)
    }

    private var finishing: some View {
        stepPage(title: L("A few finishing touches"), subtitle: L("All optional. Sysbar works without them.")) {
            VStack(spacing: 12) {
                VStack(spacing: 0) {
                    WelcomeRow(symbol: "power", title: L("Open at login"), detail: launchError ?? L("Start Sysbar with your Mac")) {
                        WelcomeSwitch(title: L("Open at login"), isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
                    }
                    if helper.isNeeded, helper.state != .unavailable {
                        WelcomeDivider()
                        WelcomeRow(symbol: "fan", title: L("Fans and keeping awake"), detail: helperDetail) { helperControl }
                    }
                    WelcomeDivider()
                    WelcomeRow(symbol: "cursorarrow.motionlines", title: L("Keep awake with the mouse"), detail: L("Needs Accessibility access")) {
                        WelcomeSwitch(title: L("Keep awake with the mouse"), isOn: $keepAwake.movesMouse)
                    }
                }
                .modifier(WelcomeSurface())
                Label(L("Readings stay on this Mac."), systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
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
private struct WelcomeSurface: ViewModifier {
    var isSelected = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content
            .background(shape.fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.045)))
            .overlay(shape.strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 2 : 1))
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
