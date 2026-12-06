import AppKit
import SwiftUI
import SysbarCore

/// Draws the Agent usage tab offscreen, for `Sysbar --render-agent-usage PATH` and
/// `--render-agent-usage-live PATH`, to check the drawing by eye and by measurement without a screen:
/// the tab with one to five cards, the fullest it gets, long words (run with `-AppleLanguages "(de)"`,
/// `ru`, `ar`), dark and light, at the island's width and the menu bar popover's. It measures the tallest
/// tab and whether every card holds what it was given, and writes sheets of PNGs beside PATH.
@MainActor
enum AgentUsagePreview {
    /// The island's page: 570 less 12 at each side. The popover's: 340 less 12 at each side.
    private static let islandWidth: CGFloat = PopoverView.wideWidth
    private static let popoverWidth: CGFloat = PopoverView.width

    private struct Scenario {
        let name: String
        let tools: [AgentUsageController.Tool]
        let isWide: Bool
    }

    // MARK: Sample numbers

    private static func sample(_ agent: AgentID, worst: Bool, now: Date) -> AgentUsageController.Tool {
        func window(_ kind: LimitKind, _ used: Double, in seconds: TimeInterval?, model: String? = nil, minutes: Int? = nil, amount: LimitAmount? = nil) -> LimitWindow {
            LimitWindow(kind: kind, model: model, name: "", used: used, resetsAt: seconds.map { now.addingTimeInterval($0) }, minutes: minutes, amount: amount)
        }
        switch agent {
        case .claudeCode:
            var windows = [window(.fiveHour, 0.79, in: 3 * 3600 + 44 * 60), window(.weekly, 0.62, in: 3 * 86400 + 8 * 3600), window(.weekly, 0.02, in: 3 * 86400 + 8 * 3600, model: "Fable")]
            if worst { windows += [window(.weekly, 0.4, in: 3 * 86400 + 8 * 3600, model: "Sonnet"), window(.weekly, 0.3, in: 3 * 86400 + 8 * 3600, model: "Opus")] }
            return .init(agent: .claudeCode, windows: windows)
        case .codex:
            var windows = [window(.fiveHour, 0.96, in: 25 * 60, minutes: 300), window(.weekly, 0.41, in: 5 * 86400, minutes: 10080), window(.daily, 0.15, in: 6 * 3600, minutes: 1440)]
            if worst { windows += [window(.monthly, 0.2, in: 20 * 86400, minutes: 43200), window(.other, 0.1, in: 3600, minutes: 90)] }
            return .init(agent: .codex, windows: windows)
        case .gemini:
            var windows = [
                window(.fiveHour, 0.35, in: 95 * 60, model: "Gemini Models"), window(.weekly, 0.2, in: 5 * 86400, model: "Gemini Models"),
                window(.fiveHour, 0, in: nil, model: "Claude and GPT models"), window(.weekly, 0.05, in: 6 * 86400, model: "Claude and GPT models"),
            ]
            if worst { windows += [window(.daily, 0.3, in: 3600, model: "Experimental models")] }
            return .init(agent: .gemini, windows: windows)
        case .copilot:
            var windows = [window(.monthly, 0.34, in: 25 * 86400, amount: LimitAmount(used: 68, total: 200, unit: .premiumRequests))]
            if worst {
                windows += [window(.monthly, 0.8, in: 25 * 86400, amount: LimitAmount(used: 40, total: 50, unit: .chatMessages)),
                            window(.monthly, 0.5, in: 25 * 86400, amount: LimitAmount(used: 1000, total: 2000, unit: .completions))]
            }
            return .init(agent: .copilot, windows: windows, figures: worst ? [] : [.unlimited(.chat), .unlimited(.completions)])
        case .opencode:
            let use: [UsageFigure] = [
                .use(.today, UsageTotals(sessions: 4, tokens: 1_300_000, cost: 0.84)),
                .use(.last7Days, UsageTotals(sessions: 14, tokens: 6_800_000, cost: 3.1)),
                .use(.last30Days, UsageTotals(sessions: 61, tokens: 24_000_000, cost: 12.4)),
            ]
            let go = worst ? [window(.fiveHour, 0.1, in: 3600, minutes: 300), window(.weekly, 0.5, in: 86400, minutes: 10080), window(.monthly, 0.3, in: 20 * 86400)] : []
            return .init(agent: .opencode, windows: go, figures: use)
        }
    }

