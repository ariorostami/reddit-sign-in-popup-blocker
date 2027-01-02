import Foundation
import SkerryModel

/// Marks where a page ended. New arrivals do not shift the pages after it.
public struct FeedCursor: Hashable, Sendable {
    let date: Double
    let mediaID: Int64
}

public struct FeedQuery: Hashable, Sendable {
    public var filter: SubscriptionFilter
    public var hideWatched: Bool
    public var hideShorts: Bool
    public var hideUpcoming: Bool
    public var limit: Int
    public var after: FeedCursor?
    public init(filter: SubscriptionFilter = .all, hideWatched: Bool = false, hideShorts: Bool = false, hideUpcoming: Bool = false,
                limit: Int = 60, after: FeedCursor? = nil) {
        self.filter = filter; self.hideWatched = hideWatched; self.hideShorts = hideShorts; self.hideUpcoming = hideUpcoming
        self.limit = limit; self.after = after
    }
}

public struct FeedEntry: Identifiable, Hashable, Sendable {
    public var item: MediaItem
    public var firstSeen: Date
    public var progress: WatchProgress?
    public var id: String { item.id }
    public init(item: MediaItem, firstSeen: Date, progress: WatchProgress? = nil) {
        self.item = item; self.firstSeen = firstSeen; self.progress = progress
    }
}

public struct FeedPage: Hashable, Sendable {
    /// Newest first.
    public var entries: [FeedEntry]
    /// Nil on the last page.
    public var next: FeedCursor?
    public init(entries: [FeedEntry], next: FeedCursor? = nil) { self.entries = entries; self.next = next }
}

public struct FeedCheck: Hashable, Sendable {
    public var lastChecked: Date?
    public var lastSuccess: Date?
    /// Failures in a row since the last success.
    public var failures: Int
    /// Nil means the channel is due now.
    public var nextCheck: Date?
    public init(lastChecked: Date? = nil, lastSuccess: Date? = nil, failures: Int = 0, nextCheck: Date? = nil) {
        self.lastChecked = lastChecked; self.lastSuccess = lastSuccess; self.failures = failures; self.nextCheck = nextCheck
    }
}

extension LibraryStore {
    /// Stores the result of a successful check and returns the items worth announcing: not seen before, not sensitive,
    /// and not older items that surfaced because the source dropped one. The first check of a channel returns none.
    /// Throws `.notFound` when the channel is not (or no longer) subscribed.
    @discardableResult
    public func saveFeed(_ items: [MediaItem], for channel: ChannelRef, at now: Date = Date(),
                         nextCheckIn: TimeInterval = 3_600) throws -> [MediaItem] {
        var inserted = false
        let fresh = try write {
            guard let check = try feedCheck(for: channel) else { throw LibraryError.notFound }
            let oldest = try db.first("""
                SELECT min(f.sort_date) FROM feed_source s JOIN feed_item f USING(media_id) WHERE s.channel_key = ?
                """, channel.key) { $0.optionalDate(0) } ?? nil
            var fresh: [MediaItem] = []
            for item in items {
                let isNew = try insertFeedItem(item, channel: channel, firstSeen: now, now: now)
                inserted = inserted || isNew
                let isBackfill = if let published = item.publishedAt, let oldest { published < oldest } else { false }
                guard isNew, check.lastSuccess != nil, !isBackfill else { continue }
                // Asked of the stored item: another list may have marked it when this feed does not.
                if try media(for: item.ref)?.isSensitive == false { fresh.append(item) }
            }
            try db.run("""
                UPDATE subscription SET last_checked = ?1, last_success = ?1, failures = 0, next_check = ?2 WHERE channel_key = ?3
                """, now, now.addingTimeInterval(nextCheckIn), channel.key)
            return fresh
        }
        // Most checks find nothing, and a refresh of every channel must not reload the screen each time.
        if inserted { announce([.feed]) }
        return fresh
    }

    /// Tries again after `retryAfter` (at most a day), or else after 15 minutes the first time and `nextCheckIn` from then on.
    /// The wait does not grow: YouTube's feeds fail at random, and a growing wait would leave small channels days behind.
    public func recordFeedFailure(for channel: ChannelRef, at now: Date = Date(), retryAfter: TimeInterval? = nil,
                                  nextCheckIn: TimeInterval = 3_600) throws {
        try write {
            guard let check = try feedCheck(for: channel) else { throw LibraryError.notFound }
            let normal = check.failures == 0 ? min(900, nextCheckIn) : nextCheckIn
            let wait = if let retryAfter, !retryAfter.isNaN { min(max(retryAfter, 0), 86_400) } else { normal }
            try db.run("UPDATE subscription SET last_checked = ?, failures = ?, next_check = ? WHERE channel_key = ?",
                       now, check.failures + 1, now.addingTimeInterval(wait), channel.key)
        }
    }

