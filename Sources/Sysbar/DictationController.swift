import AppKit
import ApplicationServices
import SysbarCore

/// What the island shows of Dictation: the microphone's level while recording, then a wait while the
/// words are worked out.
enum DictationIndicator: Equatable {
    case recording(level: Float)
    case transcribing
}

/// Dictation: holding the shortcut (or pressing it once, in toggle mode) records the microphone; letting
/// go turns the recording into text with the chosen model, on this Mac, and types it into the text field
/// in front, or leaves it on the clipboard when there is none. Escape gives up on a recording.
@MainActor
final class DictationController {
    /// Shorter than this is a slip of the finger, not speech.
    private static let shortest: TimeInterval = 0.3
    /// How long the model stays in memory after the last use.
    private static let keepLoaded: Duration = .seconds(300)
    /// How long a pasted dictation stays on the clipboard before what was there is put back.
    private static let restoreDelay: Duration = .milliseconds(400)
    private static let escapeKey: UInt16 = 53
    /// Long enough for the start sound to be heard before the volume drops.
    private static let soundGap: Duration = .milliseconds(180)
    private static let vKey: CGKeyCode = 9

    private let preferences: Preferences
    let models: DictationModelStore
    private let engine = WhisperEngine()
    private let recorder = DictationRecorder()
    private let onIndicator: (DictationIndicator?) -> Void
    private let onNeedsSetup: () -> Void

    private var running = false
    private var flagsMonitors: [Any] = []
    private var escapeMonitor: Any?
    /// Whether the shortcut's modifiers were held at the last change, so only a change starts or stops.
    private var wasHeld = false
    private var isRecording = false
    private var isTranscribing = false
    private var startedAt = Date.distantPast
    private var loading: Task<Void, Error>?
    /// The volume before recording turned it down, to give back after.
    private var savedVolume: Float?
    private var unloadTask: Task<Void, Never>?

    init(preferences: Preferences, models: DictationModelStore, onIndicator: @escaping (DictationIndicator?) -> Void,
         onNeedsSetup: @escaping () -> Void) {
        self.preferences = preferences
        self.models = models
        self.onIndicator = onIndicator
        self.onNeedsSetup = onNeedsSetup
    }

    /// The hot key to register for a shortcut with a key; modifiers alone are watched here instead.
    var hotKey: KeyShortcut? { preferences.dictationEnabled ? preferences.dictationTrigger.key : nil }

