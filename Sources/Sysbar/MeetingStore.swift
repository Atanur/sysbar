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
