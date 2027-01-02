import Foundation
import SkerryModel

/// The whole library except media files, for backups and imports. Saved as JSON with dates in seconds since 1970.
/// Every item a list mentions is described once, in `media`.
public struct LibrarySnapshot: Hashable, Codable, Sendable {
    public static let currentVersion = 1

    public struct Group: Hashable, Codable, Sendable {
        public var id: UUID
        public var name: String
        public var symbol: String
        /// Each must be in `subscriptions`, or already subscribed when merging.
        public var members: [ChannelRef]
        public init(id: UUID = UUID(), name: String, symbol: String, members: [ChannelRef]) {
            self.id = id; self.name = name; self.symbol = symbol; self.members = members
        }
    }

    public struct FeedItem: Hashable, Codable, Sendable {
        public var channel: ChannelRef
        public var media: MediaRef
        public var firstSeen: Date
        public init(channel: ChannelRef, media: MediaRef, firstSeen: Date) {
            self.channel = channel; self.media = media; self.firstSeen = firstSeen
        }
    }

    public struct Playlist: Hashable, Codable, Sendable {
        public struct Entry: Hashable, Codable, Sendable {
            public var media: MediaRef
            public var addedAt: Date
            public init(media: MediaRef, addedAt: Date) { self.media = media; self.addedAt = addedAt }
        }
        public var id: UUID
        public var name: String
        public var createdAt: Date
        public var entries: [Entry]
        public init(id: UUID = UUID(), name: String, createdAt: Date, entries: [Entry]) {
            self.id = id; self.name = name; self.createdAt = createdAt; self.entries = entries
        }
    }

    public struct HistoryItem: Hashable, Codable, Sendable {
        public var media: MediaRef
        public var lastPlayed: Date
        public var playCount: Int
        public init(media: MediaRef, lastPlayed: Date, playCount: Int) {
            self.media = media; self.lastPlayed = lastPlayed; self.playCount = playCount
        }
    }

    public struct Search: Hashable, Codable, Sendable {
        public var text: String
        public var lastUsed: Date
        public init(text: String, lastUsed: Date) { self.text = text; self.lastUsed = lastUsed }
    }

    /// Needs no entry in `media`.
    public struct Position: Hashable, Codable, Sendable {
        public var media: MediaRef
        public var progress: WatchProgress
        public init(media: MediaRef, progress: WatchProgress) { self.media = media; self.progress = progress }
    }

    public struct Download: Hashable, Codable, Sendable {
        public var id: UUID
        public var media: MediaRef
        public var option: DownloadOption
        public var fileName: String
        public var byteSize: Int64?
        public var receivedBytes: Int64
        public var state: DownloadState
        public var createdAt: Date
        public init(id: UUID, media: MediaRef, option: DownloadOption, fileName: String, byteSize: Int64?, receivedBytes: Int64,
                    state: DownloadState, createdAt: Date) {
            self.id = id; self.media = media; self.option = option; self.fileName = fileName; self.byteSize = byteSize
            self.receivedBytes = receivedBytes; self.state = state; self.createdAt = createdAt
        }
    }

    public struct Queue: Hashable, Codable, Sendable {
        public var items: [MediaRef]
        public var currentIndex: Int?
        public init(items: [MediaRef] = [], currentIndex: Int? = nil) { self.items = items; self.currentIndex = currentIndex }
    }

    public var version: Int
    public var createdAt: Date
    /// Passed through untouched: the app reads and applies them.
    public var settings: [String: String] = [:]
    public var media: [MediaItem] = []
    public var subscriptions: [ChannelSubscription] = []
    public var groups: [Group] = []
    public var feed: [FeedItem] = []
    public var playlists: [Playlist] = []
    public var history: [HistoryItem] = []
    public var searches: [Search] = []
    public var positions: [Position] = []
    public var downloads: [Download] = []
    public var blockedChannels: [BlockedChannel] = []
    public var blockedAuthors: [BlockedAuthor] = []
    public var filterRules: [StoredFilterRule] = []
    public var segments: [UserSegment] = []
    public var queue = Queue()

    /// An empty snapshot, for importers to fill.
    public init(createdAt: Date = Date()) {
        version = Self.currentVersion
        self.createdAt = createdAt
    }

