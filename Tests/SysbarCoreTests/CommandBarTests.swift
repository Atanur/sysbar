import Foundation
import Testing
@testable import SysbarCore

@Suite struct CommandMatchTests {
    @Test func betterMatchesScoreHigher() {
        let exact = CommandMatch.score("safari", title: "Safari")
        let prefix = CommandMatch.score("saf", title: "Safari")
        let word = CommandMatch.score("studio", title: "Visual Studio Code")
        let initials = CommandMatch.score("vsc", title: "Visual Studio Code")
        let inside = CommandMatch.score("fari", title: "Safari")
        let keyword = CommandMatch.score("browser", title: "Safari", keywords: ["web browser"])
        let scattered = CommandMatch.score("sfr", title: "Safari")
        let scores = [exact, prefix, word, initials, inside, keyword, scattered].map { $0 ?? -1 }
        #expect(scores == scores.sorted(by: >))
        #expect(Set(scores).count == scores.count)
        #expect(scores.allSatisfy { $0 > 0 })
    }

    @Test func lettersThatAreNotThereDoNotMatch() {
        #expect(CommandMatch.score("xyz", title: "Safari") == nil)
        #expect(CommandMatch.score("   ", title: "Safari") == nil)
        // Letters in order count only from the start of a word.
        #expect(CommandMatch.score("etl", title: "Rectangle") == nil)
        #expect(CommandMatch.score("rtl", title: "Rectangle") != nil)
        #expect(CommandMatch.score("cuh", title: "Claude Code URL Handler") != nil)
    }

    @Test func caseAccentsAndTheTurkishIAreIgnored() {
        #expect(CommandMatch.score("muzik", title: "Müzik") == CommandMatch.exact)
        #expect(CommandMatch.score("isik", title: "IŞIK") == CommandMatch.exact)
        #expect(CommandMatch.score("KILITLE", title: "kilitle") == CommandMatch.exact)
    }
}

@Suite struct CommandRankingTests {
    private let candidates = [
        CommandCandidate(id: "a", title: "Calendar"),
        CommandCandidate(id: "b", title: "Calculator"),
        CommandCandidate(id: "c", title: "Notes"),
    ]

    @Test func usedCommandsRiseAmongEqualMatches() {
        #expect(CommandRanking.ranked(candidates, query: "cal", usage: CommandUsage()) == ["b", "a"])
        let usage = CommandUsage().recording("a")
        #expect(CommandRanking.ranked(candidates, query: "cal", usage: usage) == ["a", "b"])
    }

    @Test func aMuchBetterMatchBeatsHeavyUse() {
        var usage = CommandUsage()
        for _ in 0..<100 { usage = usage.recording("a") }
        // Uses count only up to the cap, so the exact name still wins.
        #expect(CommandRanking.ranked(candidates, query: "calculator", usage: usage).first == "b")
    }

    @Test func aCommandChosenAfterTheSameTextBeatsPopularOnes() {
        let popular = [
            CommandCandidate(id: "weather", title: "Weather", popularity: 9_000),
            CommandCandidate(id: "whatsapp", title: "WhatsApp", popularity: 0),
        ]
        #expect(CommandRanking.ranked(popular, query: "w", usage: CommandUsage()).first == "weather")
        var usage = CommandUsage()
        for _ in 0..<3 { usage = usage.recording("whatsapp", query: "w") }
        #expect(CommandRanking.ranked(popular, query: "w", usage: usage).first == "whatsapp")
    }

    @Test func forgettingACommandTakesItOutOfRecentAndOffItsRise() {
        var usage = CommandUsage().recording("c", query: "n").recording("c", query: "n").recording("a")
        #expect(CommandRanking.ranked(candidates, query: "", usage: usage) == ["c", "a"])
        usage = usage.forgetting("c")
        #expect(CommandRanking.ranked(candidates, query: "", usage: usage) == ["a"])
        #expect(usage.boost("c", query: "n") == 0)
        #expect(usage.entries["c"] == nil)
    }

