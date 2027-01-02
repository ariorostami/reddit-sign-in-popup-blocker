import Foundation
import Observation
import SkerryModel
import SkerryStore
import Synchronization

/// What starts and stops transfers. The app uses a background `URLSession`; tests and the demo use a stand-in.
protocol DownloadTransport: Sendable {
    var events: AsyncStream<DownloadEvent> { get }
    func start(_ id: UUID, from url: URL, fileName: String, onCellular: Bool)
    func resume(_ id: UUID, with data: Data, fileName: String)
    /// Stops a transfer and returns what is needed to continue it.
    func stop(_ id: UUID) async -> Data?
    func activeIDs() async -> Set<UUID>
}

enum DownloadEvent: Sendable {
    case progress(UUID, received: Int64, total: Int64?)
    case finished(UUID, byteSize: Int64)
    /// Not sent for transfers stopped with `stop`.
    case failed(UUID, reason: String, resumeData: Data?)
    /// The system has delivered everything it had for a relaunched app.
    case allDelivered
}

enum DownloadProblem: LocalizedError {
    case noSpace(needed: Int64)
    case alreadySaved
    var errorDescription: String? {
        switch self {
        case .noSpace(let needed): "Not enough free space. This download needs \(needed.formatted(.byteCount(style: .file)))."
        case .alreadySaved: "You already have this download."
        }
    }
}

/// Saves copies of items whose publisher or licence allows it. Only a source's `DownloadOption` can start one.
@MainActor @Observable
final class DownloadManager {
    /// Newest first. Mirrors the library.
    private(set) var records: [DownloadRecord] = []
    /// 0...1 for running downloads whose size is known.
    private(set) var progress: [UUID: Double] = [:]

    @ObservationIgnored let folder: URL
    @ObservationIgnored private let store: LibraryStore
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let https: HTTPSFirstClient
    @ObservationIgnored private var lastSaved: [UUID: Date] = [:]
    /// Read when a download starts.
    @ObservationIgnored var allowsCellular: () -> Bool = { false }
    /// Set by the app delegate when the system relaunches the app for finished transfers.
    @ObservationIgnored var backgroundCompletion: (() -> Void)?

    private var resumeFolder: URL { folder.appending(path: "Resume", directoryHint: .isDirectory) }

    init(store: LibraryStore, folder: URL, transport: any DownloadTransport, https: HTTPSFirstClient) {
        self.store = store; self.folder = folder; self.transport = transport; self.https = https
        try? FileManager.default.createDirectory(at: folder.appending(path: "Resume"), withIntermediateDirectories: true)
        // These files can be downloaded again, so they stay out of iCloud backups.
        var excluded = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
    }

    // MARK: Reading

    func fileURL(for record: DownloadRecord) -> URL { folder.appending(path: record.fileName) }

    /// The finished copy of an item, which the player prefers over the network.
    func finishedCopy(of ref: MediaRef) -> DownloadRecord? {
        records.first { $0.item.ref == ref && $0.state == .finished && FileManager.default.fileExists(atPath: fileURL(for: $0).path) }
    }

    func record(for ref: MediaRef) -> DownloadRecord? { records.first { $0.item.ref == ref } }

    var usedBytes: Int64 { records.reduce(0) { $0 + ($1.state == .finished ? $1.byteSize ?? $1.receivedBytes : 0) } }

