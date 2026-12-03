import CryptoKit
import Foundation
import SysbarCore

/// The speech models on this Mac: which are downloaded, the downloads under way, and the folder they
/// are kept in. A download is checked against the catalog's checksum before it is kept.
@MainActor
final class DictationModelStore: ObservableObject {
    /// One store for the app, which Dictation and its settings page share.
    static let shared = DictationModelStore()

    /// How far each download under way has got, 0 to 1.
    @Published private(set) var progress: [String: Double] = [:]
    /// Why the last download of a model failed.
    @Published private(set) var failures: [String: String] = [:]
    /// Bumped when a model is added or removed, so views read the folder again.
    @Published private(set) var revision = 0

    private var tasks: [String: URLSessionDownloadTask] = [:]
    private lazy var session = URLSession(configuration: .default, delegate: DownloadDelegate(store: self), delegateQueue: nil)

    static var directory: URL { StorageLocation.defaultParent.appendingPathComponent("Models", isDirectory: true) }

    func url(for model: DictationModel) -> URL { Self.directory.appendingPathComponent(model.file) }

    func isInstalled(_ model: DictationModel) -> Bool {
        FileManager.default.fileExists(atPath: url(for: model).path)
    }

    func isDownloading(_ model: DictationModel) -> Bool { progress[model.id] != nil }

    func download(_ model: DictationModel) {
        guard tasks[model.id] == nil, !isInstalled(model) else { return }
        failures[model.id] = nil
        progress[model.id] = 0
        let task = session.downloadTask(with: model.url)
        task.taskDescription = model.id
        tasks[model.id] = task
        task.resume()
    }

    func cancel(_ model: DictationModel) {
        tasks[model.id]?.cancel()
        tasks[model.id] = nil
        progress[model.id] = nil
    }

    func delete(_ model: DictationModel) {
        try? FileManager.default.removeItem(at: url(for: model))
        revision += 1
    }

    fileprivate func update(_ id: String, fraction: Double) {
        guard tasks[id] != nil else { return }
        progress[id] = fraction
    }

    /// The finished file, moved out of the system's temporary folder before this is called; checked
    /// and kept, or thrown away with the reason.
    fileprivate func finish(_ id: String, file: URL?, error: String?) {
        tasks[id] = nil
        guard let model = DictationCatalog.model(id: id) else { return }
        guard let file else {
            progress[id] = nil
            if let error { failures[id] = error }
            return
        }
        let target = url(for: model)
        Task {
            let valid = await Task.detached { Self.sha256(of: file) == model.sha256 }.value
            progress[id] = nil
            guard valid else {
                try? FileManager.default.removeItem(at: file)
                failures[id] = L("The download was damaged. Try again.")
                return
            }
            do {
                try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: file, to: target)
                revision += 1
            } catch {
                failures[id] = error.localizedDescription
            }
        }
    }

    private nonisolated static func sha256(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        var hash = SHA256()
        while let chunk = try? handle.read(upToCount: 8 << 20), !chunk.isEmpty { hash.update(data: chunk) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Passes a download's progress and its end to the store.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private weak var store: DictationModelStore?

    init(store: DictationModelStore) { self.store = store }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription, totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { MainActor.assumeIsolated { self.store?.update(id, fraction: fraction) } }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        // The system deletes `location` when this returns, so it is moved somewhere of our own first.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let moved = status == 200 && (try? FileManager.default.moveItem(at: location, to: kept)) != nil
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.store?.finish(id, file: moved ? kept : nil, error: moved ? nil : L("The download failed. Try again."))
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let id = task.taskDescription, let error else { return }
        let cancelled = (error as? URLError)?.code == .cancelled
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.store?.finish(id, file: nil, error: cancelled ? nil : error.localizedDescription) }
        }
    }
}
