import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusController: StatusController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        statusController = StatusController()
        if CommandLine.arguments.contains("--open-popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.statusController?.openPopoverForTesting()
            }
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--popover-cycles"),
           flag + 1 < CommandLine.arguments.count, let cycles = Int(CommandLine.arguments[flag + 1]) {
            statusController?.cyclePopoverForTesting(times: cycles)
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--settings-cycles"),
           flag + 1 < CommandLine.arguments.count, let cycles = Int(CommandLine.arguments[flag + 1]) {
            statusController?.cycleSettingsForTesting(times: cycles)
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--dictation-test"), flag + 2 < CommandLine.arguments.count {
            statusController?.dictationTest(model: CommandLine.arguments[flag + 1], wav: CommandLine.arguments[flag + 2])
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--meeting-prompt"), flag + 1 < CommandLine.arguments.count {
            let app = CommandLine.arguments[flag + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.statusController?.meetingPromptTest(app: app, over: false) }
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--meeting-over-prompt"), flag + 1 < CommandLine.arguments.count {
            let app = CommandLine.arguments[flag + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.statusController?.meetingPromptTest(app: app, over: true) }
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--meeting-test"), flag + 1 < CommandLine.arguments.count,
           let seconds = Double(CommandLine.arguments[flag + 1]) {
            statusController?.meetingTest(seconds: seconds)
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--settings-page"), flag + 1 < CommandLine.arguments.count {
            statusController?.openSettingsForTesting(named: CommandLine.arguments[flag + 1])
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--command-bar-test"), flag + 1 < CommandLine.arguments.count {
            let query = CommandLine.arguments[flag + 1]
            let runs = CommandLine.arguments.contains("--command-bar-run")
            let actions = CommandLine.arguments.contains("--command-bar-actions")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.statusController?.commandBarTest(query: query, run: runs, actions: actions)
            }
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--open-tab"), flag + 1 < CommandLine.arguments.count {
            statusController?.openTabForTesting(CommandLine.arguments[flag + 1])
        }
        if CommandLine.arguments.contains("--fan-test") {
            statusController?.fanTest()
        }
        if CommandLine.arguments.contains("--update-now") {
            statusController?.updateNowForTesting()
        }
    }
}
