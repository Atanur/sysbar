import AppKit
import Combine
import os
import SysbarCore

private let log = Logger(subsystem: "com.atanur.sysbar", category: "agent-usage")

/// What the coding tools on this Mac say about their limits and use, read now and then and kept for the
/// panel and the island. Claude Code, Gemini (Antigravity) and Copilot (through `gh`) are asked through
/// their own commands and OpenCode's use through `opencode stats`, so Sysbar never sees their sign-ins;
/// Codex is read from the end of its newest session file. Only when the user turns it on is the one key
/// that is read, OpenCode's Go key, which goes to opencode.ai alone.
@MainActor
final class AgentUsageController: ObservableObject {
    /// The commands Sysbar runs to ask the tools, by the name they are typed as.
    enum Command: String, Equatable {
        case claude, agy, gh, opencode
    }

    /// Why a tool shows less than it could, and what to do about it.
    enum Note: Equatable {
        /// The tool's folder is there but its command is not where Sysbar can run it.
        case commandNotFound(Command)
        case couldNotRead(Command)
        /// It answered without limits: an API key has none.
        case noLimits
        /// `gh` is not signed in to GitHub.
        case signedOutOfGitHub
        case noCopilot
        /// The Go switch is on but OpenCode has no Go key saved.
        case noGoKey
        case goKeyRefused
        case goKeyNotCovered
        case goLimitsUnavailable
    }

    struct Tool: Equatable, Identifiable {
        let agent: AgentID
        var windows: [LimitWindow] = []
        /// Lines that are not limits: what was used over a period, or what a plan has no limit on.
        var figures: [UsageFigure] = []
        var note: Note?
        var id: AgentID { agent }
    }

    /// What one read of a tool gave.
    private struct Reading {
        var windows: [LimitWindow] = []
        var figures: [UsageFigure] = []
        var note: Note?

        var gave: Bool { !windows.isEmpty || !figures.isEmpty }
    }

    /// The tools found on this Mac, whether or not they are shown.
    @Published private(set) var tools: [Tool] = []
    @Published private(set) var isReading = false
    /// When a read last gave something.
    @Published private(set) var lastRead: Date?
    var onChange: (() -> Void)?

    private unowned let preferences: Preferences
    private var loop: Task<Void, Never>?
    private var failures = 0
    private var lastAttempt: Date?
    private var applied: (enabled: Bool, refresh: AgentRefresh, hidden: Set<AgentID>, goLimits: Bool)?
    private var asleep = false
    private var observers: [NSObjectProtocol] = []
    private var commands: [String: URL] = [:]
    /// Made when the Go limits are first read, and kept: it holds nothing between reads.
    private var goSession: URLSession?

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    /// A controller that holds the tools given and reads nothing, to draw the views from sample numbers.
    init(preferences: Preferences, preview tools: [Tool], lastRead: Date?) {
        self.preferences = preferences
        self.tools = tools
        self.lastRead = lastRead
    }

    private var settings: AgentUsageSettings { preferences.agentUsage }

    // MARK: Following the settings

    /// Starts or stops reading to match the settings; called whenever they change.
    func sync() {
        let now = (
            enabled: preferences.agentUsageEnabled, refresh: settings.refresh, hidden: settings.hidden,
            goLimits: settings.readsOpenCodeGoLimits
        )
        if let applied, applied == now { return }
        let wasShown = applied?.hidden ?? []
        let goChanged = applied.map { $0.goLimits != now.goLimits } ?? false
        let hadLoop = loop != nil
        applied = now
        guard preferences.agentUsageEnabled else {
            // Off already: nothing to undo, and nothing to tell the island again.
            if loop != nil || !tools.isEmpty || lastRead != nil { stop() }
            return
        }
        watchSleep()
        // A tool brought back has nothing read yet; so does turning the extension on, and turning the
        // Go limits on or off changes what OpenCode's card shows.
        let newlyShown = !wasShown.subtracting(settings.hidden).isEmpty
        restart(after: hadLoop && !newlyShown && !goChanged ? Self.delayBeforeNextRead(settings.refresh, failures: failures, since: lastAttempt) : 1)
    }

    func stop() {
        loop?.cancel()
        loop = nil
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        applied = nil
        if !preferences.agentUsageEnabled {
            tools = []
            lastRead = nil
            failures = 0
            onChange?()
        }
    }

