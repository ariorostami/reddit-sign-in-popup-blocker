import Foundation
import SkerryModel

/// The columns `mediaItem(_:at:)` reads, from `media AS m`.
let mediaColumns = """
    m.key, m.title, m.channel_key, m.channel_name, m.channel_avatar, m.thumbnail, m.web_url, \
    m.duration, m.published_at, m.view_count, m.kind, m.sensitive, m.summary
    """
/// How many columns `mediaColumns` names.
let mediaWidth = 13

func mediaItem(_ row: Row, at i: Int = 0) throws -> MediaItem {
    let ref = try mediaRef(row, i)
    guard let kind = MediaKind(rawValue: row.string(i + 10)) else { throw LibraryError.corruptRecord(ref.key) }
    var channel: ChannelSummary?
    if !row.isNull(i + 2) {
        channel = ChannelSummary(ref: try channelRef(row, i + 2), name: row.string(i + 3), avatarURL: row.url(i + 4))
    }
    return MediaItem(ref: ref, title: row.string(i + 1), channel: channel, thumbnailURL: row.url(i + 5), webURL: row.url(i + 6),
                     duration: row.optionalDouble(i + 7), publishedAt: row.optionalDate(i + 8), viewCount: row.optionalInt(i + 9),
                     kind: kind, isSensitive: row.bool(i + 11), summary: row.optionalString(i + 12))
}

func mediaRef(_ row: Row, _ i: Int) throws -> MediaRef {
    guard let ref = MediaRef(key: row.string(i)) else { throw LibraryError.corruptRecord(row.string(i)) }
    return ref
}

func channelRef(_ row: Row, _ i: Int) throws -> ChannelRef {
    guard let ref = ChannelRef(key: row.string(i)) else { throw LibraryError.corruptRecord(row.string(i)) }
    return ref
}

/// The key to store, provided it can be read back as the same reference.
func storableKey(_ ref: MediaRef) throws -> String {
    guard MediaRef(key: ref.key) == ref else { throw LibraryError.invalidReference(ref.key) }
    return ref.key
}

func storableKey(_ ref: ChannelRef) throws -> String {
    guard ChannelRef(key: ref.key) == ref else { throw LibraryError.invalidReference(ref.key) }
    return ref.key
}

/// Players report unknown durations as NaN, infinity or zero.
func known(_ duration: Double?) -> Double? { duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }

extension LibraryStore {
    /// Caches items. Details missing from the new copy are kept from the old one.
    /// Items are dropped again by clean-up once no list, queue or download refers to them.
    public func save(_ items: [MediaItem]) throws {
        try write { for item in items { try upsert(item) } }
    }

    public func media(for ref: MediaRef) throws -> MediaItem? {
        try db.first("SELECT \(mediaColumns) FROM media m WHERE m.key = ?", ref.key) { try mediaItem($0) }
    }

    /// Returns the row id. The caller provides the transaction.
    @discardableResult
    func upsert(_ item: MediaItem) throws -> Int64 {
        let c = item.channel
        // A plain "video" may come from a feed that cannot tell shorts apart. The sensitive mark is never lost,
        // for the same reason: a source that omits it is not saying the item is fine.
        let id = try db.first("""
            INSERT INTO media AS m (key, title, title_fold, channel_key, channel_name, channel_fold, channel_avatar, thumbnail, web_url,
                                    duration, published_at, view_count, kind, sensitive, summary)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET
                title = iif(excluded.title = '', m.title, excluded.title),
                title_fold = iif(excluded.title = '', m.title_fold, excluded.title_fold),
                channel_avatar = iif(excluded.channel_key IS NULL OR excluded.channel_key = m.channel_key,
                                     coalesce(excluded.channel_avatar, m.channel_avatar), excluded.channel_avatar),
                channel_key = coalesce(excluded.channel_key, m.channel_key),
                channel_name = iif(excluded.channel_name = '' AND excluded.channel_key = m.channel_key, m.channel_name,
                                   coalesce(excluded.channel_name, m.channel_name)),
                channel_fold = iif(excluded.channel_name = '' AND excluded.channel_key = m.channel_key, m.channel_fold,
                                   coalesce(excluded.channel_fold, m.channel_fold)),
                thumbnail = coalesce(excluded.thumbnail, m.thumbnail),
                web_url = coalesce(excluded.web_url, m.web_url),
                duration = coalesce(excluded.duration, m.duration),
                published_at = coalesce(excluded.published_at, m.published_at),
                view_count = coalesce(excluded.view_count, m.view_count),
                kind = iif(excluded.kind = 'video' AND m.kind = 'short', m.kind, excluded.kind),
                sensitive = max(excluded.sensitive, m.sensitive),
                summary = coalesce(excluded.summary, m.summary)
            RETURNING id
            """,
            try storableKey(item.ref), item.title, fold(item.title), try c.map { try storableKey($0.ref) }, c?.name, c.map { fold($0.name) },
            c?.avatarURL, item.thumbnailURL, item.webURL, known(item.duration), item.publishedAt, item.viewCount,
            item.kind.rawValue, item.isSensitive, item.summary) { $0.int64(0) }
        guard let id else { throw LibraryError.corruptRecord(item.ref.key) }
        return id
    }

    /// Forgets cached items that nothing refers to, so cleared history leaves no titles behind.
    func removeUnusedMedia() throws {
        try db.run("DELETE FROM media WHERE NOT (\(mediaIsUsed))")
    }
}

/// SQL that is true for rows of `media` that a list, the queue or a download refers to.
let mediaIsUsed = ["feed_item", "playlist_entry", "history", "download", "queue_item"]
    .map { "EXISTS (SELECT 1 FROM \($0) u WHERE u.media_id = media.id)" }.joined(separator: " OR ")
