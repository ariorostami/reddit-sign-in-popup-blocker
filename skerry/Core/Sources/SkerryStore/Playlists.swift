import Foundation
import SkerryModel

public struct Playlist: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var itemCount: Int
    /// Seconds, over the items whose duration is known.
    public var totalDuration: Double
    public var unknownDurationCount: Int
    /// The first item's picture.
    public var thumbnailURL: URL?
    public init(id: UUID, name: String, createdAt: Date, itemCount: Int = 0, totalDuration: Double = 0, unknownDurationCount: Int = 0,
                thumbnailURL: URL? = nil) {
        self.id = id; self.name = name; self.createdAt = createdAt; self.itemCount = itemCount; self.totalDuration = totalDuration
        self.unknownDurationCount = unknownDurationCount; self.thumbnailURL = thumbnailURL
    }
}

/// One place in a playlist. The same item can have several.
public struct PlaylistEntry: Identifiable, Hashable, Sendable {
    public var id: Int64
    public var item: MediaItem
    public var addedAt: Date
    public var progress: WatchProgress?
    public init(id: Int64, item: MediaItem, addedAt: Date, progress: WatchProgress? = nil) {
        self.id = id; self.item = item; self.addedAt = addedAt; self.progress = progress
    }
}

public enum PlaylistSort: String, Codable, Sendable, CaseIterable { case manual, title, duration, published, added, channel }

public struct PlaylistAddResult: Hashable, Sendable {
    public var added: Int
    /// Items that were already there, or came twice. Whether they were added again is the caller's choice.
    public var duplicates: [MediaItem]
    public init(added: Int, duplicates: [MediaItem]) { self.added = added; self.duplicates = duplicates }
}

private let playlistQuery = """
    SELECT l.id, l.name, l.created_at, count(m.id), total(m.duration), count(m.id) - count(m.duration),
           (SELECT m2.thumbnail FROM playlist_entry e2 JOIN media m2 ON m2.id = e2.media_id
            WHERE e2.playlist_id = l.id AND m2.sensitive = 0 ORDER BY e2.sort_order LIMIT 1)
    FROM playlist l LEFT JOIN playlist_entry e ON e.playlist_id = l.id LEFT JOIN media m ON m.id = e.media_id AND m.sensitive = 0
    """

private func playlistRow(_ row: Row) throws -> Playlist {
    Playlist(id: try row.uuid(0), name: row.string(1), createdAt: row.date(2), itemCount: row.int(3), totalDuration: row.double(4),
             unknownDurationCount: row.int(5), thumbnailURL: row.url(6))
}

extension LibraryStore {
    public func playlists() throws -> [Playlist] {
        try db.query("\(playlistQuery) GROUP BY l.id ORDER BY l.sort_order", map: playlistRow)
    }

    public func playlist(_ id: UUID) throws -> Playlist? {
        try db.first("\(playlistQuery) WHERE l.id = ? GROUP BY l.id", id, map: playlistRow)
    }

    @discardableResult
    public func createPlaylist(name: String, at date: Date = Date()) throws -> Playlist {
        let playlist = Playlist(id: UUID(), name: name, createdAt: date)
        try write(.playlists) { try insertPlaylist(playlist.id, name: name, createdAt: date) }
        return playlist
    }

    public func renamePlaylist(_ id: UUID, to name: String) throws {
        try write(.playlists) {
            guard try db.run("UPDATE playlist SET name = ? WHERE id = ?", name, id) > 0 else { throw LibraryError.notFound }
        }
    }

    public func deletePlaylist(_ id: UUID) throws {
        try write(.playlists) { try removePlaylist(id) }
    }

    /// Playlists left out of `ids` follow the listed ones.
    public func reorderPlaylists(_ ids: [UUID]) throws {
        try write(.playlists) { try reorder("playlist", ids, in: db) }
    }

    /// Adds to the end.
    @discardableResult
    public func addToPlaylist(_ id: UUID, items: [MediaItem], skippingDuplicates: Bool = false, at date: Date = Date()) throws -> PlaylistAddResult {
        try write(.playlists) { try append(items.map { ($0, date) }, to: id, skippingDuplicates: skippingDuplicates) }
    }

    /// Returns how many were removed.
    @discardableResult
    public func removePlaylistEntries(_ ids: [Int64]) throws -> Int {
        try write(.playlists) {
            let removed = try ids.reduce(0) { try $0 + db.run("DELETE FROM playlist_entry WHERE id = ?", $1) }
            try removeUnusedMedia()
            return removed
        }
    }

    /// `index` is the entry's final place in the manual order of `playlistEntries(_:)`, clamped to the list.
    public func movePlaylistEntry(_ id: Int64, to index: Int) throws {
        try write(.playlists) {
            let all = try db.query("""
                SELECT e.id, m.sensitive FROM playlist_entry e JOIN media m ON m.id = e.media_id
                WHERE e.playlist_id = (SELECT playlist_id FROM playlist_entry WHERE id = ?) ORDER BY e.sort_order
                """, id) { ($0.int64(0), isHidden: $0.bool(1)) }
            guard !all.isEmpty else { throw LibraryError.notFound }
            var order = all.map(\.0).filter { $0 != id }
            // The caller does not see hidden entries, so the index counts only the others.
            let shown = all.filter { !$0.isHidden && $0.0 != id }.map(\.0)
            let next = index < shown.count ? shown[max(index, 0)] : nil
            order.insert(id, at: next.flatMap(order.firstIndex(of:)) ?? order.count)
            for (i, entry) in order.enumerated() {
                try db.run("UPDATE playlist_entry SET sort_order = ?1 WHERE id = ?2 AND sort_order <> ?1", i, entry)
            }
        }
    }

