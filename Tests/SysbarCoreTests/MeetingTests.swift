import Foundation
import Testing
@testable import SysbarCore

@Suite struct MeetingAppsTests {
    @Test func callAppsAndTheirHelpersAreRecognised() {
        #expect(MeetingApps.name(forProcess: "us.zoom.xos") == "Zoom")
        #expect(MeetingApps.name(forProcess: "com.google.Chrome.helper") == "Google Chrome")
        #expect(MeetingApps.name(forProcess: "com.microsoft.teams2") == "Microsoft Teams")
        #expect(MeetingApps.name(forProcess: "com.apple.WebKit.GPU") == "Safari")
        // An app whose name only starts the same is not taken for it.
        #expect(MeetingApps.name(forProcess: "com.google.Chromecast") == nil)
        #expect(MeetingApps.name(forProcess: "com.apple.Music") == nil)
    }
}

@Suite struct MeetingEndTests {
    @Test func aCallEndsOnlyAfterTheMicrophoneStaysOff() {
        var end = MeetingEnd()
        let start = Date(timeIntervalSince1970: 0)
        let steps: [(Bool, TimeInterval)] = [(true, 0), (false, 1), (false, 5), (true, 6), (false, 7), (false, 7 + MeetingEnd.quietSeconds)]
        let over = steps.map { end.isOver(appUsesMicrophone: $0.0, at: start.addingTimeInterval($0.1)) }
        // Back on at 6 starts the wait again, so only the last step ends the call.
        #expect(over == [false, false, false, false, false, true])
    }
}

@Suite struct MeetingQuietTests {
    @Test func askingWaitsForMinutesOfSilenceAndASoundStartsAgain() {
        let start = Date(timeIntervalSince1970: 0)
        var quiet = MeetingQuiet(since: start)
        #expect(!quiet.isLong(at: start.addingTimeInterval(MeetingQuiet.askAfter - 1)))
        #expect(quiet.isLong(at: start.addingTimeInterval(MeetingQuiet.askAfter)))
        quiet.reset(at: start.addingTimeInterval(100))
        #expect(!quiet.isLong(at: start.addingTimeInterval(MeetingQuiet.askAfter)))
        // An older sound does not move the wait back.
        quiet.reset(at: start)
        #expect(quiet.isLong(at: start.addingTimeInterval(100 + MeetingQuiet.askAfter)))
    }
}

@Suite struct MeetingProgressTests {
    @Test func eachSideCountsByItsLength() {
        #expect(MeetingProgress.overall(lengths: [100, 300], side: 0, fraction: 0.5) == 0.125)
        #expect(MeetingProgress.overall(lengths: [100, 300], side: 1, fraction: 0) == 0.25)
        #expect(MeetingProgress.overall(lengths: [100, 300], side: 1, fraction: 1) == 1)
        #expect(MeetingProgress.overall(lengths: [100, 300], side: 1, fraction: 7) == 1)
        #expect(MeetingProgress.overall(lengths: [0, 0], side: 0, fraction: 0.5) == 0)
        #expect(MeetingProgress.overall(lengths: [100], side: 3, fraction: 0.5) == 0)
    }
}

@Suite struct MeetingTranscriptTests {
    @Test func bothSidesInterleaveByTimeAndRunsJoin() {
        let me = [
            MeetingLine(speaker: .me, start: 0, end: 3, text: "Hi everyone."),
            MeetingLine(speaker: .me, start: 3.5, end: 6, text: " Can you hear me? "),
            MeetingLine(speaker: .me, start: 20, end: 22, text: "Great."),
        ]
        let others = [
            MeetingLine(speaker: .others, start: 8, end: 12, text: "Yes, loud and clear."),
            MeetingLine(speaker: .others, start: 13, end: 14, text: ""),
        ]
        let lines = MeetingTranscript.merged(me, others)
        #expect(lines.map(\.speaker) == [.me, .others, .me])
        #expect(lines[0].text == "Hi everyone. Can you hear me?")
        #expect(lines[0].end == 6)
    }

    @Test func linesSaidAtTheSameMomentPutYoursFirst() {
        let me = [MeetingLine(speaker: .me, start: 5, end: 6, text: "Mine.")]
        let others = [
            MeetingLine(speaker: .others, start: 5, end: 7, text: "Theirs."),
            MeetingLine(speaker: .others, start: 1, end: 2, text: "Earlier."),
        ]
        #expect(MeetingTranscript.merged(me, others).map(\.text) == ["Earlier.", "Mine.", "Theirs."])
    }

    @Test func whatTheMicrophoneHeardFromTheSpeakersIsDropped() {
        let others = [MeetingLine(speaker: .others, start: 3, end: 6, text: "Sesle yazma, konuştuğum cümleleri yapıştıracak.")]
        let me = [
            MeetingLine(speaker: .me, start: 3.4, end: 6.2, text: "Sesle yazma konuştuğum cümleleri yapıştıracak"),
            MeetingLine(speaker: .me, start: 4, end: 5, text: "Ben de katılıyorum."),
            MeetingLine(speaker: .me, start: 20, end: 22, text: "Sesle yazma güzel."),
        ]
        #expect(MeetingTranscript.withoutEcho(me, others: others).map(\.text) == ["Ben de katılıyorum.", "Sesle yazma güzel."])
    }

    @Test func timesReadLikeAClock() {
        #expect(MeetingTranscript.clock(65.9) == "1:05")
        #expect(MeetingTranscript.clock(3725) == "1:02:05")
    }

    @Test func theTranscriptMarksTimeAndSpeaker() {
        let text = MeetingTranscript.markdown(
            title: "Zoom call", details: "3 Dec 2026",
            lines: [MeetingLine(speaker: .others, start: 61, end: 62, text: "Hello")], me: "Me", others: "Others"
        )
        #expect(text.contains("**1:01 Others:** Hello"))
        #expect(text.hasPrefix("# Zoom call"))
    }
}