    /// Nil when the system does not say.
    nonisolated static func freeBytes() -> Int64? {
        try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    // MARK: Actions

    func add(_ item: MediaItem, option: DownloadOption) async throws {
        if let old = records.first(where: { $0.item.ref == item.ref && $0.option.url == option.url }) {
            guard case .failed = old.state else { throw DownloadProblem.alreadySaved }
            try await remove(old.id)
        }
        try Self.checkSpace(for: option.byteSize)
        let record = try await store.addDownload(item, option: option, fileName: "\(UUID().uuidString).\(option.fileExtension)")
        await reload()
        try await start(record)
    }

    func pause(_ id: UUID) async throws {
        let data = await transport.stop(id)
        saveResumeData(data, for: id)
        progress[id] = nil
        try await store.setDownloadState(.paused, for: id)
        await reload()
    }

    /// Continues a paused download, or tries a failed one again.
    func resume(_ id: UUID) async throws {
        guard let record = try await store.download(id) else { return }
        try Self.checkSpace(for: record.byteSize.map { max($0 - record.receivedBytes, 0) })
        try await start(record)
    }

    /// Stops the download if it is running and deletes its file.
    func remove(_ id: UUID) async throws {
        _ = await transport.stop(id)
        progress[id] = nil
        guard let record = try await store.removeDownload(id) else { return }
        try? FileManager.default.removeItem(at: fileURL(for: record))
        try? FileManager.default.removeItem(at: resumeURL(id))
        await reload()
    }

    func reload() async {
        if let new = try? await store.downloads(), new != records { records = new }
    }

    private func start(_ record: DownloadRecord) async throws {
        try await store.setDownloadState(.downloading, for: record.id)
        if let data = try? Data(contentsOf: resumeURL(record.id)) {
            try? FileManager.default.removeItem(at: resumeURL(record.id))
            transport.resume(record.id, with: data, fileName: record.fileName)
        } else {
            transport.start(record.id, from: await https.upgraded(record.option.url), fileName: record.fileName, onCellular: allowsCellular())
        }
        await reload()
    }

    nonisolated static func checkSpace(for bytes: Int64?, free: Int64? = freeBytes()) throws {
        // Leaves some room: a full disk breaks the library and other apps.
        guard let free, free < (bytes ?? 0) + 200_000_000 else { return }
        throw DownloadProblem.noSpace(needed: bytes ?? 200_000_000)
    }

    private func resumeURL(_ id: UUID) -> URL { resumeFolder.appending(path: id.uuidString) }
    private func saveResumeData(_ data: Data?, for id: UUID) { if let data { try? data.write(to: resumeURL(id), options: .atomic) } }

    // MARK: Events

    /// Runs for the life of the app. Puts the records right first: the app may have been closed in the middle of a transfer.
    func run() async {
        await reconcile()
        for await event in transport.events { await handle(event) }
    }

    func handle(_ event: DownloadEvent) async {
        switch event {
        case .progress(let id, let received, let total):
            if let total, total > 0 { progress[id] = min(Double(received) / Double(total), 1) }
            if Date.now.timeIntervalSince(lastSaved[id] ?? .distantPast) > 3 {
                lastSaved[id] = .now
                try? await store.setDownloadProgress(received: received, byteSize: total, for: id)
            }
        case .finished(let id, let size):
            progress[id] = nil
            try? await store.setDownloadProgress(received: size, byteSize: size, for: id)
            try? await store.setDownloadState(.finished, for: id)
            await reload()
        case .failed(let id, let reason, let data):
            progress[id] = nil
            saveResumeData(data, for: id)
            try? await store.setDownloadState(.failed(reason), for: id)
            await reload()
        case .allDelivered:
            backgroundCompletion?()
            backgroundCompletion = nil
        }
    }

    // MARK: After a relaunch

    struct Reconciliation: Equatable {
        /// The file arrived while the app was not running.
        var finished: [UUID] = []
        /// No longer transferring. The user can continue them.
        var interrupted: [UUID] = []
        /// Marked as finished, but the file is gone.
        var missing: [UUID] = []
        /// Files no record mentions.
        var orphans: [String] = []
    }

    nonisolated static func reconcile(_ records: [DownloadRecord], active: Set<UUID>, files: Set<String>) -> Reconciliation {
        var result = Reconciliation()
        for record in records {
            let hasFile = files.contains(record.fileName)
            switch record.state {
            case .finished: if !hasFile { result.missing.append(record.id) }
            case .queued, .downloading:
                if active.contains(record.id) { continue }
                if hasFile { result.finished.append(record.id) } else { result.interrupted.append(record.id) }
            case .paused, .failed: if hasFile { result.finished.append(record.id) }
            }
        }
        result.orphans = files.subtracting(records.map(\.fileName)).sorted()
        return result
    }

    func reconcile() async {
        await reload()
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey])) ?? []
        let names = files.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.map(\.lastPathComponent)
        let found = Self.reconcile(records, active: await transport.activeIDs(), files: Set(names))
        for id in found.finished {
            let size = records.first { $0.id == id }.flatMap { try? fileURL(for: $0).resourceValues(forKeys: [.fileSizeKey]).fileSize }
            if let size { try? await store.setDownloadProgress(received: Int64(size), byteSize: Int64(size), for: id) }
            try? await store.setDownloadState(.finished, for: id)
        }
        for id in found.interrupted { try? await store.setDownloadState(.paused, for: id) }
        for id in found.missing { try? await store.setDownloadState(.failed("The file is gone. Try again to download it."), for: id) }
        for name in found.orphans { try? FileManager.default.removeItem(at: folder.appending(path: name)) }
        await reload()
    }
}