    public func feedCheck(for channel: ChannelRef) throws -> FeedCheck? {
        try db.first("SELECT last_checked, last_success, failures, next_check FROM subscription WHERE channel_key = ?", channel.key) {
            FeedCheck(lastChecked: $0.optionalDate(0), lastSuccess: $0.optionalDate(1), failures: $0.int(2), nextCheck: $0.optionalDate(3))
        }
    }

    /// Channels never checked first, then those checked longest ago. Pass `.distantFuture` to get every channel for a manual refresh.
    public func dueChannels(at now: Date = Date(), limit: Int? = nil) throws -> [ChannelSubscription] {
        // A check in the future means the clock was set back since; waiting for that time could take years.
        let keys = try db.query("""
            SELECT channel_key FROM subscription WHERE next_check IS NULL OR next_check <= ?1 OR last_checked > ?1
            ORDER BY last_checked, channel_key LIMIT ?2
            """, now, limit ?? -1) { try channelRef($0, 0) }
        return try keys.compactMap { try subscription(for: $0) }
    }

    /// Sensitive items are always left out.
    public func feed(_ query: FeedQuery = FeedQuery()) throws -> FeedPage {
        let limit = min(max(query.limit, 0), Int.max - 1)
        var conditions = ["m.sensitive = 0"], arguments: [(any SQLBindable)?] = []
        if let after = query.after {
            conditions.append("(f.sort_date, f.media_id) < (?, ?)")
            arguments += [after.date, after.mediaID]
        }
        if query.hideShorts { conditions.append("m.kind <> 'short'") }
        if query.hideUpcoming { conditions.append("m.kind <> 'upcoming'") }
        switch query.filter {
        case .all: break
        case .group(let id):
            conditions.append("f.media_id IN (SELECT s.media_id FROM group_member g JOIN feed_source s USING(channel_key) WHERE g.group_id = ?)")
            arguments.append(id)
        case .ungrouped:
            conditions.append("""
                f.media_id IN (SELECT s.media_id FROM feed_source s
                               WHERE NOT EXISTS (SELECT 1 FROM group_member g WHERE g.channel_key = s.channel_key))
                """)
        }
        if query.hideWatched { conditions.append("p.watched IS NOT 1") }
        // CROSS JOIN fixes the join order: walk the date index and stop at the limit.
        let rows = try db.query("""
            SELECT \(mediaColumns), \(progressColumns), f.first_seen, f.sort_date, f.media_id
            FROM feed_item f CROSS JOIN media m ON m.id = f.media_id LEFT JOIN position p ON p.media_key = m.key
            WHERE \(conditions.joined(separator: " AND "))
            ORDER BY f.sort_date DESC, f.media_id DESC LIMIT ?
            """, arguments: arguments + [limit + 1]) { row in
            let i = mediaWidth + progressWidth
            return (FeedEntry(item: try mediaItem(row), firstSeen: row.date(i), progress: watchProgress(row, at: mediaWidth)),
                    FeedCursor(date: row.double(i + 1), mediaID: row.int64(i + 2)))
        }
        let page = rows.prefix(limit)
        return FeedPage(entries: page.map(\.0), next: rows.count > limit ? page.last?.1 : nil)
    }

    /// Returns true when no channel had brought this item before.
    /// Items without a date, or dated after `now`, are placed where they were first seen. Otherwise a wrong date would pin one to the top.
    @discardableResult
    func insertFeedItem(_ item: MediaItem, channel: ChannelRef, firstSeen: Date, now: Date) throws -> Bool {
        let id = try upsert(item)
        let isNew = try db.run("""
            INSERT INTO feed_item SELECT id, iif(published_at <= ?1, published_at, ?2), ?2 FROM media WHERE id = ?3 ON CONFLICT DO NOTHING
            """, now, firstSeen, id) > 0
        if !isNew {
            try db.run("""
                UPDATE feed_item SET sort_date = m.published_at FROM media m
                WHERE m.id = ?1 AND media_id = ?1 AND m.published_at <= ?2 AND sort_date <> m.published_at
                """, id, now)
        }
        try db.run("INSERT INTO feed_source VALUES (?, ?) ON CONFLICT DO NOTHING", channel.key, id)
        try db.run("""
            UPDATE subscription SET latest_upload = f.sort_date FROM feed_item f
            WHERE f.media_id = ? AND channel_key = ? AND (latest_upload IS NULL OR latest_upload < f.sort_date)
            """, id, channel.key)
        return isNew
    }
}
