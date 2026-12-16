import AppKit
import CoreAudio
import SysbarCore

/// What Meetings is doing, which the glyph by the notch and the menu bar item show.
enum MeetingActivity: Equatable {
    /// A call is being recorded.
    case recording(app: String)
    /// A call is being written down, `progress` of the way, from 0 to 1.
    case writing(app: String, progress: Double)
    /// A call was just written down; a click opens its transcript.
    case ready(id: String, app: String)
}

/// Meetings: when a call app starts using the microphone, Sysbar asks whether to record the call.
/// If so, it records both sides, the microphone as you and what the Mac plays as the others, until
/// the call ends; then it writes the call down on this Mac with the Dictation model, as a transcript
/// that says who spoke when. Calls are written down one at a time, in the order they ended.
///
/// A call ends when its app lets go of the microphone or quits. As an app can keep the microphone
/// after the call (a browser tab, a call app's window), Sysbar also asks whether the call is over
/// once nothing has been heard for a few minutes. What it saw goes to the call's events.log.
@MainActor
final class MeetingController {
    /// How often the apps using the microphone are looked at.
    private static let pollInterval: TimeInterval = 2
    /// How long the glyph says a call is written down.
    private static let readyTime: Duration = .seconds(20)

    private let preferences: Preferences
    private let store = MeetingStore.shared
    private let onActivity: (MeetingActivity?) -> Void
    private let prompt = MeetingPromptPanel()
    private let engine = WhisperEngine()

    private var timer: Timer?
    /// Calls already asked about, by app, until that app lets go of the microphone.
    private var answered: Set<String> = []
    private var asking: String?

    private var current: MeetingRecord?
    private var end = MeetingEnd()
    private var quiet = MeetingQuiet(since: Date())
    /// The recording ends by itself when the call app lets go of the microphone or quits; one started
    /// by hand waits to be stopped, or for the answer that the call is over.
    private var endsWithCall = false
    private var microphone: MeetingMicrophoneRecorder?
    private var systemAudio: AnyObject?
    private var sides: [MeetingAudioFile] = []
    /// The processes last logged as using the microphone.
    private var microphoneUsers: Set<String>?

    /// Calls waiting to be written down, oldest first, and the one being written down.
    private var waiting: [MeetingRecord] = []
    private var writing: MeetingRecord?
    private var ready: MeetingRecord?
    private var readyExpiry: Task<Void, Never>?
    /// Calls left unwritten when Sysbar last quit are picked up once, when Meetings first runs.
    private var resumed = false

    private(set) var activity: MeetingActivity? {
        didSet { if activity != oldValue { onActivity(activity) } }
    }

    var isRecording: Bool { current != nil }

    init(preferences: Preferences, onActivity: @escaping (MeetingActivity?) -> Void) {
        self.preferences = preferences
        self.onActivity = onActivity
    }