    @Test func nothingTypedShowsTheMostUsed() {
        #expect(CommandRanking.ranked(candidates, query: "", usage: CommandUsage()).isEmpty)
        let usage = CommandUsage().recording("c").recording("c").recording("a")
        #expect(CommandRanking.ranked(candidates, query: " ", usage: usage) == ["c", "a"])
    }
}

@Suite struct CommandCalculatorTests {
    @Test func arithmeticFollowsTheUsualOrder() {
        #expect(CommandCalculator.evaluate("12*7+3") == 87)
        #expect(CommandCalculator.evaluate("2 + 3 × 4") == 14)
        #expect(CommandCalculator.evaluate("(2+3)*4") == 20)
        #expect(CommandCalculator.evaluate("2^3^2") == 512)
        #expect(CommandCalculator.evaluate("-3 + 5") == 2)
        #expect(CommandCalculator.evaluate("10 ÷ 4") == 2.5)
        #expect(CommandCalculator.evaluate("1,5 * 2") == 3)
    }

    @Test func plainNumbersAndWordsAreNotCalculations() {
        #expect(CommandCalculator.evaluate("25") == nil)
        #expect(CommandCalculator.evaluate("safari") == nil)
        #expect(CommandCalculator.evaluate("2 +") == nil)
        #expect(CommandCalculator.evaluate("(2+3") == nil)
        #expect(CommandCalculator.evaluate("1/0") == nil)
        #expect(CommandCalculator.evaluate("1.2.3+1") == nil)
    }
}

@Suite struct CommandDurationTests {
    @Test func unitsInEnglishAndTurkish() {
        #expect(CommandDuration.parse("10m") == 600)
        #expect(CommandDuration.parse("1h30m") == 5_400)
        #expect(CommandDuration.parse("90s") == 90)
        #expect(CommandDuration.parse("10 dk") == 600)
        #expect(CommandDuration.parse("2 saat") == 7_200)
        #expect(CommandDuration.parse("45 sn") == 45)
    }

    @Test func aPlainNumberIsMinutes() {
        #expect(CommandDuration.parse("25") == 1_500)
        #expect(CommandDuration.parse("0") == nil)
        #expect(CommandDuration.parse("5000") == nil)
    }

    @Test func otherTextIsNotATime() {
        #expect(CommandDuration.parse("safari") == nil)
        #expect(CommandDuration.parse("10x") == nil)
        #expect(CommandDuration.parse("25h") == nil)
        #expect(CommandDuration.parse("") == nil)
    }
}

@Suite struct CommandLearningTests {
    private let apps = [
        CommandCandidate(id: "calc", title: "Calculator"),
        CommandCandidate(id: "cal", title: "Calendar"),
        CommandCandidate(id: "chrome", title: "Google Chrome"),
    ]

    @Test func theSystemsLaunchCountLiftsAPopularAppOnOneLetter() {
        let popular = [
            CommandCandidate(id: "claude", title: "Claude", popularity: 18), apps[0], apps[1],
            CommandCandidate(id: "chrome", title: "Google Chrome", popularity: 9_146),
        ]
        #expect(CommandRanking.ranked(popular, query: "c", usage: CommandUsage()).first == "chrome")
        // The whole name typed still wins over popularity.
        #expect(CommandRanking.ranked(popular, query: "claude", usage: CommandUsage()).first == "claude")
    }

    @Test func whatWasChosenAfterTypingComesFirstNextTime() {
        #expect(CommandRanking.ranked(apps, query: "c", usage: CommandUsage()).first == "calc")
        // Chosen after typing "chr": "c" and "ch" remember it too.
        let usage = CommandUsage().recording("chrome", query: "chr")
        #expect(CommandRanking.ranked(apps, query: "c", usage: usage).first == "chrome")
        #expect(CommandRanking.ranked(apps, query: "ch", usage: usage).first == "chrome")
    }

    @Test func recentUseCountsForMoreThanOldUse() {
        let now = Date(timeIntervalSince1970: 1_000_000_000)
        let usage = CommandUsage()
            .recording("cal", at: now.addingTimeInterval(-60 * 86_400))
            .recording("calc", at: now.addingTimeInterval(-3_600))
        #expect(usage.boost("calc", now: now) > usage.boost("cal", now: now))
        #expect(CommandRanking.ranked(apps, query: "", usage: usage, now: now) == ["calc", "cal"])
    }

