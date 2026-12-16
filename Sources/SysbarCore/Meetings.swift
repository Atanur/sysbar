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

/// When a recording has gone quiet for long enough to ask whether the call is over: neither side has
/// made a sound for a few minutes. A call left running in the background ends this way when its app
/// keeps the microphone after the call, as a browser tab or a call app's window can.
public struct MeetingQuiet: Sendable {
    public static let askAfter: TimeInterval = 180

    private var since: Date

    public init(since: Date) { self.since = since }

    /// A sound at `date`, or the answer that the call goes on, starts the wait again.
    public mutating func reset(at date: Date) { since = max(since, date) }

    /// True once nothing has been heard for `askAfter` up to `now`.
    public func isLong(at now: Date) -> Bool { now.timeIntervalSince(since) >= Self.askAfter }
}

/// How far writing a call down has come, over both sides, each weighed by its length: the speech
/// model reports each side on its own, from 0 to 1.
public enum MeetingProgress {
    /// The whole, when `fraction` of side `side` is done and the sides before it are.
    public static func overall(lengths: [Int], side: Int, fraction: Double) -> Double {
        let total = lengths.reduce(0, +)
        guard total > 0, lengths.indices.contains(side) else { return 0 }
        let before = lengths[..<side].reduce(0, +)
        let done = Double(before) + Double(lengths[side]) * min(1, max(0, fraction))
        return min(1, done / Double(total))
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

    /// Whether `a` was said before `b`; at the same moment, your own line comes first.
    private static func saidEarlier(_ a: MeetingLine, _ b: MeetingLine) -> Bool {
        if a.start != b.start { return a.start < b.start }
        let aIsMine: Bool = a.speaker == .me
        let bIsMine: Bool = b.speaker == .me
        return aIsMine && !bIsMine
    }

    /// The lines of both sides in the order they were said; consecutive pieces by the same speaker,
    /// close enough in time, are joined. Empty pieces are dropped.
    public static func merged(_ me: [MeetingLine], _ others: [MeetingLine]) -> [MeetingLine] {
        let trimmed: [MeetingLine] = (me + others).map { line in
            var line = line
            line.text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return line
        }
        let all: [MeetingLine] = trimmed
            .filter { !$0.text.isEmpty }
            .sorted(by: saidEarlier)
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
