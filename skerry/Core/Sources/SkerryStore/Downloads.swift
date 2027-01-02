import Foundation
import SkerryModel

public enum DownloadState: Hashable, Codable, Sendable {
    case queued, downloading, paused, finished
    /// The reason, ready to show.
    case failed(String)

    public enum Name: String, Codable, Sendable, CaseIterable { case queued, downloading, paused, finished, failed }

    public var name: Name {
        switch self {
        case .queued: .queued
        case .downloading: .downloading
        case .paused: .paused
        case .finished: .finished
        case .failed: .failed
        }
    }
}

public struct DownloadRecord: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var item: MediaItem
    /// Where the file comes from, its label, and the permission that allows keeping it.
    public var option: DownloadOption
    /// Relative to the app's download folder, which moves when the app is updated.
    public var fileName: String
    public var byteSize: Int64?
    public var receivedBytes: Int64
    public var state: DownloadState
    public var createdAt: Date
    public init(id: UUID, item: MediaItem, option: DownloadOption, fileName: String, byteSize: Int64? = nil, receivedBytes: Int64 = 0,
                state: DownloadState = .queued, createdAt: Date) {
        self.id = id; self.item = item; self.option = option; self.fileName = fileName; self.byteSize = byteSize
        self.receivedBytes = receivedBytes; self.state = state; self.createdAt = createdAt
    }
}

private let downloadQuery = """
    SELECT \(mediaColumns), d.id, d.option, d.file_name, d.byte_size, d.received, d.state, d.failure, d.created_at
    FROM download d JOIN media m ON m.id = d.media_id
    """

private func downloadRecord(_ row: Row) throws -> DownloadRecord {
    let i = mediaWidth
    let id = try row.uuid(i)
    let state: DownloadState
    switch DownloadState.Name(rawValue: row.string(i + 5)) {
    case .queued: state = .queued
    case .downloading: state = .downloading
    case .paused: state = .paused
    case .finished: state = .finished
    case .failed: state = .failed(row.string(i + 6))
    case nil: throw LibraryError.corruptRecord(id.uuidString)
    }
    guard let option = try? JSONDecoder().decode(DownloadOption.self, from: Data(row.string(i + 1).utf8)) else {
        throw LibraryError.corruptRecord(id.uuidString)
    }
    return DownloadRecord(id: id, item: try mediaItem(row), option: option, fileName: row.string(i + 2), byteSize: row.optionalInt64(i + 3),
                          receivedBytes: row.int64(i + 4), state: state, createdAt: row.date(i + 7))
}

extension LibraryStore {
    /// Queues a download. `fileName` is relative to the app's download folder, must stay inside it, and must not be in use.
    /// Sensitive items are refused.
    @discardableResult
    public func addDownload(_ item: MediaItem, option: DownloadOption, fileName: String, at date: Date = Date()) throws -> DownloadRecord {
        let record = DownloadRecord(id: UUID(), item: item, option: option, fileName: fileName, byteSize: option.byteSize, createdAt: date)
        try write(.downloads) {
            guard !item.isSensitive, try media(for: item.ref)?.isSensitive != true else { throw LibraryError.downloadNotPermitted }
            // Removing one of two records that share a file would delete the other's.
            guard try !isInUse(fileName: fileName) else { throw LibraryError.invalidValue("file name \(fileName) is in use") }
            try insert(record)
        }
        return record
    }

    public func setDownloadState(_ state: DownloadState, for id: UUID) throws {
        try write(.downloads) {
            guard try db.run("UPDATE download SET state = ?, failure = ? WHERE id = ?", state.name.rawValue, state.failure, id) > 0 else {
                throw LibraryError.notFound
            }
        }
    }

    /// Saved for after a relaunch. Sends no change, because progress arrives many times a second: show live progress from the downloader.
    /// A nil `byteSize` keeps the known size.
    public func setDownloadProgress(received: Int64, byteSize: Int64?, for id: UUID) throws {
        guard try db.run("UPDATE download SET received = ?, byte_size = coalesce(?, byte_size) WHERE id = ?", received, byteSize, id) > 0 else {
            throw LibraryError.notFound
        }
    }

    public func download(_ id: UUID) throws -> DownloadRecord? {
        try db.first("\(downloadQuery) WHERE d.id = ?", id, map: downloadRecord)
    }

    /// Newest first. Includes an item that was marked sensitive after it was saved, so that its file can still be removed.
    /// `search` matches titles and channel names; `states` nil means any.
    public func downloads(in states: Set<DownloadState.Name>? = nil, search: String = "") throws -> [DownloadRecord] {
        let match = searchCondition(search)
        let found = try db.query("\(downloadQuery) WHERE 1\(match.sql) ORDER BY d.created_at DESC, d.id", arguments: match.arguments, map: downloadRecord)
        guard let states else { return found }
        return found.filter { states.contains($0.state.name) }
    }

    public func downloads(for ref: MediaRef) throws -> [DownloadRecord] {
        try db.query("\(downloadQuery) WHERE m.key = ? ORDER BY d.created_at DESC, d.id", ref.key, map: downloadRecord)
    }

    /// Forgets the download and returns it, so the caller can delete the file.
    @discardableResult
    public func removeDownload(_ id: UUID) throws -> DownloadRecord? {
        try write(.downloads) {
            let record = try download(id)
            try db.run("DELETE FROM download WHERE id = ?", id)
            try removeUnusedMedia()
            return record
        }
    }

    func isInUse(fileName: String) throws -> Bool {
        try db.first("SELECT EXISTS (SELECT 1 FROM download WHERE file_name = ?)", fileName) { $0.bool(0) } == true
    }

    func insert(_ d: DownloadRecord) throws {
        guard d.item.ref.source.usesNativePlayer else { throw LibraryError.downloadNotPermitted }
        // Names also come from backups, and the app deletes the file a record names.
        let parts = d.fileName.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }) else {
            throw LibraryError.invalidValue("file name \(d.fileName)")
        }
        let option: String
        do { option = String(decoding: try JSONEncoder().encode(d.option), as: UTF8.self) } catch { throw LibraryError.invalidValue("\(error)") }
        try db.run("INSERT INTO download VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)", d.id, try upsert(d.item), option, d.fileName, d.byteSize,
                   d.receivedBytes, d.state.name.rawValue, d.state.failure, d.createdAt)
    }
}

extension DownloadState {
    fileprivate var failure: String? { if case .failed(let reason) = self { reason } else { nil } }
}
