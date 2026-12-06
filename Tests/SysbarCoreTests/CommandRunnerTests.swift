import Foundation
import Testing
@testable import SysbarCore

@Suite struct CommandRunnerTests {
    @Test func outputAndStatusComeBack() async {
        let result = await CommandRunner.run(URL(fileURLWithPath: "/bin/echo"), ["hello", "there"], timeout: 5)
        #expect(result?.status == 0)
        #expect(result?.output == "hello there\n")
    }

    @Test func aFailingCommandReportsItsStatus() async {
        let result = await CommandRunner.run(URL(fileURLWithPath: "/usr/bin/false"), [], timeout: 5)
        #expect(result?.status == 1)
    }

    @Test func aCommandThatDoesNotFinishInTimeIsKilled() async {
        let started = Date()
        let result = await CommandRunner.run(URL(fileURLWithPath: "/bin/sleep"), ["30"], timeout: 0.4)
        #expect(result == nil)
        #expect(Date().timeIntervalSince(started) < 5)
    }

    @Test func aMissingProgramIsNothingNotACrash() async {
        let result = await CommandRunner.run(URL(fileURLWithPath: "/nonexistent/tool"), [], timeout: 1)
        #expect(result == nil)
    }

    @Test func itRunsInTheFolderItIsGiven() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("runner-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = await CommandRunner.run(URL(fileURLWithPath: "/bin/pwd"), [], directory: folder, timeout: 5)
        #expect(result?.output.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(folder.lastPathComponent) == true)
    }

    @Test func theEnvironmentCanBeAdded() async {
        let result = await CommandRunner.run(
            URL(fileURLWithPath: "/usr/bin/env"), [], environment: ["SYSBAR_PROBE": "yes"], timeout: 5
        )
        #expect(result?.output.contains("SYSBAR_PROBE=yes") == true)
    }

    @Test func largeOutputDoesNotBlockTheCommand() async {
        // More than a pipe holds: it only finishes if the output is read while it runs.
        let result = await CommandRunner.run(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "yes aaaaaaaaaaaaaaaaaaaa | head -c 400000"], timeout: 10
        )
        #expect(result?.output.utf8.count == 400_000)
    }

    @Test func programsAreFoundInTheUsualPlacesAndThenTheLoginShell() {
        let found = CommandRunner.locate("sh", in: ["/nonexistent", "/bin"], loginShell: false)
        #expect(found?.path == "/bin/sh")
        #expect(CommandRunner.locate("definitely-not-a-program", in: ["/bin"], loginShell: false) == nil)
        // Through the login shell: `zsh -lc 'command -v ls'` finds ls without being told where.
        #expect(CommandRunner.locate("ls", in: [], loginShell: true)?.lastPathComponent == "ls")
    }
}