    /// The panel is about to open: read again if what there is is not fresh.
    func panelWillOpen() {
        guard preferences.agentUsageEnabled, !isReading,
              AgentRefreshPlan.opensWarrantRead(lastRead: lastRead, lastAttempt: lastAttempt, now: Date()) else { return }
        Task { await read() }
    }

    /// The refresh button: always reads, unless one is going on.
    func refresh() {
        guard !isReading else { return }
        Task { await read() }
    }

    // MARK: The clock

    /// How long to wait before the next read by the clock: what is left of the interval since the last try.
    private static func delayBeforeNextRead(_ refresh: AgentRefresh, failures: Int, since last: Date?) -> TimeInterval {
        guard let interval = AgentRefreshPlan.delay(after: refresh, failures: failures), let last else { return 1 }
        return max(interval - Date().timeIntervalSince(last), 1)
    }

    private func restart(after delay: TimeInterval) {
        loop?.cancel()
        loop = Task { [weak self] in
            var wait = delay
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(wait))
                guard let self, !Task.isCancelled else { return }
                if !self.asleep { await self.read() }
                // Only opening the panel reads, after this first time.
                guard let next = AgentRefreshPlan.delay(after: self.settings.refresh, failures: self.failures) else { return }
                wait = self.asleep ? 60 : next
            }
        }
    }

    /// Nothing is read while the Mac or its screens sleep; on waking, a read follows once the network is back.
    private func watchSleep() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = true }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.wake() }
            })
        }
    }

    private func wake() {
        asleep = false
        guard preferences.agentUsageEnabled, settings.refresh != .onOpen else { return }
        let stale = lastRead.map { Date().timeIntervalSince($0) > (settings.refresh.seconds ?? 0) } ?? true
        if stale { restart(after: 10) }
    }

    // MARK: Reading

    private func read() async {
        guard !isReading else { return }
        isReading = true
        lastAttempt = Date()
        defer { isReading = false }
        let settings = settings
        var next = Self.detect().map { agent in tools.first { $0.agent == agent } ?? Tool(agent: agent) }
        var tried = 0
        var gave = 0
        // One tool after another, never two of their commands at once, and one failing does not stop the rest.
        for index in next.indices {
            let agent = next[index].agent
            guard settings.shows(agent) else { continue }
            tried += 1
            let reading = await readLimits(of: agent, settings: settings)
            next[index].windows = reading.windows
            next[index].figures = reading.figures
            next[index].note = reading.note
            if reading.gave { gave += 1 }
            tools = next
        }
        // A Copilot nobody uses is not worth a card: gh is on the Mac, but the account has no Copilot, or
        // gh is not signed in, and the tool's own folder is not there.
        let copilotFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(AgentID.copilot.homeFolder).path
        if !FileManager.default.fileExists(atPath: copilotFolder) {
            next.removeAll { $0.agent == .copilot && [.noCopilot, .signedOutOfGitHub].contains($0.note) }
        }
        tools = next
        if gave > 0 || tried == 0 {
            failures = 0
            lastRead = Date()
        } else {
            failures += 1
        }
        onChange?()
    }

    private func readLimits(of agent: AgentID, settings: AgentUsageSettings) async -> Reading {
        switch agent {
        case .claudeCode: await readClaude()
        case .codex: await Self.readCodex()
        case .gemini: await readAntigravity()
        case .copilot: await readCopilot()
        case .opencode: await readOpenCode(goLimits: settings.readsOpenCodeGoLimits)
        }
    }

    /// Where a command is: in the folders it usually is in, as a menu bar app does not get the shell's
    /// PATH, and failing that where the login shell finds it. Kept once found.
    private func command(_ name: String, folders: [String]) async -> URL? {
        if let known = commands[name], FileManager.default.isExecutableFile(atPath: known.path) { return known }
        let found = await Task.detached { CommandRunner.locate(name, in: folders, loginShell: true) }.value
        commands[name] = found
        return found
    }

    /// An empty folder to run the tools' commands in, so a project's own settings are not picked up and
    /// nothing is left in a project.
    private static func emptyFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sysbar-agent-usage", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    // MARK: Claude Code

    /// Asks Claude Code for its usage: `claude -p "/usage"`, in an empty folder, saving no session and
    /// loading no MCP servers, which makes it lighter. It prints a line for each limit of the plan.
    private func readClaude() async -> Reading {
        let home = NSHomeDirectory()
        let folders = ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.claude/local", home + "/.npm-global/bin",
                       home + "/.bun/bin", home + "/.volta/bin"]
        guard let command = await command("claude", folders: folders) else { return Reading(note: .commandNotFound(.claude)) }
        let started = Date()
        let result = await CommandRunner.run(
            command, ["-p", "/usage", "--no-session-persistence", "--strict-mcp-config"], directory: Self.emptyFolder(), timeout: 45
        )
        guard let result else {
            log.error("claude /usage did not finish")
            return Reading(note: .couldNotRead(.claude))
        }
        let windows = ClaudeUsageParser.windows(from: result.output, now: Date())
        log.info("claude /usage: \(windows.count) limits in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        if !windows.isEmpty { return Reading(windows: windows) }
        return Reading(note: result.status == 0 ? .noLimits : .couldNotRead(.claude))
    }

    // MARK: Codex

    /// Codex's limits from the end of its newest session file that has any.
    private static func readCodex() async -> Reading {
        await Task.detached {
            let codex = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
            // Codex moves finished sessions to archived_sessions, so both places are looked at.
            let files = CodexRateLimits.newestRollouts(in: codex.appendingPathComponent("sessions"), limit: 3)
                + CodexRateLimits.newestFlatRollouts(in: codex.appendingPathComponent("archived_sessions"), limit: 3)
            for file in files {
                guard let tail = CodexRateLimits.tail(of: file, bytes: 512 * 1024) else { continue }
                let windows = CodexRateLimits.windows(inTail: tail, now: Date())
                if !windows.isEmpty {
                    log.info("codex: \(windows.count) limits from \(file.lastPathComponent, privacy: .public)")
                    return Reading(windows: windows)
                }
            }
            return Reading(note: .noLimits)
        }.value
    }

    // MARK: Gemini (Antigravity)

    /// Asks the Antigravity CLI for its quota: `agy usage --json`, and on a version that does not have that
    /// subcommand `agy -p "/usage"`. Its log goes to /dev/null, so a read leaves no file behind.
    private func readAntigravity() async -> Reading {
        let home = NSHomeDirectory()
        let folders = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.npm-global/bin"]
        guard let command = await command("agy", folders: folders) else { return Reading(note: .commandNotFound(.agy)) }
        let started = Date()
        let folder = Self.emptyFolder()
        var result = await CommandRunner.run(command, ["--log-file", "/dev/null", "usage", "--json"], directory: folder, timeout: 45)
        if let first = result, AntigravityUsageParser.isUnknownSubcommand(first.output) {
            result = await CommandRunner.run(
                command, ["--log-file", "/dev/null", "-p", "/usage", "--print-timeout", "30s"], directory: folder, timeout: 45
            )
        }
        guard let result else {
            log.error("agy usage did not finish")
            return Reading(note: .couldNotRead(.agy))
        }
        let windows = AntigravityUsageParser.windows(from: result.output, now: Date())
        log.info("agy usage: \(windows.count) limits in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        return windows.isEmpty ? Reading(note: .couldNotRead(.agy)) : Reading(windows: windows)
    }

    // MARK: GitHub Copilot

    /// Asks GitHub for the account's Copilot quotas through `gh`, which uses its own sign-in. The address,
    /// `copilot_internal/user`, is one GitHub does not document.
    private func readCopilot() async -> Reading {
        let home = NSHomeDirectory()
        let folders = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", home + "/.local/bin"]
        guard let command = await command("gh", folders: folders) else { return Reading(note: .commandNotFound(.gh)) }
        let started = Date()
        let result = await CommandRunner.run(
            command, ["api", "copilot_internal/user"], directory: Self.emptyFolder(),
            environment: ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"], timeout: 20
        )
        guard let result else {
            log.error("gh copilot quota did not finish")
            return Reading(note: .couldNotRead(.gh))
        }
        let reading = CopilotQuota.reading(status: result.status, output: result.output, now: Date())
        log.info("gh copilot quota: \(String(describing: reading).prefix(24), privacy: .public) in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        switch reading {
        case .quota(let windows, let figures): return Reading(windows: windows, figures: figures)
        case .noCopilot: return Reading(note: .noCopilot)
        case .signedOut: return Reading(note: .signedOutOfGitHub)
        case .unreadable: return Reading(note: .couldNotRead(.gh))
        }
    }

    // MARK: OpenCode

    /// What OpenCode says was used (`opencode stats`), today, over a week and over a month. If there was
    /// no use in the month there is none in the week or the day, so that is one call, not three. With
    /// the Go switch on, the Go limits too.
    private func readOpenCode(goLimits: Bool) async -> Reading {
        let home = NSHomeDirectory()
        let folders = [home + "/.opencode/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.bun/bin",
                       home + "/.npm-global/bin"]
        guard let command = await command("opencode", folders: folders) else { return Reading(note: .commandNotFound(.opencode)) }
        let started = Date()
        let folder = Self.emptyFolder()
        func totals(_ period: UsagePeriod) async -> UsageTotals? {
            let result = await CommandRunner.run(
                command, ["stats", "--json", "--days", "\(period.days)", "--cost"], directory: folder, timeout: 30
            )
            return result.flatMap { OpenCodeStats.totals(from: $0.output) }
        }
        var reading = Reading()
        if let month = await totals(.last30Days) {
            if month.isEmpty {
                reading.figures = [.use(.today, month), .use(.last7Days, month), .use(.last30Days, month)]
            } else {
                let week = await totals(.last7Days) ?? month
                let today = await totals(.today) ?? week
                reading.figures = [.use(.today, today), .use(.last7Days, week), .use(.last30Days, month)]
            }
        } else {
            reading.note = .couldNotRead(.opencode)
        }
        log.info("opencode stats: \(reading.figures.count) periods in \(Date().timeIntervalSince(started), format: .fixed(precision: 1)) s")
        if goLimits {
            let go = await readOpenCodeGoLimits()
            reading.windows = go.windows
            if let note = go.note { reading.note = note }
        }
        return reading
    }

    /// The Go limits, asked of opencode.ai with the key from OpenCode's own file. Only called when the user
    /// turned that on. The file is read for the one entry and the key lives in this function only.
    private func readOpenCodeGoLimits() async -> (windows: [LimitWindow], note: Note?) {
        let file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share/opencode/auth.json")
        guard let data = try? Data(contentsOf: file), let key = OpenCodeAuth.goKey(in: data) else { return ([], .noGoKey) }
        let session = goSession ?? OpenCodeGoClient.makeSession()
        goSession = session
        switch await OpenCodeGoClient.read(key: key, session: session, now: Date()) {
        case .windows(let windows):
            log.info("opencode go: \(windows.count) limits")
            return (windows, nil)
        case .unauthorized:
            log.error("opencode go: the key was refused")
            return ([], .goKeyRefused)
        case .notCovered:
            log.error("opencode go: the key is not covered")
            return ([], .goKeyNotCovered)
        case .unreadable:
            log.error("opencode go: no readable answer")
            return ([], .goLimitsUnavailable)
        }
    }

    // MARK: Finding the tools

    /// The tools whose folder is there, and Copilot where `gh` is, as its quota is the account's and not a
    /// folder's.
    nonisolated static func detect() -> [AgentID] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let hasGH = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh", home.path + "/.local/bin/gh"]
            .contains { FileManager.default.isExecutableFile(atPath: $0) }
        return AgentID.allCases.filter { agent in
            FileManager.default.fileExists(atPath: home.appendingPathComponent(agent.homeFolder).path) || (agent == .copilot && hasGH)
        }
    }

    // MARK: What the island shows

    /// An icon for each tool that is shown and has limits, with the ring of its most used one.
    func islandIcons(now: Date = Date()) -> [AgentIslandIcon] {
        let settings = settings
        return tools.compactMap { tool in
            guard settings.showsIcon(tool.agent), tool.agent.canShowRing(readingOpenCodeLimits: settings.readsOpenCodeGoLimits),
                  let most = AgentIslandRule.mostUsed(tool.windows, now: now) else { return nil }
            return AgentIslandIcon(agent: tool.agent, used: most.used, level: AgentLevel(used: most.used, alertPercent: settings.alertPercent))
        }
    }

    /// The tools that are shown, for the panel.
    var shownTools: [Tool] { tools.filter { settings.shows($0.agent) } }
}
