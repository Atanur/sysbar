import Foundation

/// The apps calls are made in, recognised by the bundle identifier of the process that uses the
/// microphone. Browsers count too, for calls in a tab such as Google Meet.
public enum MeetingApps {
    /// Bundle identifiers, or their start for apps whose helpers record (a browser's tab runs in a
    /// helper such as com.google.Chrome.helper), with the name to show.
    private static let known: [(prefix: String, name: String)] = [
        ("us.zoom.xos", "Zoom"),
        ("com.microsoft.teams", "Microsoft Teams"),
        ("com.microsoft.teams2", "Microsoft Teams"),
        ("Cisco-Systems.Spark", "Webex"),
        ("com.cisco.webexmeetingsapp", "Webex"),
        ("com.apple.FaceTime", "FaceTime"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.hnc.Discord", "Discord"),
        ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("ru.keepcoder.Telegram", "Telegram"),
        ("com.google.Chrome", "Google Chrome"),
        ("company.thebrowser.Browser", "Arc"),
        ("com.microsoft.edgemac", "Microsoft Edge"),
        ("com.brave.Browser", "Brave"),
        ("org.mozilla.firefox", "Firefox"),
        ("com.apple.Safari", "Safari"),
        // Safari's tabs reach the microphone through WebKit's own processes.
        ("com.apple.WebKit", "Safari"),
    ]

    /// The call app a process belongs to, by its bundle identifier; nil for anything else.
    public static func name(forProcess bundle: String) -> String? {
        known.first { bundle == $0.prefix || bundle.hasPrefix($0.prefix + ".") }?.name
    }
}

/// When a call is over: the app has stopped using the microphone for a while, as muting does not
/// stop it, but a short gap while devices change should not end a recording.
public struct MeetingEnd: Sendable {
    public static let quietSeconds: TimeInterval = 8

    private var silentSince: Date?

    public init() {}

    /// Notes whether the call app uses the microphone at `now`; true once it has not for long enough.
    public mutating func isOver(appUsesMicrophone: Bool, at now: Date) -> Bool {
        guard !appUsesMicrophone else {
            silentSince = nil
            return false
        }
        let since = silentSince ?? now
        silentSince = since
        return now.timeIntervalSince(since) >= Self.quietSeconds
    }
}

/// Who said a line: the Mac's own microphone, or what came out of its speakers from the call.
public enum MeetingSpeaker: String, Codable, Sendable {
    case me, others
}

/// One stretch of speech with its time from the start of the recording, in seconds.
public struct MeetingLine: Codable, Equatable, Sendable {
    public var speaker: MeetingSpeaker
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String

    public init(speaker: MeetingSpeaker, start: TimeInterval, end: TimeInterval, text: String) {
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
    }
}

/// Puts the two sides of a call together into one conversation.
public enum MeetingTranscript {
    /// How close two pieces by the same speaker have to be to read as one line.
    static let joinGap: TimeInterval = 2

    /// The lines of both sides in the order they were said; consecutive pieces by the same speaker,
    /// close enough in time, are joined. Empty pieces are dropped.
    public static func merged(_ me: [MeetingLine], _ others: [MeetingLine]) -> [MeetingLine] {
        let all = (me + others)
            .map { line in
                var line = line
                line.text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return line
            }
            .filter { !$0.text.isEmpty }
            .sorted { ($0.start, $0.speaker == .me ? 0 : 1) < ($1.start, $1.speaker == .me ? 0 : 1) }
        var result: [MeetingLine] = []
        for line in all {
            if var last = result.last, last.speaker == line.speaker, line.start - last.end <= joinGap {
                last.text += " " + line.text
                last.end = max(last.end, line.end)
                result[result.count - 1] = last
            } else {
                result.append(line)
            }
        }
        return result
    }

    /// How much of a line of yours must also be in what the others said at that moment for it to be
    /// the speakers heard by your microphone, not you.
    static let echoShare = 0.5
    /// How far apart in time the two may be.
    static let echoSlack: TimeInterval = 1.5

    /// Your lines without the ones your microphone picked up from the speakers: those that overlap a
    /// line of the others in time and share most of its words.
    public static func withoutEcho(_ me: [MeetingLine], others: [MeetingLine]) -> [MeetingLine] {
        me.filter { line in
            let words = Self.words(line.text)
            guard !words.isEmpty else { return false }
            let heard = others
                .filter { $0.start <= line.end + echoSlack && $0.end >= line.start - echoSlack }
                .reduce(into: Set<String>()) { $0.formUnion(Self.words($1.text)) }
            let shared = words.filter(heard.contains).count
            return Double(shared) / Double(words.count) < echoShare
        }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// "1:05" or "1:02:05", the time into the call.
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(Int(seconds.rounded(.down)), 0)
        let (hours, minutes, rest) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }

    /// The conversation as Markdown, with a heading, and each line marked with its time and speaker.
    public static func markdown(title: String, details: String, lines: [MeetingLine], me: String, others: String) -> String {
        var text = "# \(title)\n\n\(details)\n\n"
        for line in lines {
            text += "**\(clock(line.start)) \(line.speaker == .me ? me : others):** \(line.text)\n\n"
        }
        return text
    }
}