    /// Starts or stops watching for calls to match Settings.
    func sync() {
        guard preferences.meetingsEnabled else {
            timer?.invalidate()
            timer = nil
            prompt.withdraw()
            asking = nil
            if isRecording { stop(because: "Meetings was turned off") }
            return
        }
        if !resumed {
            resumed = true
            resumeUnfinished()
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// For testing: asks whether to record a call in `app`, or with `over`, whether it is over.
    func askForTesting(app: String, over: Bool) {
        let question: MeetingQuestion = over ? .over(app: app) : .record(app: app)
        prompt.ask(question, background: preferences.notchBackground) { [weak self] yes in
            if yes, !over { self?.start(app: app) }
        }
    }

    /// Opens the transcript of the call just written down.
    func openReady() {
        guard let ready else { return }
        NSWorkspace.shared.open(store.transcript(ready.id))
        clearReady()
    }

    func appWillTerminate() {
        // A call still being recorded is written down when Sysbar opens again.
        if var record = finishRecording(because: "Sysbar quit") {
            record.status = .transcribing
            try? store.save(record)
        }
        engine.shutDown()
    }

    // MARK: Watching

    private func poll() {
        let users = AudioProcesses.bundlesUsingMicrophone()
        let apps = Set(users.compactMap(MeetingApps.name(forProcess:)))
        answered.formIntersection(apps)
        if let current { return watch(current, users: users, apps: apps) }
        if let asking, !apps.contains(asking) {
            prompt.withdraw()
            self.asking = nil
        }
        guard asking == nil, let app = apps.subtracting(answered).sorted().first else { return }
        asking = app
        prompt.ask(.record(app: app), background: preferences.notchBackground) { [weak self] record in
            guard let self else { return }
            self.asking = nil
            self.answered.insert(app)
            if record { self.start(app: app, endsWithCall: true) }
        }
    }

    /// Looks for the end of the call being recorded.
    private func watch(_ record: MeetingRecord, users: Set<String>, apps: Set<String>) {
        if users != microphoneUsers {
            microphoneUsers = users
            store.log(record.id, "Microphone in use by: " + (users.isEmpty ? "nothing" : users.sorted().joined(separator: ", ")))
        }
        let now = Date()
        if endsWithCall {
            if !Self.isRunning(record.app) { return stop(because: "\(record.app) quit") }
            if end.isOver(appUsesMicrophone: apps.contains(record.app), at: now) {
                return stop(because: "\(record.app) let go of the microphone")
            }
        }
        if let sound = sides.compactMap(\.lastSound).max() { quiet.reset(at: sound) }
        if quiet.isLong(at: now) {
            guard !prompt.isAsking else { return }
            store.log(record.id, "Nothing heard for \(Int(MeetingQuiet.askAfter)) seconds: asking whether the call is over")
            prompt.ask(.over(app: record.app), background: preferences.notchBackground) { [weak self] over in
                guard let self, self.current?.id == record.id else { return }
                if over { return self.stop(because: "the call is over, by the answer or no answer") }
                self.store.log(record.id, "The call goes on")
                self.quiet.reset(at: Date())
            }
        } else if prompt.isAsking {
            prompt.withdraw()
            store.log(record.id, "Heard again: the question is withdrawn")
        }
    }

    /// Whether an app the call could be in, by the name Meetings shows, is still open.
    private static func isRunning(_ app: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier.flatMap(MeetingApps.name(forProcess:)) == app }
    }

    // MARK: Recording

    /// Records a call in `app`, from the prompt or by hand.
    func start(app: String, endsWithCall: Bool = false) {
        guard !isRecording else { return }
        prompt.withdraw()
        asking = nil
        do {
            var record = try store.create(app: app)
            // Both sides count their time from the same moment, so the transcript can interleave them.
            let start = AudioGetCurrentHostTime()
            let me = try MeetingAudioFile(url: store.audio(record.id, .me), start: start)
            let microphone = MeetingMicrophoneRecorder()
            try microphone.start(into: me)
            self.microphone = microphone
            sides = [me]
            if #available(macOS 14.2, *) {
                let others = try MeetingAudioFile(url: store.audio(record.id, .others), start: start)
                let recorder = SystemAudioRecorder()
                do {
                    try recorder.start(into: others)
                    systemAudio = recorder
                    sides.append(others)
                } catch {
                    record.note = L("The others could not be recorded: allow System Audio Recording for Sysbar.")
                }
            } else {
                record.note = L("Recording the others needs macOS 14.2 or later.")
            }
            try store.save(record)
            store.log(record.id, "Recording started " + (endsWithCall ? "from the question; it ends with the call" : "by hand"))
            if let note = record.note { store.log(record.id, note) }
            current = record
            end = MeetingEnd()
            quiet = MeetingQuiet(since: Date())
            microphoneUsers = nil
            self.endsWithCall = endsWithCall
            refreshActivity()
        } catch {
            microphone?.stop()
            microphone = nil
            sides = []
            NSSound.beep()
        }
    }

    /// Ends the recording and puts the call in line to be written down.
    func stop(because reason: String = "Stopped by hand") {
        guard var record = finishRecording(because: reason) else { return }
        record.status = .transcribing
        try? store.save(record)
        enqueue(record)
    }

    /// Stops both sides and returns the call that was being recorded, ended now.
    private func finishRecording(because reason: String) -> MeetingRecord? {
        guard var record = current else { return nil }
        microphone?.stop()
        microphone = nil
        if #available(macOS 14.2, *) { (systemAudio as? SystemAudioRecorder)?.stop() }
        systemAudio = nil
        sides = []
        prompt.withdraw()
        current = nil
        record.ended = Date()
        store.log(record.id, "Recording stopped: \(reason)")
        refreshActivity()
        return record
    }

    /// Calls Sysbar quit before writing down are written down now; one it was recording when it
    /// stopped without quitting has no proper end, and is marked so.
    private func resumeUnfinished() {
        for record in store.meetings.reversed() {
            switch record.status {
            case .transcribing:
                store.log(record.id, "Picked up again after Sysbar opened")
                enqueue(record)
            case .recording:
                var record = record
                record.status = .failed
                record.note = L("Sysbar stopped while recording.")
                try? store.save(record)
            case .done, .failed:
                break
            }
        }
    }

    // MARK: Writing down

    private func enqueue(_ record: MeetingRecord) {
        waiting.append(record)
        writeNext()
    }

