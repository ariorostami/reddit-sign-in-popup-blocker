import Foundation
import SkerryModel

public struct HistoryEntry: Identifiable, Hashable, Sendable {
    public var item: MediaItem
    public var lastPlayed: Date
    public var playCount: Int
    public var progress: WatchProgress?
    public var id: String { item.id }
    public init(item: MediaItem, lastPlayed: Date, playCount: Int, progress: WatchProgress? = nil) {
        self.item = item; self.lastPlayed = lastPlayed; self.playCount = playCount; self.progress = progress
    }
}

public struct HistoryQuery: Hashable, Sendable {
    public enum Sort: String, Codable, Sendable, CaseIterable { case lastPlayed, title, playCount }
    /// Matches titles and channel names.
    public var search: String
    public var sort: Sort
    public var ascending: Bool
    public var from: Date?
    /// Exclusive.
    public var to: Date?
    public var limit: Int?
    public var offset: Int
    public init(search: String = "", sort: Sort = .lastPlayed, ascending: Bool = false, from: Date? = nil, to: Date? = nil,
                limit: Int? = nil, offset: Int = 0) {
        self.search = search; self.sort = sort; self.ascending = ascending; self.from = from; self.to = to
        self.limit = limit; self.offset = offset
    }
}

extension LibraryStore {
    /// Call once per viewing: each call adds one to the play count. Not calling it is how history is paused.
    public func recordWatch(_ item: MediaItem, at date: Date = Date()) throws {
        try write(.history) {
            try db.run("""
                INSERT INTO history VALUES (?, ?, 1)
                ON CONFLICT DO UPDATE SET last_played = excluded.last_played, play_count = play_count + 1
                """, try upsert(item), date)
        }
    }

    /// Sensitive items are always left out.
    public func history(_ query: HistoryQuery = HistoryQuery()) throws -> [HistoryEntry] {
        let match = searchCondition(query.search)
        var conditions = "m.sensitive = 0" + match.sql, arguments = match.arguments
        if let from = query.from { conditions += " AND h.last_played >= ?"; arguments.append(from) }
        if let to = query.to { conditions += " AND h.last_played < ?"; arguments.append(to) }
        let column = switch query.sort {
        case .lastPlayed: "h.last_played"
        case .title: "m.title_fold"
        case .playCount: "h.play_count"
        }
        return try db.query("""
            SELECT \(mediaColumns), \(progressColumns), h.last_played, h.play_count
            FROM history h CROSS JOIN media m ON m.id = h.media_id LEFT JOIN position p ON p.media_key = m.key
            WHERE \(conditions) ORDER BY \(column) \(query.ascending ? "ASC" : "DESC"), h.last_played DESC, h.media_id DESC LIMIT ? OFFSET ?
            """, arguments: arguments + [query.limit ?? -1, query.offset]) { row in
            let i = mediaWidth + progressWidth
            return HistoryEntry(item: try mediaItem(row), lastPlayed: row.date(i), playCount: row.int(i + 1),
                                progress: watchProgress(row, at: mediaWidth))
        }
    }

    /// Deleting history leaves positions alone; see `clearPosition(for:)`.
    @discardableResult
    public func deleteHistory(for ref: MediaRef) throws -> Bool {
        try deleteHistory("media_id = (SELECT id FROM media WHERE key = ?)", [ref.key]) > 0
    }

    /// Returns how many were removed.
    @discardableResult
    public func deleteHistory(olderThan date: Date) throws -> Int {
        try deleteHistory("last_played < ?", [date])
    }

    public func clearHistory() throws { try deleteHistory("1", []) }

    @discardableResult
    private func deleteHistory(_ condition: String, _ arguments: [(any SQLBindable)?]) throws -> Int {
        try write(.history) {
            let removed = try db.query("DELETE FROM history WHERE \(condition) RETURNING media_id", arguments: arguments) { $0.int64(0) }
            try removeUnusedMedia()
            return removed.count
        }
    }
}

// MARK: - Searches

extension LibraryStore {
    /// Blank text is ignored. The same words in another case replace the earlier entry.
    public func recordSearch(_ text: String, at date: Date = Date()) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        try write(.history) { try db.run("INSERT OR REPLACE INTO search_history VALUES (?, ?, ?)", fold(text), text, date) }
    }

    /// Past searches that start with `prefix`, most recent first. An empty prefix returns the latest ones.
    public func searchSuggestions(prefix: String, limit: Int = 10) throws -> [String] {
        try db.query("SELECT text FROM search_history WHERE substr(fold, 1, length(?1)) = ?1 ORDER BY last_used DESC LIMIT ?2",
                     fold(prefix), limit) { $0.string(0) }
    }

    public func deleteSearch(_ text: String) throws {
        try write(.history) {
            try db.run("DELETE FROM search_history WHERE fold = ?", fold(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
    }

    public func clearSearches() throws {
        try write(.history) { try db.run("DELETE FROM search_history") }
    }
}
