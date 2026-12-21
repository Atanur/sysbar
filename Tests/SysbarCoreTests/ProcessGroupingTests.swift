import Testing
@testable import SysbarCore

@Suite struct ProcessGroupingTests {
    private func process(_ pid: Int32, _ path: String, cpu: Double = 0, memory: UInt64 = 0) -> RunningProcess {
        RunningProcess(
            pid: pid, cpu: cpu, memory: memory,
            name: path.split(separator: "/").last.map(String.init) ?? path, path: path
        )
    }

    private let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    private let helper = "/Applications/Google Chrome.app/Contents/Frameworks/X.framework/Helpers/"
        + "Google Chrome Helper.app/Contents/MacOS/Google Chrome Helper"

    @Test func findsTheOutermostAppBundle() {
        #expect(AppGrouping.bundlePath(inExecutablePath: helper) == "/Applications/Google Chrome.app")
        #expect(AppGrouping.bundlePath(inExecutablePath: "/usr/local/bin/node") == nil)
        #expect(AppGrouping.bundlePath(inExecutablePath: "") == nil)
    }

    @Test func foldsHelpersIntoTheirAppAndAddsThemUp() {
        let entries = ProcessEntry.list(
            [process(10, chrome, cpu: 5, memory: 100), process(11, helper, cpu: 7, memory: 50)], view: .apps
        )
        #expect(entries.count == 1)
        #expect(entries[0].id == "/Applications/Google Chrome.app")
        #expect(entries[0].name == "Google Chrome")
        #expect(entries[0].appPath == "/Applications/Google Chrome.app")
        #expect(entries[0].path == "/Applications/Google Chrome.app")
        #expect(entries[0].isAppGroup)
        #expect(entries[0].pids == [10, 11])
        #expect(entries[0].memberNames == ["Google Chrome", "Google Chrome Helper"])
        #expect(entries[0].cpu == 12)
        #expect(entries[0].memory == 150)
    }

    @Test func keepsProcessesOutsideABundleOnTheirOwnRows() {
        let entries = ProcessEntry.list(
            [process(1, "/usr/local/bin/node"), process(2, "/usr/local/bin/node")], view: .apps
        )
        #expect(entries.map(\.pids).sorted { $0[0] < $1[0] } == [[1], [2]])
        #expect(entries.allSatisfy { !$0.isAppGroup && $0.name == "node" && $0.path == "/usr/local/bin/node" })
        #expect(Set(entries.map(\.id)) == ["1", "2"])
    }

    @Test func keepsScriptsOfAFrameworkInterpreterOnTheirOwnRows() {
        let python = "/opt/homebrew/Frameworks/Python.framework/Versions/3.15/Resources/Python.app/Contents/MacOS/Python"
        let entries = ProcessEntry.list([process(1, python), process(2, python)], view: .apps)
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { !$0.isAppGroup })
    }

    @Test func neverMergesAppsOfTheSameNameAtDifferentPaths() {
        let entries = ProcessEntry.list(
            [
                process(1, "/Applications/Tool.app/Contents/MacOS/Tool"),
                process(2, "/Users/me/build/Tool.app/Contents/MacOS/Tool"),
            ], view: .apps
        )
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.name == "Tool" && $0.pids.count == 1 })
    }

    @Test func listsEveryProcessInTheProcessesView() {
        let entries = ProcessEntry.list([process(10, chrome), process(11, helper)], view: .processes)
        #expect(entries.map(\.name) == ["Google Chrome", "Google Chrome Helper"])
        #expect(entries.allSatisfy { !$0.isAppGroup && $0.appPath == "/Applications/Google Chrome.app" })
        #expect(entries[1].path == helper)
    }

    @Test func aGroupWithASystemProcessIsSystem() {
        let entries = ProcessEntry.list(
            [
                process(1, "/S/loginwindow.app/Contents/MacOS/loginwindow"),
                process(2, "/S/loginwindow.app/Contents/MacOS/agent"),
            ], view: .apps
        )
        #expect(entries.count == 1)
        #expect(entries[0].isSystem)
    }

    @Test func sortsGroupsByTheirTotals() {
        let processes = [
            process(10, chrome, cpu: 4, memory: 300),
            process(11, helper, cpu: 4, memory: 300),
            process(20, "/usr/bin/busy", cpu: 6, memory: 100),
            process(30, "/usr/bin/large", cpu: 1, memory: 500),
        ]
        let entries = ProcessEntry.list(processes, view: .apps)
        #expect(entries.sorted(by: .cpu).map(\.name) == ["Google Chrome", "busy", "large"])
        #expect(entries.sorted(by: .memory).map(\.name) == ["Google Chrome", "large", "busy"])
    }

    @Test func moreThanOneProcessAlwaysAsks() {
        #expect(ProcessPolicy.requiresConfirmation(members: ["Safari", "Safari Web Content"], force: true))
        #expect(ProcessPolicy.requiresConfirmation(members: ["Safari"], force: false))
        #expect(!ProcessPolicy.requiresConfirmation(members: ["Safari"], force: true))
        #expect(ProcessPolicy.requiresConfirmation(members: ["loginwindow"], force: true))
    }
}