    private func writeNext() {
        guard writing == nil else { return }
        guard !waiting.isEmpty else {
            engine.unload()
            return refreshActivity()
        }
        let record = waiting.removeFirst()
        writing = record
        refreshActivity()
        Task {
            await self.transcribe(record)
            self.writing = nil
            self.writeNext()
        }
    }

    private func transcribe(_ record: MeetingRecord) async {
        var record = record
        store.log(record.id, "Writing down started")
        guard let model = DictationCatalog.model(id: preferences.dictationModel), DictationModelStore.shared.isInstalled(model) else {
            return finish(record, failure: L("Download a speech model on the Dictation page in Settings › Extensions, then try again."))
        }
        let language = preferences.dictationLanguage.isEmpty ? nil : preferences.dictationLanguage
        let prompt = DictationText.prompt(for: preferences.dictationWords)
        let speakers: [MeetingSpeaker] = [.me, .others]
        let urls = speakers.map { store.audio(record.id, $0) }
        let lengths = await Task.detached { urls.map(MeetingStore.length(at:)) }.value
        do {
            try await engine.load(DictationModelStore.shared.url(for: model).path)
            var lines: [MeetingSpeaker: [MeetingLine]] = [:]
            for (side, speaker) in speakers.enumerated() {
                let url = urls[side]
                let samples = await Task.detached { MeetingStore.samples(at: url) }.value
                guard !DictationText.isSilent(samples) else { continue }
                let id = record.id
                let report: (Double) -> Void = { [weak self] fraction in
                    let overall = MeetingProgress.overall(lengths: lengths, side: side, fraction: fraction)
                    DispatchQueue.main.async { self?.show(progress: overall, of: id) }
                }
                lines[speaker] = try await engine.segments(samples, language: language, prompt: prompt, progress: report).map {
                    MeetingLine(speaker: speaker, start: $0.start, end: $0.end,
                                text: DictationText.applying(preferences.dictationReplacements, to: DictationText.cleaned($0.text)))
                }
            }
            let others = lines[.others] ?? []
            let merged = MeetingTranscript.merged(MeetingTranscript.withoutEcho(lines[.me] ?? [], others: others), others)
            let text = MeetingTranscript.markdown(
                title: L("%@ call", record.app), details: details(of: record), lines: merged, me: L("Me"), others: L("Others")
            )
            try text.write(to: store.transcript(record.id), atomically: true, encoding: .utf8)
            if !preferences.meetingsKeepAudio { urls.forEach { try? FileManager.default.removeItem(at: $0) } }
            record.status = .done
            finish(record, failure: nil)
            showReady(record)
        } catch {
            // Quitting stops the model mid-call; the call is written down when Sysbar opens again.
            if engine.isStopping { return }
            store.log(record.id, "Writing down failed: \(error)")
            finish(record, failure: L("The recording could not be written down."))
        }
    }

    /// Saves how writing `record` down went: done, or failed with `failure` as its note.
    private func finish(_ record: MeetingRecord, failure: String?) {
        var record = record
        if let failure {
            record.status = .failed
            record.note = failure
        }
        store.log(record.id, failure.map { "Not written down: \($0)" } ?? "Written down")
        store.progress[record.id] = nil
        try? store.save(record)
    }

    /// Shows how far writing a call down has come, in whole percents.
    private func show(progress: Double, of id: String) {
        guard writing?.id == id else { return }
        let rounded = (progress * 100).rounded(.down) / 100
        guard store.progress[id] != rounded else { return }
        store.progress[id] = rounded
        refreshActivity()
    }

    private func showReady(_ record: MeetingRecord) {
        ready = record
        readyExpiry?.cancel()
        readyExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.readyTime)
            guard !Task.isCancelled else { return }
            self?.clearReady()
        }
        refreshActivity()
    }

    private func clearReady() {
        readyExpiry?.cancel()
        ready = nil
        refreshActivity()
    }

    /// Recording comes first, then writing down, then a call just written down.
    private func refreshActivity() {
        if let current {
            activity = .recording(app: current.app)
        } else if let writing {
            activity = .writing(app: writing.app, progress: store.progress[writing.id] ?? 0)
        } else if let ready {
            activity = .ready(id: ready.id, app: ready.app)
        } else {
            activity = nil
        }
    }

    /// The date, the time and how long the call took, for the top of the transcript.
    private func details(of record: MeetingRecord) -> String {
        let date = record.started.formatted(date: .long, time: .shortened)
        guard let duration = record.duration else { return date }
        return "\(date) · \(MeetingTranscript.clock(duration))"
    }
}
