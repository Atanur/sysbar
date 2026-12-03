import AppKit
import CoreAudio
import SysbarCore

/// Meetings: when a call app starts using the microphone, Sysbar asks whether to record the call.
/// If so, it records both sides, the microphone as you and what the Mac plays as the others, until
/// the app lets go of the microphone; then it writes the call down on this Mac with the Dictation
/// model, as a transcript that says who spoke when.
@MainActor
final class MeetingController {
    /// How often the apps using the microphone are looked at.
    private static let pollInterval: TimeInterval = 2

    private let preferences: Preferences
    private let store = MeetingStore.shared
    private let onRecording: (Bool) -> Void
    private let prompt = MeetingPromptPanel()
    private let engine = WhisperEngine()

    private var timer: Timer?
    /// Calls already asked about, by app, until that app lets go of the microphone.
    private var answered: Set<String> = []
    private var asking: String?
    private var current: MeetingRecord?
    private var end = MeetingEnd()
    /// The recording ends by itself when the call app lets go of the microphone; one started by hand
    /// waits to be stopped.
    private var endsWithCall = false
    private var microphone: MeetingMicrophoneRecorder?
    private var systemAudio: AnyObject?

    var isRecording: Bool { current != nil }

    init(preferences: Preferences, onRecording: @escaping (Bool) -> Void) {
        self.preferences = preferences
        self.onRecording = onRecording
    }

    /// Starts or stops watching for calls to match Settings.
    func sync() {
        guard preferences.meetingsEnabled else {
            timer?.invalidate()
            timer = nil
            prompt.withdraw()
            asking = nil
            if isRecording { stop() }
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// For testing: asks about a call in `app` as if one had started.
    func askForTesting(app: String) {
        prompt.ask(app: app, background: preferences.notchBackground) { [weak self] record in if record { self?.start(app: app) } }
    }

    func appWillTerminate() {
        if isRecording { stop(transcribe: false) }
        engine.shutDown()
    }

    // MARK: Watching

    private func poll() {
        let apps = Set(AudioProcesses.bundlesUsingMicrophone().compactMap(MeetingApps.name(forProcess:)))
        answered.formIntersection(apps)
        if let current {
            if endsWithCall, end.isOver(appUsesMicrophone: apps.contains(current.app), at: Date()) { stop() }
            return
        }
        if let asking, !apps.contains(asking) {
            prompt.withdraw()
            self.asking = nil
        }
        guard asking == nil, let app = apps.subtracting(answered).sorted().first else { return }
        asking = app
        prompt.ask(app: app, background: preferences.notchBackground) { [weak self] record in
            guard let self else { return }
            self.asking = nil
            self.answered.insert(app)
            if record { self.start(app: app, endsWithCall: true) }
        }
    }

    // MARK: Recording

    /// Records a call in `app`, from the prompt or by hand.
    func start(app: String, endsWithCall: Bool = false) {
        guard !isRecording else { return }
        do {
            var record = try store.create(app: app)
            // Both sides count their time from the same moment, so the transcript can interleave them.
            let start = AudioGetCurrentHostTime()
            let me = try MeetingAudioFile(url: store.audio(record.id, .me), start: start)
            let microphone = MeetingMicrophoneRecorder()
            try microphone.start(into: me)
            self.microphone = microphone
            if #available(macOS 14.2, *) {
                let others = try MeetingAudioFile(url: store.audio(record.id, .others), start: start)
                let recorder = SystemAudioRecorder()
                do {
                    try recorder.start(into: others)
                    systemAudio = recorder
                } catch {
                    record.note = L("The others could not be recorded: allow System Audio Recording for Sysbar.")
                }
            } else {
                record.note = L("Recording the others needs macOS 14.2 or later.")
            }
            try store.save(record)
            current = record
            end = MeetingEnd()
            self.endsWithCall = endsWithCall
            onRecording(true)
        } catch {
            microphone?.stop()
            microphone = nil
            NSSound.beep()
        }
    }

    /// Ends the recording and, unless told not to, writes the call down.
    func stop(transcribe: Bool = true) {
        guard var record = current else { return }
        microphone?.stop()
        microphone = nil
        if #available(macOS 14.2, *) { (systemAudio as? SystemAudioRecorder)?.stop() }
        systemAudio = nil
        current = nil
        onRecording(false)
        record.ended = Date()
        record.status = transcribe ? .transcribing : .failed
        if !transcribe { record.note = L("Sysbar quit before the call was written down.") }
        try? store.save(record)
        if transcribe { Task { await self.transcribe(record) } }
    }

    // MARK: Writing down

    private func transcribe(_ record: MeetingRecord) async {
        var record = record
        guard let model = DictationCatalog.model(id: preferences.dictationModel), DictationModelStore.shared.isInstalled(model) else {
            record.status = .failed
            record.note = L("Download a speech model in Settings › Dictation, then try again.")
            try? store.save(record)
            return
        }
        let language = preferences.dictationLanguage.isEmpty ? nil : preferences.dictationLanguage
        let prompt = DictationText.prompt(for: preferences.dictationWords)
        let meURL = store.audio(record.id, .me), othersURL = store.audio(record.id, .others)
        do {
            try await engine.load(DictationModelStore.shared.url(for: model).path)
            var sides: [MeetingSpeaker: [MeetingLine]] = [:]
            for (speaker, url) in [(MeetingSpeaker.me, meURL), (.others, othersURL)] {
                let samples = await Task.detached { MeetingStore.samples(at: url) }.value
                guard !DictationText.isSilent(samples) else { continue }
                sides[speaker] = try await engine.segments(samples, language: language, prompt: prompt).map {
                    MeetingLine(speaker: speaker, start: $0.start, end: $0.end,
                                text: DictationText.applying(preferences.dictationReplacements, to: DictationText.cleaned($0.text)))
                }
            }
            engine.unload()
            let others = sides[.others] ?? []
            let lines = MeetingTranscript.merged(MeetingTranscript.withoutEcho(sides[.me] ?? [], others: others), others)
            let text = MeetingTranscript.markdown(
                title: L("%@ call", record.app), details: details(of: record), lines: lines, me: L("Me"), others: L("Others")
            )
            try text.write(to: store.transcript(record.id), atomically: true, encoding: .utf8)
            if !preferences.meetingsKeepAudio {
                try? FileManager.default.removeItem(at: meURL)
                try? FileManager.default.removeItem(at: othersURL)
            }
            record.status = .done
        } catch {
            engine.unload()
            record.status = .failed
            record.note = L("The recording could not be written down.")
        }
        try? store.save(record)
    }

    /// The date, the time and how long the call took, for the top of the transcript.
    private func details(of record: MeetingRecord) -> String {
        let date = record.started.formatted(date: .long, time: .shortened)
        guard let duration = record.duration else { return date }
        return "\(date) · \(MeetingTranscript.clock(duration))"
    }
}
