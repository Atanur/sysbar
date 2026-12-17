import Foundation

/// Runs a program of the user's, with fixed arguments and no shell, and gives back what it printed.
/// Used to ask the user's own tools something, such as `claude -p "/usage"`. It has a time limit, is
/// read as it runs (so output longer than a pipe holds cannot stall it), and a program that does not
/// finish is killed.
public enum CommandRunner {
    public typealias Result = (status: Int32, output: String)

    /// Nil if the program could not be started or did not finish in time.
    public static func run(
        _ executable: URL, _ arguments: [String], directory: URL? = nil, environment: [String: String] = [:], timeout: TimeInterval
    ) async -> Result? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: runBlocking(executable, arguments, directory: directory, environment: environment, timeout: timeout))
            }
        }
    }

    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// How long the output may keep coming after the command itself has ended.
    private static let drainSeconds: TimeInterval = 2

    static func runBlocking(
        _ executable: URL, _ arguments: [String], directory: URL? = nil, environment: [String: String] = [:], timeout: TimeInterval
    ) -> Result? {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        }
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let collected = Collected()
        // One reader drains the pipe to its end while the command runs, so a command with more output
        // than a pipe holds still finishes, and nothing written just before it exits is lost.
        let readerDone = DispatchSemaphore(value: 0)
        let reader = pipe.fileHandleForReading
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch {
            return nil
        }
        DispatchQueue.global(qos: .utility).async {
            collected.append(reader.readDataToEndOfFile())
            readerDone.signal()
        }
        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            // One that ignores the polite request is ended.
            if finished.wait(timeout: .now() + 2) != .success { kill(process.processIdentifier, SIGKILL) }
            return nil
        }
        // A child the command left running may still hold the pipe open; do not wait on it for long.
        _ = readerDone.wait(timeout: .now() + Self.drainSeconds)
        return (process.terminationStatus, collected.text)
    }

    // MARK: Finding a program

    /// Where a program is: in the folders given, which are where such tools usually are (a menu bar
    /// app does not get the shell's PATH), and failing that where the user's login shell finds it.
    public static func locate(_ name: String, in folders: [String], loginShell: Bool) -> URL? {
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_" }) else { return nil }
        for folder in folders {
            let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        guard loginShell else { return nil }
        let result = runBlocking(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v \(name)"], timeout: 5)
        guard let result, result.status == 0,
              let line = result.output.split(whereSeparator: \.isNewline).last.map(String.init), line.hasPrefix("/"),
              FileManager.default.isExecutableFile(atPath: line) else { return nil }
        return URL(fileURLWithPath: line)
    }
}