    private static func scenarios(now: Date) -> (counts: [Scenario], worst: [Scenario]) {
        func tools(_ agents: [AgentID], worst: Bool = false) -> [AgentUsageController.Tool] { agents.map { sample($0, worst: worst, now: now) } }
        let five: [AgentID] = [.claudeCode, .codex, .opencode, .copilot, .gemini]
        var notes = tools([.claudeCode, .codex, .opencode, .gemini])
        notes[1] = .init(agent: .codex, note: .noLimits)
        notes[3] = .init(agent: .gemini, note: .commandNotFound(.agy))
        let counts = [
            Scenario(name: "1 card", tools: tools([.claudeCode]), isWide: true),
            Scenario(name: "2 cards", tools: tools([.claudeCode, .copilot]), isWide: true),
            Scenario(name: "3 cards", tools: tools([.claudeCode, .gemini, .copilot]), isWide: true),
            Scenario(name: "4 cards", tools: tools([.claudeCode, .codex, .opencode, .copilot]), isWide: true),
            Scenario(name: "5 cards", tools: tools(five), isWide: true),
            Scenario(name: "4, two with nothing to read", tools: notes, isWide: true),
        ]
        let worst = [
            Scenario(name: "worst, 5 cards", tools: tools(five, worst: true), isWide: true),
            Scenario(name: "worst, 4 cards", tools: tools([.claudeCode, .codex, .opencode, .gemini], worst: true), isWide: true),
            Scenario(name: "worst, 2 cards", tools: tools([.claudeCode, .opencode], worst: true), isWide: true),
        ]
        return (counts, worst)
    }

    // MARK: Panels