    /// Sections may be missing, so that a hand-made file needs only what it holds.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func section<T: Decodable>(_ key: CodingKeys, or empty: T) throws -> T { try c.decodeIfPresent(T.self, forKey: key) ?? empty }
        version = try c.decode(Int.self, forKey: .version)
        guard version <= Self.currentVersion else { throw LibraryError.newerSnapshot(found: version, supported: Self.currentVersion) }
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        settings = try section(.settings, or: [:])
        media = try section(.media, or: [])
        subscriptions = try section(.subscriptions, or: [])
        groups = try section(.groups, or: [])
        feed = try section(.feed, or: [])
        playlists = try section(.playlists, or: [])
        history = try section(.history, or: [])
        searches = try section(.searches, or: [])
        positions = try section(.positions, or: [])
        downloads = try section(.downloads, or: [])
        blockedChannels = try section(.blockedChannels, or: [])
        blockedAuthors = try section(.blockedAuthors, or: [])
        filterRules = try section(.filterRules, or: [])
        segments = try section(.segments, or: [])
        queue = try section(.queue, or: Queue())
    }

    public init(jsonData: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        do {
            self = try decoder.decode(Self.self, from: jsonData)
        } catch let error as LibraryError {
            throw error
        } catch {
            throw LibraryError.invalidSnapshot("\(error)")
        }
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do { return try encoder.encode(self) } catch { throw LibraryError.invalidSnapshot("\(error)") }
    }
}

public enum RestoreMode: String, Sendable, CaseIterable {
    /// Adds what is missing. Where both sides have an entry, this device's settings and the more recent progress win.
    case merge
    /// Empties the library first. Downloads on this device stay, because their files do.
    case replace
}

extension LibraryStore {
    /// Includes sensitive items with their mark, so that a restored library still knows to hide them.
    public func snapshot(settings: [String: String] = [:], at date: Date = Date()) throws -> LibrarySnapshot {
        try db.transaction {
            var s = LibrarySnapshot(createdAt: date)
            s.settings = settings
            s.media = try db.query("SELECT \(mediaColumns) FROM media AS m WHERE EXISTS (SELECT 1 FROM media WHERE id = m.id AND (\(mediaIsUsed))) ORDER BY m.key") { try mediaItem($0) }
            s.subscriptions = try subscriptions()
            s.groups = try groups().map {
                .init(id: $0.id, name: $0.name, symbol: $0.symbol, members: try subscriptions(in: .group($0.id)).map(\.channel.ref))
            }
            s.feed = try db.query("""
                SELECT s.channel_key, m.key, f.first_seen FROM feed_item f JOIN media m ON m.id = f.media_id JOIN feed_source s USING(media_id)
                ORDER BY m.key, s.channel_key
                """) { .init(channel: try channelRef($0, 0), media: try mediaRef($0, 1), firstSeen: $0.date(2)) }
            s.playlists = try playlists().map {
                .init(id: $0.id, name: $0.name, createdAt: $0.createdAt,
                      entries: try entries(of: $0.id).map { .init(media: $0.item.ref, addedAt: $0.addedAt) })
            }
            s.history = try db.query("""
                SELECT m.key, h.last_played, h.play_count FROM history h JOIN media m ON m.id = h.media_id ORDER BY h.last_played DESC, m.key
                """) { .init(media: try mediaRef($0, 0), lastPlayed: $0.date(1), playCount: $0.int(2)) }
            s.searches = try db.query("SELECT text, last_used FROM search_history ORDER BY last_used DESC, fold") {
                .init(text: $0.string(0), lastUsed: $0.date(1))
            }
            s.positions = try db.query("SELECT media_key, \(progressColumns) FROM position p ORDER BY media_key") { row in
                watchProgress(row, at: 1).map { (row.string(0), $0) }
            }.compactMap { $0 }.map { key, progress in
                guard let ref = MediaRef(key: key) else { throw LibraryError.corruptRecord(key) }
                return .init(media: ref, progress: progress)
            }
            s.downloads = try downloads().map {
                .init(id: $0.id, media: $0.item.ref, option: $0.option, fileName: $0.fileName, byteSize: $0.byteSize,
                      receivedBytes: $0.receivedBytes, state: $0.state, createdAt: $0.createdAt)
            }
            s.blockedChannels = try blockedChannels()
            s.blockedAuthors = try blockedAuthors()
            s.filterRules = try filterRules()
            s.segments = try segments("", [])
            let queue = try db.query("SELECT m.key, q.is_current FROM queue_item q JOIN media m ON m.id = q.media_id ORDER BY q.sort_order") {
                (try mediaRef($0, 0), isCurrent: $0.bool(1))
            }
            s.queue = .init(items: queue.map(\.0), currentIndex: queue.firstIndex(where: \.isCurrent))
            return s
        }
    }

