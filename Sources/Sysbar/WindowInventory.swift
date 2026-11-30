import AppKit
import ApplicationServices
import SysbarCore

/// An app the switcher offers, as ⌘Tab would: one that shows in the Dock.
struct SwitcherApp: Sendable {
    let pid: pid_t
    let name: String
    let isHidden: Bool
}

/// What one look at the windows found: the rows, and the element behind each window row so it can
/// be focused, closed or minimized.
struct WindowList: @unchecked Sendable {
    var items: [SwitcherItem] = []
    var elements: [CGWindowID: AXUIElement] = [:]
}

/// Finds every window of the apps ⌘Tab offers, on every Space. The window server lists them all but
/// without titles (those need Screen Recording); accessibility gives titles, but an app lists only its
/// windows on the current Space, minimized ones and those of a hidden app. Windows on other Spaces are
/// found by trying element numbers one after another, in the background, and kept once found.
/// Everything here runs on its own queue, so an app that is slow to answer never holds up the switcher.
final class WindowInventory: @unchecked Sendable {
    /// The smallest window worth a row: smaller ones are toolbars, drop zones and helpers.
    private static let minimumSide: CGFloat = 40
    /// How long one search for other Spaces' windows may take, shared between the apps it looks in,
    /// and the least any app gets.
    private static let searchBudget: Duration = .milliseconds(200)
    private static let searchSlice: Duration = .milliseconds(25)
    /// Element numbers are tried up to this, then from 0 again.
    private static let searchLimit: UInt64 = 20_000
    /// How long an app may take to answer one question before it is skipped.
    private static let answerTimeout: Float = 0.2

    private let queue = DispatchQueue(label: "com.atanur.sysbar.windows", qos: .userInteractive)
    /// Windows from other Spaces found earlier, by number; numbers that a whole search did not find.
    private var found: [CGWindowID: AXUIElement] = [:]
    private var notWindows: Set<CGWindowID> = []
    /// Where each app's search goes on from, and how many times it has gone round, so a search
    /// that runs out of time carries on next time instead of trying the same numbers again.
    private var cursors: [pid_t: (next: UInt64, rounds: Int)] = [:]
    /// The round each missing window was first looked for in: one not found in a whole round is not a window.
    private var missingSince: [CGWindowID: Int] = [:]