    /// The panel as it hangs under the notch (first row, gap, grid) or in the popover (tab bar, the page's
    /// own row, grid), as the real host lays it out.
    private static func panel(_ scenario: Scenario, wide: Bool, preferences: Preferences, settings: AgentUsageSettings, scheme: ColorScheme, lastRead: Date?) -> some View {
        let usage = AgentUsageController(preferences: preferences, preview: scenario.tools, lastRead: lastRead)
        return VStack(alignment: .leading, spacing: wide ? 8 : 12) {
            if wide {
                HStack(spacing: 8) {
                    Text(L("Agent usage")).font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 10)
                    Spacer(minLength: 0)
                    AgentUsageHeaderTools(usage: usage)
                    Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 24, height: 24)
                }
                .frame(minHeight: 30)
            } else {
                HStack(spacing: 6) {
                    ForEach(["gauge.with.dots.needle.33percent", "speedometer"], id: \.self) { Image(systemName: $0).frame(width: 26, height: 22) }
                    Spacer(minLength: 0)
                    Image(systemName: "gearshape").frame(width: 24, height: 22)
                }
                .foregroundStyle(.secondary)
            }
            AgentUsagePage(usage: usage, preferences: preferences, isWide: wide, settingsOverride: settings)
        }
        .padding(.horizontal, wide ? PopoverView.wideInset : 12)
        .padding(.top, wide ? 8 : 12)
        .padding(.bottom, 12)
        .frame(width: wide ? islandWidth : popoverWidth, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(scheme == .dark ? Color.black : Color.white))
        .environment(\.colorScheme, scheme)
        .foregroundStyle(scheme == .dark ? Color.white : Color.black)
    }

    // MARK: Measuring

    private static func fittingSize<V: View>(_ view: V, width: CGFloat) -> CGSize {
        let host = NSHostingView(rootView: view.frame(width: width, alignment: .topLeading))
        host.frame = NSRect(x: 0, y: 0, width: width, height: 10)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    /// The tab's height in a panel: what the panel adds around it taken off.
    private static func tabHeight(_ scenario: Scenario, preferences: Preferences, settings: AgentUsageSettings, now: Date) -> CGFloat {
        let wide = scenario.isWide
        let size = fittingSize(panel(scenario, wide: wide, preferences: preferences, settings: settings, scheme: .dark, lastRead: now), width: wide ? islandWidth : popoverWidth)
        // Wide: 8 above, 12 below. Narrow: 12 above (and the tab bar of 22 and its gap of 12), 12 below.
        return wide ? size.height - 8 - 12 : size.height - 12 - 22 - 12 - 12
    }

    /// Whether each card holds what it has: its content at its own height against the height its row gave it,
    /// and the tallest single line of text in each font against the line it is given.
    private static func checkFit(_ scenario: Scenario, width: CGFloat, settings: AgentUsageSettings, now: Date) -> (overflow: Double, tallestText: Double) {
        let rows = AgentGridLayout.rowCount(forCount: scenario.tools.count)
        let cap = AgentTabBudget.maxLines(gridRows: rows)
        let plans = scenario.tools.map { AgentCardPlanner.plan(windows: $0.windows, figures: $0.figures, maxLines: cap, now: now) }
        let counts = plans.map { $0.lineCount > 0 ? $0.lineCount : AgentTabBudget.noteLines }
        let heights = AgentTabBudget.rowHeights(lineCounts: counts)
        let places = AgentGridLayout.placements(count: scenario.tools.count, width: Double(width), gap: AgentTabBudget.columnGap)
        var overflow = 0.0
        var tallest = 0.0
        for place in places {
            let card = AgentCardView(tool: scenario.tools[place.index], plan: plans[place.index], isReading: false, width: place.width, height: nil, settings: settings, now: now)
            let natural = fittingSize(card, width: CGFloat(place.width)).height
            overflow = max(overflow, Double(natural) - heights[place.row])
            // Every string a card draws, at the size it is drawn.
            var small: [String] = []
            for line in plans[place.index].shown {
                switch line {
                case .limit(let window): small += [window.rowLabel, window.valueText(showingLeft: settings.showsLeft), window.resetShort(now: now) ?? ""]
                case .use(let period, let totals): small += [period.shortTitle, totals.shortText]
                case .unlimited(let quotas): small.append(AgentCardLine.unlimitedText(quotas))
                }
            }
            if plans[place.index].hiddenCount > 0 { small.append(L("+%@ more", "\(plans[place.index].hiddenCount)")) }
            for text in small where !text.isEmpty {
                tallest = max(tallest, Double(fittingSize(Text(text).font(.caption2.weight(.medium)).fixedSize(), width: 600).height))
            }
            tallest = max(tallest, Double(fittingSize(Text(scenario.tools[place.index].agent.title).font(.caption.weight(.semibold)).fixedSize(), width: 600).height))
        }
        return (overflow, tallest)
    }

    // MARK: Writing

    static func write(to url: URL) {
        let now = Date()
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let direction: LayoutDirection = language.hasPrefix("ar") ? .rightToLeft : .leftToRight
        let (counts, worst) = scenarios(now: now)
        let preferences = Preferences()
        let usedSettings = AgentUsageSettings.standard
        var leftSettings = AgentUsageSettings.standard
        leftSettings.showsLeft = true

        // The measurements.
        var tallest: (name: String, height: CGFloat) = ("", 0)
        var report: [String] = []
        for scenario in counts + worst {
            for wide in [true, false] {
                var scenario = scenario
                scenario = Scenario(name: scenario.name, tools: scenario.tools, isWide: wide)
                let width = wide ? islandWidth - 2 * PopoverView.wideInset : popoverWidth - 24
                let height = tabHeight(scenario, preferences: preferences, settings: usedSettings, now: now)
                let fit = checkFit(scenario, width: width, settings: usedSettings, now: now)
                report.append(String(format: "%@ %@ — tab %.1f pt, card overflow %.1f pt, tallest text line %.1f pt",
                                     language, "\(wide ? "island" : "popover") · \(scenario.name)", Double(height), fit.overflow, fit.tallestText))
                if height > tallest.height { tallest = ("\(wide ? "island" : "popover") · \(scenario.name)", height) }
            }
        }
        print(report.joined(separator: "\n"))
        print(String(format: "[%@] tallest tab: %.1f pt (%@); budget %.0f pt", language, Double(tallest.height), tallest.name, AgentTabBudget.tabHeight))

        func sheet(_ items: [(Scenario, Bool, AgentUsageSettings, ColorScheme)], columns: Int) -> some View {
            let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
            return VStack(alignment: .leading, spacing: 16) {
                ForEach(0..<rows.count, id: \.self) { row in
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(0..<rows[row].count, id: \.self) { column in
                            let (scenario, wide, settings, scheme) = rows[row][column]
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(scenario.name) · \(wide ? "island" : "popover") · \(scheme == .dark ? "dark" : "light") · \(settings.showsLeft ? "left" : "used")")
                                    .font(.caption2).foregroundStyle(.gray)
                                panel(Scenario(name: scenario.name, tools: scenario.tools, isWide: wide), wide: wide, preferences: preferences, settings: settings, scheme: scheme, lastRead: now.addingTimeInterval(-15))
                            }
                        }
                    }
                }
            }
            .padding(20)
            .background(Color(white: 0.45))
            .environment(\.layoutDirection, direction)
        }

        let stem = url.deletingPathExtension()
        let all = counts + [worst[0]]
        write(sheet(all.map { ($0, true, usedSettings, .dark) }, columns: 2), to: URL(fileURLWithPath: "\(stem.path)-\(language)-island.png"))
        write(sheet(all.map { ($0, false, usedSettings, .dark) }, columns: 3), to: URL(fileURLWithPath: "\(stem.path)-\(language)-popover.png"))
        write(
            sheet([(counts[4], true, leftSettings, .light), (worst[0], true, leftSettings, .light), (counts[4], false, leftSettings, .light), (worst[0], false, leftSettings, .light),
                   (worst[1], true, usedSettings, .dark), (worst[2], true, usedSettings, .dark)], columns: 2),
            to: URL(fileURLWithPath: "\(stem.path)-\(language)-light-and-worst.png")
        )
    }

    /// The tab as it is with what the tools on this Mac say now: a real read, then the island's and the
    /// popover's drawing of it.
    static func writeLive(to url: URL) {
        let now = Date()
        let preferences = Preferences()
        let usage = AgentUsageController(preferences: preferences)
        usage.refresh()
        let deadline = Date().addingTimeInterval(90)
        // The read runs on the main actor; let it, until it is done.
        while Date() < deadline, usage.lastRead == nil || usage.isReading {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
        let tools = usage.shownTools
        print("live: \(tools.map { "\($0.agent.title): \($0.windows.count) limits, \($0.figures.count) figures, note \(String(describing: $0.note))" })")
        let scenario = Scenario(name: "this Mac", tools: tools, isWide: true)
        let settings = preferences.agentUsage
        let board = HStack(alignment: .top, spacing: 16) {
            panel(scenario, wide: true, preferences: preferences, settings: settings, scheme: .dark, lastRead: usage.lastRead ?? now)
            panel(Scenario(name: scenario.name, tools: tools, isWide: false), wide: false, preferences: preferences, settings: settings, scheme: .dark, lastRead: usage.lastRead ?? now)
        }
        .padding(20)
        .background(Color(white: 0.45))
        write(board, to: url)
        print(String(format: "live tab: %.1f pt", Double(tabHeight(scenario, preferences: preferences, settings: settings, now: now))))
    }

    private static func write(_ content: some View, to url: URL) {
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { print("could not render"); return }
        try? png.write(to: url)
        print("wrote", url.path)
    }
}