    /// All or nothing: on an error the library is as it was. Downloads arrive paused, since a backup holds no media files.
    public func restore(_ snapshot: LibrarySnapshot, mode: RestoreMode) throws {
        guard snapshot.version <= LibrarySnapshot.currentVersion else {
            throw LibraryError.newerSnapshot(found: snapshot.version, supported: LibrarySnapshot.currentVersion)
        }
        try db.transaction {
            if mode == .replace {
                for table in ["subscription", "channel_group", "feed_item", "playlist", "history", "search_history", "position",
                              "blocked_channel", "blocked_author", "filter_rule", "user_segment", "queue_item"] {
                    try db.run("DELETE FROM \(table)")
                }
            }
            try add(snapshot)
            try removeUnusedMedia()
        }
        announce(LibraryChange.allCases)
    }

    private func add(_ s: LibrarySnapshot) throws {
        for item in s.media {
            let current = try media(for: item.ref)
            try upsert(item)
            // What this device knows is newer than the backup; the backup only fills gaps.
            if let current { try upsert(current) }
        }
        func known(_ ref: MediaRef) throws -> MediaItem {
            guard let item = try media(for: ref) else { throw LibraryError.invalidSnapshot("\(ref.key) is used but not described") }
            return item
        }
        func rowID(_ ref: MediaRef) throws -> Int64 {
            guard let id = try db.first("SELECT id FROM media WHERE key = ?", ref.key, map: { $0.int64(0) }) else {
                throw LibraryError.invalidSnapshot("\(ref.key) is used but not described")
            }
            return id
        }

        for subscription in s.subscriptions { _ = try insert(subscription) }
        // Taken before any is added: groups in the backup that share a name stay apart.
        let existing = try groups()
        for group in s.groups {
            let match = existing.first { $0.id == group.id } ?? existing.first { $0.name == group.name }
            if match == nil { try insertGroup(group.id, name: group.name, symbol: group.symbol) }
            for member in group.members {
                do { try insertMember(member, of: match?.id ?? group.id) } catch LibraryError.notFound {
                    throw LibraryError.invalidSnapshot("\(member.key) is in a group but not subscribed")
                }
            }
        }
        let now = Date()
        for item in s.feed {
            guard try subscription(for: item.channel) != nil else {
                throw LibraryError.invalidSnapshot("\(item.channel.key) has feed items but is not subscribed")
            }
            try insertFeedItem(try known(item.media), channel: item.channel, firstSeen: item.firstSeen, now: now)
        }
        for list in s.playlists {
            let exists = try playlist(list.id) != nil
            if !exists { try insertPlaylist(list.id, name: list.name, createdAt: list.createdAt) }
            try append(try list.entries.map { (try known($0.media), $0.addedAt) }, to: list.id, skippingDuplicates: exists)
        }
        for h in s.history {
            try db.run("""
                INSERT INTO history VALUES (?, ?, ?) ON CONFLICT DO UPDATE SET
                    last_played = max(last_played, excluded.last_played), play_count = max(play_count, excluded.play_count)
                """, try rowID(h.media), h.lastPlayed, max(h.playCount, 1))
        }
        for search in s.searches {
            let text = search.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            try db.run("""
                INSERT INTO search_history VALUES (?, ?, ?) ON CONFLICT DO UPDATE SET last_used = max(last_used, excluded.last_used)
                """, fold(text), text, search.lastUsed)
        }
        for p in s.positions {
            if let current = try position(for: p.media), current.updatedAt >= p.progress.updatedAt { continue }
            var progress = p.progress
            progress.position = max(progress.position, 0)
            try put(progress, for: p.media)
        }
        // A file name in use belongs to a file on this device, which the backup's record must not claim.
        for d in s.downloads where try download(d.id) == nil && !isInUse(fileName: d.fileName) {
            try insert(DownloadRecord(id: d.id, item: try known(d.media), option: d.option, fileName: d.fileName, byteSize: d.byteSize,
                                      receivedBytes: 0, state: .paused, createdAt: d.createdAt))
        }
        for blocked in s.blockedChannels { try insert(blocked) }
        for blocked in s.blockedAuthors { try insert(blocked) }
        let rules = Set(try filterRules().map(\.id))
        for rule in s.filterRules where !rules.contains(rule.id) { try put(rule) }
        let segments = Set(try segments("", []).map(\.id))
        for segment in s.segments where !segments.contains(segment.id) { try put(segment) }
        if try db.first("SELECT 1 FROM queue_item LIMIT 1", map: { $0.int(0) }) == nil {
            try put(SavedQueue(items: try s.queue.items.map(known), currentIndex: s.queue.currentIndex))
        }
    }
}