    /// Keeps the first of each. Returns how many were removed.
    @discardableResult
    public func removeDuplicates(from id: UUID) throws -> Int {
        try write(.playlists) {
            try db.run("""
                DELETE FROM playlist_entry WHERE playlist_id = ?1 AND EXISTS (
                    SELECT 1 FROM playlist_entry e
                    WHERE e.playlist_id = ?1 AND e.media_id = playlist_entry.media_id AND e.sort_order < playlist_entry.sort_order)
                """, id)
        }
    }

    /// Returns how many were removed.
    @discardableResult
    public func removeWatched(from id: UUID) throws -> Int {
        try write(.playlists) {
            let removed = try db.run("""
                DELETE FROM playlist_entry WHERE playlist_id = ? AND media_id IN (
                    SELECT m.id FROM media m JOIN position p ON p.media_key = m.key WHERE p.watched = 1)
                """, id)
            try removeUnusedMedia()
            return removed
        }
    }

    /// Adds everything in `source` to the end of `target`.
    @discardableResult
    public func mergePlaylist(_ source: UUID, into target: UUID, skippingDuplicates: Bool = true,
                              deletingSource: Bool = false, at date: Date = Date()) throws -> PlaylistAddResult {
        guard source != target else { throw LibraryError.invalidValue("a playlist cannot be merged into itself") }
        return try write(.playlists) {
            guard try playlist(source) != nil else { throw LibraryError.notFound }
            let items = try entries(of: source).map { ($0.item, date) }
            let result = try append(items, to: target, skippingDuplicates: skippingDuplicates)
            if deletingSource { try removePlaylist(source) }
            return result
        }
    }

    /// `search` matches titles and channel names. Items without the sorted value come last in either direction.
    /// Sensitive items are always left out.
    public func playlistEntries(_ id: UUID, sort: PlaylistSort = .manual, ascending: Bool = true, search: String = "") throws -> [PlaylistEntry] {
        try entries(of: id, sort: sort, ascending: ascending, search: search, condition: " AND m.sensitive = 0")
    }

    func entries(of id: UUID, sort: PlaylistSort = .manual, ascending: Bool = true, search: String = "",
                 condition: String = "") throws -> [PlaylistEntry] {
        let column = switch sort {
        case .manual: "e.sort_order"
        case .title: "m.title_fold"
        case .duration: "m.duration"
        case .published: "m.published_at"
        case .added: "e.added_at"
        case .channel: "m.channel_fold"
        }
        let match = searchCondition(search)
        return try db.query("""
            SELECT \(mediaColumns), \(progressColumns), e.id, e.added_at
            FROM playlist_entry e JOIN media m ON m.id = e.media_id LEFT JOIN position p ON p.media_key = m.key
            WHERE e.playlist_id = ?\(condition)\(match.sql)
            ORDER BY \(column) IS NULL, \(column) \(ascending ? "ASC" : "DESC"), e.sort_order
            """, arguments: [id] + match.arguments) { row in
            let i = mediaWidth + progressWidth
            return PlaylistEntry(id: row.int64(i), item: try mediaItem(row), addedAt: row.date(i + 1), progress: watchProgress(row, at: mediaWidth))
        }
    }

    public func playlistIDs(containing ref: MediaRef) throws -> Set<UUID> {
        Set(try db.query("""
            SELECT DISTINCT e.playlist_id FROM media m JOIN playlist_entry e ON e.media_id = m.id WHERE m.key = ?
            """, ref.key) { try $0.uuid(0) })
    }

    func insertPlaylist(_ id: UUID, name: String, createdAt: Date) throws {
        try db.run("INSERT INTO playlist SELECT ?, ?, ?, coalesce(max(sort_order) + 1, 0) FROM playlist", id, name, createdAt)
    }

    @discardableResult
    func append(_ items: [(MediaItem, addedAt: Date)], to id: UUID, skippingDuplicates: Bool) throws -> PlaylistAddResult {
        guard var next = try db.first("""
            SELECT coalesce((SELECT max(sort_order) + 1 FROM playlist_entry WHERE playlist_id = l.id), 0) FROM playlist l WHERE id = ?
            """, id, map: { $0.int(0) }) else { throw LibraryError.notFound }
        var present = Set(try db.query("SELECT media_id FROM playlist_entry WHERE playlist_id = ?", id) { $0.int64(0) })
        var result = PlaylistAddResult(added: 0, duplicates: [])
        for (item, addedAt) in items {
            let media = try upsert(item)
            if !present.insert(media).inserted {
                result.duplicates.append(item)
                if skippingDuplicates { continue }
            }
            try db.run("INSERT INTO playlist_entry(playlist_id, media_id, sort_order, added_at) VALUES (?, ?, ?, ?)", id, media, next, addedAt)
            next += 1
            result.added += 1
        }
        return result
    }

    private func removePlaylist(_ id: UUID) throws {
        guard try db.run("DELETE FROM playlist WHERE id = ?", id) > 0 else { throw LibraryError.notFound }
        try removeUnusedMedia()
    }
}
