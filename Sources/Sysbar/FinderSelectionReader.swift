import AppKit
import SysbarCore

/// Reads what Finder has selected, without blocking the command bar, for moving it into a folder.
@MainActor
enum FinderSelectionReader {
    private static let script = """
    tell application "Finder"
        set output to ""
        repeat with itemRef in (selection as alias list)
            set output to output & POSIX path of itemRef & linefeed
        end repeat
        return output
    end tell
    """

    static func read(completion: @escaping @MainActor ([URL]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            var text = ""
            do {
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus == 0 { text = String(data: data, encoding: .utf8) ?? "" }
            } catch {
                text = ""
            }
            let paths = FinderSelection.parse(text)
            let urls = paths.map { URL(fileURLWithPath: $0) }
            DispatchQueue.main.async {
                completion(urls)
            }
        }
    }
}
