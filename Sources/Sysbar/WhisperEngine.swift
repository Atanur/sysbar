import Foundation
import os
import whisper

/// One speech model loaded through whisper.cpp, which turns 16 kHz mono audio into text. Loading and
/// transcribing run on a queue of their own; the model stays in memory until it is unloaded.
final class WhisperEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.atanur.sysbar.whisper", qos: .userInitiated)
    // Touched only on `queue`.
    private var context: OpaquePointer?
    private var loadedPath: String?
    /// Set when the app quits, which makes work under way give up instead of holding the quit.
    private let stopping = OSAllocatedUnfairLock(initialState: false)

    /// What whisper.cpp's callbacks reach: where to report progress, and whether to give up.
    private final class Callbacks {
        let progress: (Double) -> Void
        let stopping: OSAllocatedUnfairLock<Bool>

        init(progress: @escaping (Double) -> Void, stopping: OSAllocatedUnfairLock<Bool>) {
            self.progress = progress
            self.stopping = stopping
        }
    }

    /// True once the app has started quitting.
    var isStopping: Bool { stopping.withLock { $0 } }

    enum Failure: Error {
        case cannotLoad
        case cannotTranscribe
    }

    /// The voice detector's model, which leaves out the silence a speech model would make words of.
    private let detector = Bundle.main.url(forResource: "ggml-silero-v5.1.2", withExtension: "bin")?.path

    init() {
        // whisper.cpp prints every step of loading and decoding; none of it is for users.
        whisper_log_set({ _, _, _ in }, nil)
    }

    /// Loads the model at `path`, unless it is the one already loaded.
    func load(_ path: String) async throws {
        try await run {
            guard self.loadedPath != path else { return }
            self.free()
            var parameters = whisper_context_default_params()
            parameters.use_gpu = true
            guard let context = whisper_init_from_file_with_params(path, parameters) else { throw Failure.cannotLoad }
            self.context = context
            self.loadedPath = path
        }
    }

    /// One stretch of what was heard, with its time from the start in seconds.
    struct Segment {
        let start: TimeInterval
        let end: TimeInterval
        let text: String
    }

    /// The text in `samples`, in `language` (a two-letter code), or in the language it hears for nil.
    /// `prompt` names words to expect, which the model then spells as given.
    func transcribe(_ samples: [Float], language: String?, prompt: String? = nil) async throws -> String {
        try await segments(samples, language: language, prompt: prompt, timed: false).map(\.text).joined()
    }

    /// What was heard in `samples`, in pieces with their times, for a long recording. `progress` hears
    /// how far it has come, from 0 to 1, on the engine's queue.
    func segments(
        _ samples: [Float], language: String?, prompt: String? = nil, timed: Bool = true, progress: ((Double) -> Void)? = nil
    ) async throws -> [Segment] {
        let callbacks = Unmanaged.passRetained(Callbacks(progress: progress ?? { _ in }, stopping: stopping))
        defer { callbacks.release() }
        let pointer = callbacks.toOpaque()
        return try await run {
            guard let context = self.context else { throw Failure.cannotLoad }
            var parameters = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
            parameters.print_progress = false
            parameters.print_realtime = false
            parameters.print_timestamps = false
            parameters.print_special = false
            parameters.no_timestamps = !timed
            parameters.suppress_blank = true
            parameters.n_threads = Int32(max(1, min(8, ProcessInfo.processInfo.activeProcessorCount - 2)))
            parameters.suppress_nst = true
            let code = strdup(language ?? "auto")
            let detector = self.detector.flatMap { strdup($0) }
            let hint = prompt.flatMap { strdup($0) }
            defer {
                Foundation.free(code)
                Foundation.free(detector)
                Foundation.free(hint)
            }
            if let hint { parameters.initial_prompt = UnsafePointer(hint) }
            parameters.progress_callback = { _, _, percent, data in
                guard let data else { return }
                Unmanaged<Callbacks>.fromOpaque(data).takeUnretainedValue().progress(Double(percent) / 100)
            }
            parameters.progress_callback_user_data = pointer
            parameters.abort_callback = { data in
                guard let data else { return false }
                return Unmanaged<Callbacks>.fromOpaque(data).takeUnretainedValue().stopping.withLock { $0 }
            }
            parameters.abort_callback_user_data = pointer
            parameters.language = UnsafePointer(code)
            if let detector {
                parameters.vad = true
                parameters.vad_model_path = UnsafePointer(detector)
                parameters.vad_params = whisper_vad_default_params()
            }
            let status = samples.withUnsafeBufferPointer { whisper_full(context, parameters, $0.baseAddress, Int32($0.count)) }
            guard status == 0 else { throw Failure.cannotTranscribe }
            // Segment times are in hundredths of a second.
            return (0..<whisper_full_n_segments(context)).map {
                Segment(
                    start: TimeInterval(whisper_full_get_segment_t0(context, $0)) / 100,
                    end: TimeInterval(whisper_full_get_segment_t1(context, $0)) / 100,
                    text: String(cString: whisper_full_get_segment_text(context, $0))
                )
            }
        }
    }

    /// Frees the model's memory.
    func unload() {
        queue.async { self.free() }
    }

    /// Frees the model before the app quits, waiting for any work under way: Metal stops the process
    /// if a model is still loaded when it tears itself down.
    func shutDown() {
        stopping.withLock { $0 = true }
        queue.sync { self.free() }
    }

    private func free() {
        if let context { whisper_free(context) }
        context = nil
        loadedPath = nil
    }

    private func run<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result(catching: work)) }
        }
    }
}
