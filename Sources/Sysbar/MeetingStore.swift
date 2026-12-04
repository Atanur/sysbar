import AVFoundation
import Foundation
import SysbarCore

/// One recorded call, as kept in its folder's meeting.json.
struct MeetingRecord: Codable, Identifiable, Equatable {
    enum Status: String, Codable {
        case recording, transcribing, done, failed
    }

    /// The folder's name.
    let id: String
    let app: String
    let started: Date
    var ended: Date?
    var status: Status
    /// Why it failed, or what was left out, such as the other side when system audio could not be recorded.
    var note: String?

    var duration: TimeInterval? { ended.map { $0.timeIntervalSince(started) } }
}

/// The recorded calls on this Mac, a folder each under Application Support: the two sides as WAV
/// files while they wait to be written down, the transcript as Markdown, and meeting.json.
@MainActor
final class MeetingStore: ObservableObject {
    static let shared = MeetingStore()

    @Published private(set) var meetings: [MeetingRecord] = []
    /// How far each call being written down has come, from 0 to 1, by its folder's name.
    @Published var progress: [String: Double] = [:]

    static var directory: URL { StorageLocation.defaultParent.appendingPathComponent("Meetings", isDirectory: true) }

    private init() { reload() }

    func folder(_ id: String) -> URL { Self.directory.appendingPathComponent(id, isDirectory: true) }
    func transcript(_ id: String) -> URL { folder(id).appendingPathComponent("transcript.md") }
    func audio(_ id: String, _ speaker: MeetingSpeaker) -> URL { folder(id).appendingPathComponent("\(speaker.rawValue).wav") }

    /// A new folder for a call in `app` starting now.
    func create(app: String) throws -> MeetingRecord {
        let started = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let record = MeetingRecord(id: "\(formatter.string(from: started)) \(app)", app: app, started: started, status: .recording)
        try FileManager.default.createDirectory(at: folder(record.id), withIntermediateDirectories: true)
        try save(record)
        return record
    }

    /// Adds a line to the call's events.log: what Sysbar saw and did while recording and writing it
    /// down, such as which apps held the microphone, so a recording that ended too late or too soon
    /// can be explained.
    func log(_ id: String, _ event: String) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        let line = Data("\(formatter.string(from: Date())) \(event)\n".utf8)
        let url = folder(id).appendingPathComponent("events.log")
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? line.write(to: url)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: line)
    }

    func save(_ record: MeetingRecord) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(record).write(to: folder(record.id).appendingPathComponent("meeting.json"), options: .atomic)
        reload()
    }

    func delete(_ id: String) {
        try? FileManager.default.removeItem(at: folder(id))
        reload()
    }

    /// Reads every folder again, newest first.
    func reload() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        meetings = folders.compactMap { folder in
            (try? Data(contentsOf: folder.appendingPathComponent("meeting.json"))).flatMap { try? decoder.decode(MeetingRecord.self, from: $0) }
        }
        .sorted { $0.started > $1.started }
    }

    /// How many samples a recorded side holds, without reading them; 0 when there is none.
    nonisolated static func length(at url: URL) -> Int {
        (try? AVAudioFile(forReading: url)).map { Int($0.length) } ?? 0
    }

    /// The samples of a recorded side, as the speech model takes them; empty when there is none.
    nonisolated static func samples(at url: URL) -> [Float] {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let channel = buffer.floatChannelData?[0]
        else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
}