// MARK: Background URLSession

/// Transfers continue while the app is suspended. The system calls the delegate on its own queue.
final class BackgroundTransport: NSObject, DownloadTransport, URLSessionDownloadDelegate {
    let events: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let folder: URL
    private let stopped = Mutex<Set<UUID>>([])
    private let sessionBox = Mutex<URLSession?>(nil)

    init(folder: URL) {
        self.folder = folder
        (events, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
        super.init()
        let c = URLSessionConfiguration.background(withIdentifier: Config.downloadSessionID)
        c.sessionSendsLaunchEvents = true
        c.isDiscretionary = false
        c.httpMaximumConnectionsPerHost = 2
        c.httpShouldSetCookies = false
        let session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
        sessionBox.withLock { $0 = session }
    }

    private var session: URLSession? { sessionBox.withLock { $0 } }

    func start(_ id: UUID, from url: URL, fileName: String, onCellular: Bool) {
        var request = URLRequest(url: url)
        request.allowsCellularAccess = onCellular
        run(session?.downloadTask(with: request), id, fileName)
    }

    func resume(_ id: UUID, with data: Data, fileName: String) { run(session?.downloadTask(withResumeData: data), id, fileName) }

    private func run(_ task: URLSessionDownloadTask?, _ id: UUID, _ fileName: String) {
        stopped.withLock { _ = $0.remove(id) }
        // Survives a relaunch, which is how the file finds its record again.
        task?.taskDescription = "\(id.uuidString)|\(fileName)"
        task?.resume()
    }

    func stop(_ id: UUID) async -> Data? {
        guard let task = await session?.allTasks.first(where: { Self.parts($0)?.id == id }) as? URLSessionDownloadTask else { return nil }
        stopped.withLock { _ = $0.insert(id) }
        return await task.cancelByProducingResumeData()
    }

    func activeIDs() async -> Set<UUID> {
        Set(await session?.allTasks.filter { $0.state == .running || $0.state == .suspended }.compactMap { Self.parts($0)?.id } ?? [])
    }

    private static func parts(_ task: URLSessionTask) -> (id: UUID, fileName: String)? {
        guard let parts = task.taskDescription?.split(separator: "|", maxSplits: 1), parts.count == 2, let id = UUID(uuidString: String(parts[0])) else { return nil }
        return (id, String(parts[1]))
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = Self.parts(task)?.id else { return }
        continuation.yield(.progress(id, received: totalBytesWritten, total: totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil))
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let (id, fileName) = Self.parts(task) else { return }
        if let status = (task.response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            continuation.yield(.failed(id, reason: "The server answered with an error (\(status)).", resumeData: nil))
            return
        }
        // The temporary file is deleted as soon as this returns.
        let target = folder.appending(path: fileName)
        do {
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: location, to: target)
            let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            continuation.yield(.finished(id, byteSize: Int64(size)))
        } catch {
            continuation.yield(.failed(id, reason: error.localizedDescription, resumeData: nil))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let error, let id = Self.parts(task)?.id, stopped.withLock({ $0.remove(id) }) == nil else { return }
        let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        continuation.yield(.failed(id, reason: error.localizedDescription, resumeData: data))
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) { continuation.yield(.allDelivered) }
}

/// Starts nothing. For tests and the demo.
final class IdleTransport: DownloadTransport {
    let events: AsyncStream<DownloadEvent>
    private let continuation: AsyncStream<DownloadEvent>.Continuation
    private let active: Set<UUID>
    private let log = Mutex<[String]>([])
    /// "start", "resume" and "stop" calls, for tests.
    var calls: [String] { log.withLock { $0 } }

    init(active: Set<UUID> = []) {
        self.active = active
        (events, continuation) = AsyncStream.makeStream(of: DownloadEvent.self)
    }

    func start(_ id: UUID, from url: URL, fileName: String, onCellular: Bool) { log.withLock { $0.append("start") } }
    func resume(_ id: UUID, with data: Data, fileName: String) { log.withLock { $0.append("resume") } }
    func stop(_ id: UUID) async -> Data? { log.withLock { $0.append("stop") }; return nil }
    func activeIDs() async -> Set<UUID> { active }
}
