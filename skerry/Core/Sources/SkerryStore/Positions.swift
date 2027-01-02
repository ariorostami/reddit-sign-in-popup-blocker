import Foundation
import SkerryModel

public struct WatchProgress: Hashable, Codable, Sendable {
    /// Seconds.
    public var position: Double
    public var duration: Double?
    /// Playback reached the end, or the user marked the item as watched.
    public var isFinished: Bool
    public var updatedAt: Date
    /// An importer that does not know the time can leave it out; any dated progress then wins a merge.
    public init(position: Double, duration: Double?, isFinished: Bool = false, updatedAt: Date = Date(timeIntervalSince1970: 0)) {
        self.position = position; self.duration = duration; self.isFinished = isFinished; self.updatedAt = updatedAt
    }

    /// Finished, 95% through, or in the last 30 seconds of something longer than two minutes.
    public var isWatched: Bool {
        if isFinished { return true }
        guard let duration, duration > 0 else { return false }
        return position >= duration * 0.95 || (duration > 120 && duration - position <= 30)
    }

    /// 0...1, for the waterline. Nil while the duration is unknown.
    public var fraction: Double? {
        if isFinished { return 1 }
        guard let duration, duration > 0 else { return nil }
        return min(max(position / duration, 0), 1)
    }
}

/// The columns `watchProgress(_:at:)` reads, from `position AS p`.
let progressColumns = "p.position, p.duration, p.finished, p.updated_at"
let progressWidth = 4

/// Nil when a left join found no position.
func watchProgress(_ row: Row, at i: Int) -> WatchProgress? {
    guard !row.isNull(i) else { return nil }
    return WatchProgress(position: row.double(i), duration: row.optionalDouble(i + 1), isFinished: row.bool(i + 2), updatedAt: row.date(i + 3))
}

extension LibraryStore {
    /// An unknown duration falls back to the one already stored here or with the item.
    /// To mark an item as watched, save position 0 with `finished`; to undo it, call `clearPosition(for:)`.
    public func savePosition(_ position: Double, duration: Double?, finished: Bool = false, for ref: MediaRef, at date: Date = Date()) throws {
        guard position.isFinite, position >= 0 else { throw LibraryError.invalidValue("position \(position)") }
        try write(.positions) {
            try put(WatchProgress(position: position, duration: duration, isFinished: finished, updatedAt: date), for: ref)
        }
    }

    public func position(for ref: MediaRef) throws -> WatchProgress? {
        try db.first("SELECT \(progressColumns) FROM position p WHERE media_key = ?", ref.key) { watchProgress($0, at: 0) } ?? nil
    }

    /// For lists that do not come from the library, such as search results.
    public func positions(for refs: [MediaRef]) throws -> [MediaRef: WatchProgress] {
        var found: [MediaRef: WatchProgress] = [:]
        for ref in refs { found[ref] = try position(for: ref) }
        return found
    }

    public func clearPosition(for ref: MediaRef) throws {
        try write(.positions) { try db.run("DELETE FROM position WHERE media_key = ?", ref.key) }
    }

    public func clearPositions() throws {
        try write(.positions) { try db.run("DELETE FROM position") }
    }

    func put(_ progress: WatchProgress, for ref: MediaRef) throws {
        var p = progress
        p.duration = try known(p.duration) ?? db.first("""
            SELECT coalesce((SELECT duration FROM position WHERE media_key = ?1), (SELECT duration FROM media WHERE key = ?1))
            """, ref.key) { $0.optionalDouble(0) } ?? nil
        try db.run("INSERT OR REPLACE INTO position VALUES (?, ?, ?, ?, ?, ?)",
                   try storableKey(ref), p.position, p.duration, p.isFinished, p.isWatched, p.updatedAt)
    }
}