    @Test func anAliasTypedInFullWins() {
        let ranked = CommandRanking.ranked(apps, query: "gc", usage: CommandUsage(), aliases: ["GC": "chrome"])
        #expect(ranked.first == "chrome")
    }

    @Test func remembersOnlyALimitedNumberOfTypedTexts() {
        var usage = CommandUsage()
        for index in 0..<(CommandUsage.pickKeyLimit + 50) { usage = usage.recording("x", query: "q\(index)") }
        #expect(usage.picks.count <= CommandUsage.pickKeyLimit)
        #expect(usage.picks["q"] != nil)
    }

    @Test func usageSurvivesSavingAndLoading() throws {
        let usage = CommandUsage().recording("chrome", query: "c", at: Date(timeIntervalSince1970: 100))
        let loaded = try JSONDecoder().decode(CommandUsage.self, from: JSONEncoder().encode(usage))
        #expect(loaded == usage)
    }
}

@Suite struct CommandUnitsTests {
    @Test func convertsBetweenUnitsOfOneKind() throws {
        let miles = try #require(CommandUnits.parse("10 km to mi"))
        #expect(abs(miles.result - 6.2137) < 0.001)
        #expect(abs(try #require(CommandUnits.parse("100 c in f")).result - 212) < 0.0001)
        #expect(abs(try #require(CommandUnits.parse("5kg lb")).result - 11.023) < 0.001)
        #expect(try #require(CommandUnits.parse("2 litre kaç ml")).result == 2_000)
        #expect(abs(try #require(CommandUnits.parse("8 fl oz to ml")).result - 236.588) < 0.01)
    }

    @Test func refusesMixedKindsAndPlainText() {
        #expect(CommandUnits.parse("10 km to kg") == nil)
        #expect(CommandUnits.parse("10 km") == nil)
        #expect(CommandUnits.parse("safari") == nil)
        #expect(CommandUnits.parse("10 km to km") == nil)
    }
}

@Suite struct CommandCurrencyTests {
    @Test func readsCodesSymbolsAndNames() {
        #expect(CommandCurrency.parse("100 usd to try", home: "EUR") == .init(amount: 100, from: "USD", to: "TRY"))
        #expect(CommandCurrency.parse("100$ in tl", home: "EUR") == .init(amount: 100, from: "USD", to: "TRY"))
        #expect(CommandCurrency.parse("€50 to $", home: "TRY") == .init(amount: 50, from: "EUR", to: "USD"))
        #expect(CommandCurrency.parse("$20", home: "TRY") == .init(amount: 20, from: "USD", to: "TRY"))
        #expect(CommandCurrency.parse("2,5 euro", home: "TRY") == .init(amount: 2.5, from: "EUR", to: "TRY"))
    }

    @Test func refusesWhatIsNotMoney() {
        #expect(CommandCurrency.parse("100 km to mi", home: "TRY") == nil)
        #expect(CommandCurrency.parse("100 try", home: "TRY") == nil)
        #expect(CommandCurrency.parse("usd", home: "TRY") == nil)
    }

    @Test func convertsAcrossTheBase() throws {
        let rates = CurrencyRates(base: "EUR", date: "2026-12-04", rates: ["USD": 1.1, "TRY": 44])
        #expect(try #require(rates.convert(11, from: "USD", to: "TRY")) == 440)
        #expect(try #require(rates.convert(1, from: "EUR", to: "USD")) == 1.1)
        #expect(rates.convert(1, from: "XXX", to: "USD") == nil)
    }
}

@Suite struct CommandTimeZoneTests {
    @Test func findsCitiesByNameOrCommonName() {
        #expect(CommandTimeZones.match("time in tokyo")?.identifier == "Asia/Tokyo")
        #expect(CommandTimeZones.match("new york time")?.identifier == "America/New_York")
        #expect(CommandTimeZones.match("saat san francisco")?.identifier == "America/Los_Angeles")
        #expect(CommandTimeZones.match("istanbul saat")?.identifier == "Europe/Istanbul")
    }