    init() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.answerTimeout)
    }

    /// Looks at the windows of `apps` (in the order to offer apps without windows) and calls `update`
    /// on the main thread with what it found; again if a search then finds windows on other Spaces.
    func scan(_ apps: [SwitcherApp], update: @escaping @MainActor (WindowList) -> Void) {
        queue.async { [self] in
            let trusted = AXIsProcessTrusted()
            let servers = Self.serverWindows(of: Set(apps.map(\.pid)))
            var known = trusted ? listedWindows(apps) : [:]
            deliver(list(apps, servers: servers, known: known), to: update)
            guard trusted, WindowServer.canFindElements else { return }
            let missing = servers.filter { known[$0.number] == nil && !notWindows.contains($0.number) }
            guard !missing.isEmpty else { return }
            let more = search(missing)
            guard !more.isEmpty else { return }
            more.forEach { known[$0.key] = $0.value }
            deliver(list(apps, servers: servers, known: known), to: update)
        }
    }

    private func deliver(_ list: WindowList, to update: @escaping @MainActor (WindowList) -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { update(list) } }
    }

    // MARK: The window server

    /// A window the window server has for one of the apps, front to back on the current Space first.
    private struct ServerWindow {
        let number: CGWindowID
        let pid: pid_t
        let isOnScreen: Bool
    }

    private static func serverWindows(of pids: Set<pid_t>) -> [ServerWindow] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return info.compactMap { window in
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let number = window[kCGWindowNumber as String] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let bounds = (window[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  bounds.width >= minimumSide, bounds.height >= minimumSide
            else { return nil }
            return ServerWindow(number: number, pid: pid, isOnScreen: window[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
    }

    // MARK: Accessibility

    /// The windows each app lists itself, and those found earlier on other Spaces that are still there.
    private func listedWindows(_ apps: [SwitcherApp]) -> [CGWindowID: AXUIElement] {
        var windows: [CGWindowID: AXUIElement] = [:]
        for app in apps {
            let element = AXUIElementCreateApplication(app.pid)
            for window in Self.elements(element, kAXWindowsAttribute) where Self.isWindow(window) {
                if let number = WindowServer.windowNumber(of: window) { windows[number] = window }
            }
        }
        for (number, window) in found where windows[number] == nil {
            if WindowServer.windowNumber(of: window) == number { windows[number] = window } else { found[number] = nil }
        }
        return windows
    }

    /// Tries element numbers in each app with missing windows, each app for its share of the time,
    /// carrying on from where the last search stopped. A window not found in a whole round of numbers
    /// is remembered as not one to switch to.
    private func search(_ missing: [ServerWindow]) -> [CGWindowID: AXUIElement] {
        let groups = Dictionary(grouping: missing, by: \.pid)
        let slice = max(Self.searchBudget / groups.count, Self.searchSlice)
        var result: [CGWindowID: AXUIElement] = [:]
        for (pid, windows) in groups {
            var cursor = cursors[pid] ?? (0, 0)
            windows.forEach { if missingSince[$0.number] == nil { missingSince[$0.number] = cursor.rounds } }
            var wanted = Set(windows.map(\.number))
            let deadline = ContinuousClock.now + slice
            while !wanted.isEmpty, ContinuousClock.now < deadline {
                if let element = WindowServer.element(pid: pid, id: cursor.next), Self.role(of: element) == kAXWindowRole,
                   let number = WindowServer.windowNumber(of: element), wanted.contains(number) {
                    wanted.remove(number)
                    missingSince[number] = nil
                    if Self.isWindow(element) {
                        result[number] = element
                        found[number] = element
                    } else {
                        notWindows.insert(number)
                    }
                }
                cursor.next += 1
                if cursor.next >= Self.searchLimit { cursor = (0, cursor.rounds + 1) }
            }
            cursors[pid] = cursor
            for number in wanted where cursor.rounds > (missingSince[number] ?? cursor.rounds) {
                notWindows.insert(number)
                missingSince[number] = nil
            }
        }
        return result
    }

    /// A window to switch to: a standard window, or a dialog or other window with a title. Floating
    /// panels, sheets and the system's own dialogs are not.
    private static func isWindow(_ element: AXUIElement) -> Bool {
        guard role(of: element) == kAXWindowRole else { return false }
        switch string(element, kAXSubroleAttribute) {
        case kAXStandardWindowSubrole: return true
        case kAXFloatingWindowSubrole, kAXSystemDialogSubrole, "AXSystemFloatingWindow": return false
        default: return !(string(element, kAXTitleAttribute) ?? "").isEmpty
        }
    }

    // MARK: Rows

    private func list(_ apps: [SwitcherApp], servers: [ServerWindow], known: [CGWindowID: AXUIElement]) -> WindowList {
        let byPID = Dictionary(apps.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var result = WindowList()
        for window in servers {
            guard let element = known[window.number], let app = byPID[window.pid] else { continue }
            let minimized = Self.bool(element, kAXMinimizedAttribute)
            result.items.append(SwitcherItem(
                window: window.number, pid: app.pid, appName: app.name,
                title: Self.string(element, kAXTitleAttribute) ?? "",
                isMinimized: minimized, isHidden: app.isHidden,
                isElsewhere: !window.isOnScreen && !minimized && !app.isHidden
            ))
            result.elements[window.number] = element
        }
        let withWindows = Set(result.items.map(\.pid))
        result.items += apps.filter { !withWindows.contains($0.pid) }.map {
            SwitcherItem(window: nil, pid: $0.pid, appName: $0.name, title: "", isHidden: $0.isHidden)
        }
        return result
    }

    // MARK: Reading attributes

    private static func role(of element: AXUIElement) -> String? { string(element, kAXRoleAttribute) }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }

    private static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return [] }
        return (value as? [AXUIElement]) ?? []
    }
}