    /// Starts or stops watching the keys to match Settings.
    func sync() {
        let wanted = preferences.dictationEnabled
        if wanted != running {
            running = wanted
            if !wanted {
                cancel()
                unload()
            }
        }
        let watchesModifiers = wanted && preferences.dictationTrigger.key == nil
        if watchesModifiers, flagsMonitors.isEmpty {
            let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { self?.flagsChanged(event.modifierFlags) }
            }
            let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                MainActor.assumeIsolated { self?.flagsChanged(event.modifierFlags) }
                return event
            }
            flagsMonitors = [global, local].compactMap { $0 }
        } else if !watchesModifiers, !flagsMonitors.isEmpty {
            flagsMonitors.forEach(NSEvent.removeMonitor)
            flagsMonitors = []
        }
    }

    // MARK: The shortcut

    /// The modifiers changed: holding exactly the shortcut's is a press, and leaving them a release.
    private func flagsChanged(_ flags: NSEvent.ModifierFlags) {
        let held = preferences.dictationTrigger.isHeld(flags: flags.rawValue)
        defer { wasHeld = held }
        guard held != wasHeld else { return }
        held ? pressed() : released()
    }

    /// The shortcut went down: in hold mode recording starts, in toggle mode it starts or stops.
    func pressed() {
        guard running else { return }
        switch preferences.dictationMode {
        case .hold: if !isRecording { start() }
        case .toggle: isRecording ? finish() : start()
        }
    }

    /// The shortcut came up, which ends a recording in hold mode.
    func released() {
        guard running, preferences.dictationMode == .hold, isRecording else { return }
        finish()
    }

    // MARK: Recording

    private func start() {
        guard !isRecording, !isTranscribing else { return }
        guard let model = DictationCatalog.model(id: preferences.dictationModel), models.isInstalled(model) else {
            return onNeedsSetup()
        }
        guard DictationRecorder.isAllowed else {
            Task { if await DictationRecorder.requestAccess() == false { self.onNeedsSetup() } }
            return
        }
        do {
            try recorder.start { [weak self] level in
                MainActor.assumeIsolated {
                    guard let self, self.isRecording else { return }
                    self.onIndicator(.recording(level: level))
                }
            }
        } catch {
            NSSound.beep()
            return
        }
        isRecording = true
        startedAt = Date()
        onIndicator(.recording(level: 0))
        if preferences.dictationSounds { NSSound(named: "Tink")?.play() }
        quietOtherSounds()
        watchEscape()
        // The model loads while the user speaks: from memory it is ready at once, from disk in moments.
        unloadTask?.cancel()
        let path = models.url(for: model).path
        loading = Task { [engine] in try await engine.load(path) }
    }

    private func finish() {
        guard isRecording else { return }
        isRecording = false
        stopWatchingEscape()
        let samples = recorder.stop()
        restoreVolume()
        if preferences.dictationSounds { NSSound(named: "Pop")?.play() }
        guard Date().timeIntervalSince(startedAt) >= Self.shortest, !DictationText.isSilent(samples) else {
            onIndicator(nil)
            return scheduleUnload()
        }
        isTranscribing = true
        onIndicator(.transcribing)
        let language = preferences.dictationLanguage.isEmpty ? nil : preferences.dictationLanguage
        let prompt = DictationText.prompt(for: preferences.dictationWords)
        Task {
            defer {
                isTranscribing = false
                onIndicator(nil)
                scheduleUnload()
            }
            do {
                try await loading?.value
                let heard = try await engine.transcribe(samples, language: language, prompt: prompt)
                let text = written(from: heard)
                if !text.isEmpty { insert(text) }
            } catch {
                NSSound.beep()
            }
        }
    }

    /// For testing: `Sysbar --dictation-test MODEL WAV` downloads the model if it is missing, then
    /// writes down a 16 kHz mono float WAV file and types it as if it had been spoken, printing each step.
    func test(model id: String, wav path: String) {
        guard let model = DictationCatalog.model(id: id) else { return print("unknown model") }
        Task {
            if !models.isInstalled(model) {
                print("downloading", model.file)
                models.download(model)
                while models.isDownloading(model) { try? await Task.sleep(for: .milliseconds(500)) }
                print("installed", models.isInstalled(model), models.failures[model.id] ?? "")
            }
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let samples = Self.samples(inWAV: data) else {
                return print("cannot read", path)
            }
            let clock = ContinuousClock()
            let start = clock.now
            do {
                try await engine.load(models.url(for: model).path)
                let loaded = clock.now
                let language = preferences.dictationLanguage.isEmpty ? nil : preferences.dictationLanguage
                let prompt = DictationText.prompt(for: preferences.dictationWords)
                let text = written(from: try await engine.transcribe(samples, language: language, prompt: prompt))
                print("load", loaded - start, "transcribe", clock.now - loaded)
                print("text:", text)
                print("editable:", Self.focusedFieldIsEditable())
                insert(text)
            } catch {
                print("failed", error)
            }
        }
    }

    /// The float samples of a WAV file's data chunk.
    private static func samples(inWAV data: Data) -> [Float]? {
        var offset = 12
        while offset + 8 <= data.count {
            let id = String(decoding: data[offset..<offset + 4], as: UTF8.self)
            let size = Int(data[offset + 4..<offset + 8].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
            if id == "data", offset + 8 + size <= data.count {
                return data[offset + 8..<offset + 8 + size].withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            }
            offset += 8 + size
        }
        return nil
    }

    /// What the model heard, tidied, with the user's fixes applied, in the chosen style.
    private func written(from heard: String) -> String {
        let fixed = DictationText.applying(preferences.dictationReplacements, to: DictationText.cleaned(heard))
        let language = preferences.dictationLanguage.isEmpty ? nil : preferences.dictationLanguage
        return preferences.dictationStyle.apply(to: fixed, language: language)
    }

    /// Turns the Mac's sound down or off for the recording, once the start sound has played.
    private func quietOtherSounds() {
        guard let current = SystemVolume.volume, let quieter = preferences.dictationQuiet.volume(from: current) else { return }
        savedVolume = current
        Task {
            try? await Task.sleep(for: Self.soundGap)
            guard isRecording, savedVolume != nil else { return }
            SystemVolume.set(quieter)
        }
    }

    private func restoreVolume() {
        guard let savedVolume else { return }
        self.savedVolume = nil
        SystemVolume.set(savedVolume)
    }

    func appWillTerminate() {
        cancel()
        unloadTask?.cancel()
        engine.shutDown()
    }

    /// Throws the recording away.
    func cancel() {
        guard isRecording else { return }
        isRecording = false
        stopWatchingEscape()
        _ = recorder.stop()
        restoreVolume()
        onIndicator(nil)
        scheduleUnload()
    }

    /// Escape gives up. So does any other key while modifiers alone are the shortcut: fn⇧ with an arrow
    /// selects text, and was never meant to start dictating.
    private func watchEscape() {
        let modifiersOnly = preferences.dictationTrigger.key == nil
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == Self.escapeKey || modifiersOnly else { return }
            MainActor.assumeIsolated { self?.cancel() }
        }
    }

    private func stopWatchingEscape() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: Self.keepLoaded)
            guard !Task.isCancelled else { return }
            self?.unload()
        }
    }

    private func unload() {
        loading = nil
        engine.unload()
    }

    // MARK: Typing

    /// Types `text` where the cursor is, through the clipboard, which gets back what it held; with no
    /// text field in front, the text is left on the clipboard to paste.
    private func insert(_ text: String) {
        let pasteboard = NSPasteboard.general
        guard Self.focusedFieldIsEditable() else {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            return
        }
        let saved = Self.contents(of: pasteboard)
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        // Marked as short-lived, so clipboard histories, Sysbar's included, leave it out.
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        let written = pasteboard.changeCount
        Self.pressPaste()
        Task {
            try? await Task.sleep(for: Self.restoreDelay)
            // Only if nothing else was copied meanwhile.
            guard pasteboard.changeCount == written else { return }
            pasteboard.clearContents()
            if !saved.isEmpty { pasteboard.writeObjects(saved) }
        }
    }

    /// Copies of everything on the clipboard, every type of every item.
    private static func contents(of pasteboard: NSPasteboard) -> [NSPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
    }

    private static func pressPaste() {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Whether the focused element takes typing: a text field or area, or anything whose text can be set.
    private static func focusedFieldIsEditable() -> Bool {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return false }
        let element = focused as! AXUIElement
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        let textRoles = [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole, "AXSearchField"] as [String]
        if let role = role as? String, textRoles.contains(role) { return true }
        var settable: DarwinBoolean = false
        if AXUIElementIsAttributeSettable(element, kAXSelectedTextRangeAttribute as CFString, &settable) == .success, settable.boolValue {
            return true
        }
        return AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success && settable.boolValue
    }
}