    @Test func needsATimeWordAndACity() {
        #expect(CommandTimeZones.match("tokyo") == nil)
        #expect(CommandTimeZones.match("time in narnia") == nil)
    }
}

@Suite struct QuickLinkTests {
    @Test func aKeywordAndWordsMakeASearchAddress() throws {
        let (link, query) = try #require(QuickLink.match("g swift & c++", in: QuickLink.builtIn))
        #expect(link.name == "Google")
        #expect(query == "swift & c++")
        #expect(link.url(for: query)?.absoluteString == "https://www.google.com/search?q=swift%20%26%20c%2B%2B")
    }

    @Test func aKeywordAloneOrUnknownIsNotASearch() {
        #expect(QuickLink.match("g", in: QuickLink.builtIn) == nil)
        #expect(QuickLink.match("zz swift", in: QuickLink.builtIn) == nil)
    }
}

@Suite struct CommandSnippetTests {
    @Test func fillsInTheDateAndClipboard() {
        let snippet = CommandSnippet(name: "Sign", keyword: "sig", text: "Hi {clipboard}, {date}")
        let text = snippet.expanded(date: Date(timeIntervalSince1970: 0), clipboard: "Ada", locale: Locale(identifier: "en_US"))
        #expect(text.hasPrefix("Hi Ada, "))
        #expect(!text.contains("{date}"))
    }
}

@Suite struct GoogleTranslateTests {
    @Test func readsTheSentencesAndTheDetectedLanguage() throws {
        let answer = #"[[["Merhaba ","Hello ",null,null,10],["dünya","world",null,null,10]],null,"en",null]"#
        let result = try #require(GoogleTranslate.parse(Data(answer.utf8)))
        #expect(result.text == "Merhaba dünya")
        #expect(result.detected == "en")
        #expect(GoogleTranslate.parse(Data("{}".utf8)) == nil)
    }

    @Test func asksWithTheTextEscaped() throws {
        let url = try #require(GoogleTranslate.url(text: "a&b", to: "tr"))
        #expect(url.absoluteString.contains("tl=tr"))
        #expect(url.absoluteString.contains("q=a%26b"))
    }
}

@Suite struct ProcessListTests {
    @Test func readsPsLinesWithAndWithoutParent() {
        let output = "  123  100  12.5  2048 /Applications/Safari.app/Contents/MacOS/Safari\n 7 0.0 16 /usr/sbin/syslogd\n 9  1  0.5  64 /System/Library/CoreServices/WindowServer\nbad line\n"
        let processes = RunningProcess.parse(ps: output)
        #expect(processes == [
            RunningProcess(
                pid: 123, parentPID: 100, cpu: 12.5, memory: 2_097_152, name: "Safari",
                path: "/Applications/Safari.app/Contents/MacOS/Safari"
            ),
            RunningProcess(pid: 7, cpu: 0, memory: 16_384, name: "syslogd", path: "/usr/sbin/syslogd"),
            RunningProcess(
                pid: 9, parentPID: 1, cpu: 0.5, memory: 65_536, name: "WindowServer",
                path: "/System/Library/CoreServices/WindowServer"
            ),
        ])
        #expect(processes[0].applicationPath == "/Applications/Safari.app")
        #expect(processes[1].applicationPath == nil)
    }

    @Test func readsListeningPortsOncePerProcess() {
        let output = "p501\nR500\ncnode\nn*:3000\nn[::1]:3000\np88\ncpostgres\nn127.0.0.1:5432\n"
        #expect(ListeningPort.parse(lsof: output) == [
            ListeningPort(pid: 501, command: "node", port: 3000, parentPID: 500),
            ListeningPort(pid: 88, command: "postgres", port: 5432),
        ])
    }

    @Test func readsWorkingDirectoriesPerProcess() {
        let output = "p501\nfcwd\nn/Users/me/dev/app\np88\nfcwd\nn/Users/me/My Project\np7\nfcwd\nn/\n"
        #expect(ListeningPort.parse(lsofDirectories: output) == [
            501: "/Users/me/dev/app", 88: "/Users/me/My Project", 7: "/",
        ])
    }

    @Test func shortensTheHomeFolderInADirectory() {
        #expect(ListeningPort.display(directory: "/Users/me/dev/app", home: "/Users/me") == "~/dev/app")
        #expect(ListeningPort.display(directory: "/Users/me", home: "/Users/me") == "~")
        #expect(ListeningPort.display(directory: "/Users/meow/x", home: "/Users/me") == "/Users/meow/x")
        #expect(ListeningPort.display(directory: "/", home: "/Users/me") == "/")
    }

    @Test func putsProjectsSideBySideUnderTheirSharedFolder() {
        let directories: [String?] = ["~/p/mobile", "~/p/backend", "~/p/mobile", "~/other"]
        let ports = [8081, 3000, 19000, 5000]
        let order = PortTree.order(directories: directories, ports: ports)
        #expect(order.map { ports[$0] } == [5000, 3000, 8081, 19000])
        let sorted = order.map { directories[$0] }
        #expect(PortTree.items(directories: sorted) == [
            PortTreeItem(.folder("~"), depth: 0),
            PortTreeItem(.folder("other"), depth: 1),
            PortTreeItem(.port(0), depth: 2),
            PortTreeItem(.folder("p"), depth: 1),
            PortTreeItem(.folder("backend"), depth: 2),
            PortTreeItem(.port(1), depth: 3),
            PortTreeItem(.folder("mobile"), depth: 2),
            PortTreeItem(.port(2), depth: 3),
            PortTreeItem(.port(3), depth: 3),
        ])
    }

    @Test func joinsFoldersThatLeadToOnlyOneFolder() {
        #expect(PortTree.items(directories: ["~/Developer/crew/apps/voice"]) == [
            PortTreeItem(.folder("~/Developer/crew/apps/voice"), depth: 0),
            PortTreeItem(.port(0), depth: 1),
        ])
    }

    @Test func listsAFoldersOwnPortsBeforeItsSubfolders() {
        let items = PortTree.items(directories: ["~/p", "~/p/api"])
        #expect(items == [
            PortTreeItem(.folder("~/p"), depth: 0),
            PortTreeItem(.port(0), depth: 1),
            PortTreeItem(.folder("api"), depth: 1),
            PortTreeItem(.port(1), depth: 2),
        ])
    }

    @Test func keepsPortsWithoutAFolderAtTheTop() {
        let items = PortTree.items(directories: [nil, "/", "/usr/local/x"])
        #expect(items == [
            PortTreeItem(.port(0), depth: 0),
            PortTreeItem(.port(1), depth: 0),
            PortTreeItem(.folder("/usr/local/x"), depth: 0),
            PortTreeItem(.port(2), depth: 1),
        ])
    }

    @Test func readsAFooterHintAsKeyAndLabelPairs() {
        #expect(KeyHints.parse("↩ Quit · ⌘↩ Force Kill · ⌥⌘P Force Parent") == [
            KeyHints.Hint(keys: "↩", title: "Quit"),
            KeyHints.Hint(keys: "⌘↩", title: "Force Kill"),
            KeyHints.Hint(keys: "⌥⌘P", title: "Force Parent"),
        ])
    }

    @Test func leavesASentenceAsPlainText() {
        #expect(KeyHints.parse("Return saves the name. Escape cancels.") == nil)
        #expect(KeyHints.parse("↩ Quit · then some words") == nil)
        #expect(KeyHints.parse("") == nil)
    }

    @Test func sortsByCPUOrMemoryWithBothColumnsRead() {
        let processes = [
            RunningProcess(pid: 1, cpu: 1, memory: 500, name: "small"),
            RunningProcess(pid: 2, cpu: 20, memory: 100, name: "busy"),
            RunningProcess(pid: 3, cpu: 2, memory: 900, name: "large"),
        ]
        #expect(RunningProcess.sorted(processes, by: .cpu).map(\.name) == ["busy", "large", "small"])
        #expect(RunningProcess.sorted(processes, by: .memory).map(\.name) == ["large", "small", "busy"])
    }

    @Test func systemProcessesAlwaysAskEvenWhenForced() {
        #expect(ProcessPolicy.isSystemProcess("launchd"))
        #expect(ProcessPolicy.isSystemProcess("WindowServer"))
        #expect(ProcessPolicy.isSystemProcess("loginwindow"))
        #expect(!ProcessPolicy.isSystemProcess("Safari"))
        #expect(ProcessPolicy.requiresConfirmation(name: "Safari"))
        #expect(!ProcessPolicy.requiresConfirmation(name: "Safari", force: true))
        for name in ProcessPolicy.systemProcessNames {
            #expect(ProcessPolicy.requiresConfirmation(name: name))
            #expect(ProcessPolicy.requiresConfirmation(name: name, force: true))
        }
        #expect(ProcessPolicy.requiresConfirmation(names: ["node", "Safari"], force: true) == false)
        #expect(ProcessPolicy.requiresConfirmation(names: ["node", "launchd"], force: true))
    }

    @Test func aKillIsOnlyDoneWhenTheProcessHasExited() {
        #expect(KillOutcome.resolve(signalSent: true, stillRunning: false) == .exited)
        #expect(KillOutcome.resolve(signalSent: true, stillRunning: false).succeeded)
        #expect(KillOutcome.resolve(signalSent: true, stillRunning: true) == .stillRunning)
        #expect(KillOutcome.resolve(signalSent: true, stillRunning: true).failed)
        #expect(KillOutcome.resolve(signalSent: false, stillRunning: true) == .refused)
        #expect(KillOutcome.resolve(signalSent: false, stillRunning: false).failed)
    }

    @Test func readsKillPortCommands() {
        #expect(CommandPortKill.parse("kill port 3000") == 3000)
        #expect(CommandPortKill.parse("port kill 8080") == 8080)
        #expect(CommandPortKill.parse("port 5432 kill") == 5432)
        #expect(CommandPortKill.parse("kill port 0") == nil)
        #expect(CommandPortKill.parse("kill port 70000") == nil)
        #expect(CommandPortKill.parse("kill node") == nil)
        #expect(CommandPortKill.parse("port 3000") == nil)
    }

    @Test func namedPortsSetAndNormalizeLabels() {
        var ports = NamedPort.setting("  Frontend  ", for: 3000, in: [])
        #expect(ports == [NamedPort(port: 3000, name: "Frontend")])
        ports = NamedPort.setting("API", for: 8080, in: ports)
        #expect(ports.map(\.port) == [3000, 8080])
        #expect(NamedPort.label(for: 8080, in: ports) == "API")
        ports = NamedPort.setting(" ", for: 3000, in: ports)
        #expect(ports == [NamedPort(port: 8080, name: "API")])
        #expect(NamedPort.normalized([
            NamedPort(port: 0, name: "bad"), NamedPort(port: 80, name: " "), NamedPort(port: 22, name: "SSH"),
            NamedPort(port: 22, name: "Duplicate"),
        ]) == [NamedPort(port: 22, name: "SSH")])
    }
}

@Suite struct CommandBarLearnedOrderTests {
    @Test func theMostChosenAppForTheTextLeadsEvenWhenAnotherIsPopularInSpotlight() {
        var usage = CommandUsage()
        for _ in 0..<11 { usage = usage.recording("whatsapp", query: "w") }
        for _ in 0..<9 { usage = usage.recording("weather", query: "w") }
        let candidates = [
            CommandCandidate(id: "weather", title: "Weather", popularity: 75),
            CommandCandidate(id: "whatsapp", title: "WhatsApp", popularity: 0),
        ]
        #expect(CommandRanking.ranked(candidates, query: "w", usage: usage) == ["whatsapp", "weather"])
    }
}

@Suite struct CommandBarShortcutTests {
    @Test func theDefaultIsCommandSpaceWhichTakesSpotlightsShortcut() {
        #expect(KeyShortcut.commandSpace.usesCommandSpace)
        #expect(!KeyShortcut.optionSpace.usesCommandSpace)
        #expect(!KeyShortcut(keyCode: 49, modifiers: (1 << 20) | (1 << 17), key: "Space").usesCommandSpace)
        #expect(!KeyShortcut(keyCode: 0, modifiers: 1 << 20, key: "A").usesCommandSpace)
    }
}
