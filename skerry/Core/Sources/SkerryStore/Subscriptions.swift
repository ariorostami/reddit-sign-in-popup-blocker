import Foundation
import SkerryModel

public struct ChannelSubscription: Identifiable, Hashable, Codable, Sendable {
    public var channel: ChannelSummary
    public var dateAdded: Date
    /// Announce new items from this channel.
    public var notify: Bool
    /// Seconds to skip at the start and end of every item.
    public var trimStart: Double
    public var trimEnd: Double
    /// Nil means the app's default speed.
    public var playbackSpeed: Double?
    /// Date of the newest item seen in the feed.
    public var latestUpload: Date?
    public var id: String { channel.ref.key }
    public init(channel: ChannelSummary, dateAdded: Date, notify: Bool = false, trimStart: Double = 0, trimEnd: Double = 0,
                playbackSpeed: Double? = nil, latestUpload: Date? = nil) {
        self.channel = channel; self.dateAdded = dateAdded; self.notify = notify; self.trimStart = trimStart; self.trimEnd = trimEnd
        self.playbackSpeed = playbackSpeed; self.latestUpload = latestUpload
    }
}

public struct ChannelGroup: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// SF Symbol name.
    public var symbol: String
    public var memberCount: Int
    public init(id: UUID, name: String, symbol: String, memberCount: Int = 0) {
        self.id = id; self.name = name; self.symbol = symbol; self.memberCount = memberCount
    }
}

/// Which subscriptions a list or the feed covers.
public enum SubscriptionFilter: Hashable, Sendable {
    case all
    case group(UUID)
    /// Channels that are in no group.
    case ungrouped
}

public enum SubscriptionSort: String, Codable, Sendable, CaseIterable {
    /// A to Z.
    case name
    /// Newest first.
    case dateAdded, latestUpload
}

private let subscriptionColumns = "s.channel_key, s.name, s.avatar, s.date_added, s.notify, s.trim_start, s.trim_end, s.speed, s.latest_upload"

private func channelSubscription(_ row: Row) throws -> ChannelSubscription {
    ChannelSubscription(channel: ChannelSummary(ref: try channelRef(row, 0), name: row.string(1), avatarURL: row.url(2)), dateAdded: row.date(3),
                        notify: row.bool(4), trimStart: row.double(5), trimEnd: row.double(6), playbackSpeed: row.optionalDouble(7),
                        latestUpload: row.optionalDate(8))
}

private func checkTrim(_ start: Double, _ end: Double) throws {
    guard start.isFinite, end.isFinite, start >= 0, end >= 0 else { throw LibraryError.invalidValue("trim \(start), \(end)") }
}

private func checkSpeed(_ speed: Double?) throws {
    if let speed, !(speed.isFinite && speed > 0) { throw LibraryError.invalidValue("speed \(speed)") }
}

extension LibraryStore {
    /// Returns false when already subscribed, which changes nothing.
    @discardableResult
    public func subscribe(to channel: ChannelSummary, at date: Date = Date()) throws -> Bool {
        try subscribe(to: [channel], at: date) == 1
    }

    /// Returns how many were new.
    @discardableResult
    public func subscribe(to channels: [ChannelSummary], at date: Date = Date()) throws -> Int {
        try write(.subscriptions) {
            try channels.count { try insert(ChannelSubscription(channel: $0, dateAdded: date)) }
        }
    }

    /// Also removes the channel's items from the feed.
    @discardableResult
    public func unsubscribe(from ref: ChannelRef) throws -> Bool {
        try write(.subscriptions, .feed) {
            guard try db.run("DELETE FROM subscription WHERE channel_key = ?", ref.key) > 0 else { return false }
            try db.run("DELETE FROM feed_item WHERE NOT EXISTS (SELECT 1 FROM feed_source s WHERE s.media_id = feed_item.media_id)")
            try removeUnusedMedia()
            return true
        }
    }

    public func subscription(for ref: ChannelRef) throws -> ChannelSubscription? {
        try db.first("SELECT \(subscriptionColumns) FROM subscription s WHERE s.channel_key = ?", ref.key, map: channelSubscription)
    }

    public func subscriptions(in filter: SubscriptionFilter = .all, sort: SubscriptionSort = .name) throws -> [ChannelSubscription] {
        let found: [ChannelSubscription]
        switch filter {
        case .all:
            found = try db.query("SELECT \(subscriptionColumns) FROM subscription s", map: channelSubscription)
        case .group(let id):
            found = try db.query("""
                SELECT \(subscriptionColumns) FROM group_member g JOIN subscription s USING(channel_key) WHERE g.group_id = ?
                """, id, map: channelSubscription)
        case .ungrouped:
            found = try db.query("""
                SELECT \(subscriptionColumns) FROM subscription s
                WHERE NOT EXISTS (SELECT 1 FROM group_member g WHERE g.channel_key = s.channel_key)
                """, map: channelSubscription)
        }
        let byName = found.map { (fold($0.channel.name), $0) }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
        switch sort {
        case .name: return byName
        case .dateAdded: return byName.sorted { $0.dateAdded > $1.dateAdded }
        case .latestUpload: return byName.sorted { ($0.latestUpload ?? .distantPast) > ($1.latestUpload ?? .distantPast) }
        }
    }

    public func setNotify(_ on: Bool, for ref: ChannelRef) throws {
        try updateSubscription("notify = ?", [on], ref)
    }

    public func setTrim(start: Double, end: Double, for ref: ChannelRef) throws {
        try checkTrim(start, end)
        try updateSubscription("trim_start = ?, trim_end = ?", [start, end], ref)
    }

    public func setPlaybackSpeed(_ speed: Double?, for ref: ChannelRef) throws {
        try checkSpeed(speed)
        try updateSubscription("speed = ?", [speed], ref)
    }

    /// Takes over a changed name or picture. Does nothing when not subscribed.
    public func updateChannel(_ channel: ChannelSummary) throws {
        let changed = try db.run("""
            UPDATE subscription SET name = coalesce(?1, name), avatar = coalesce(?2, avatar)
            WHERE channel_key = ?3 AND (name <> ?1 OR avatar IS NOT coalesce(?2, avatar))
            """, channel.name.isEmpty ? nil : channel.name, channel.avatarURL, channel.ref.key)
        if changed > 0 { announce([.subscriptions]) }
    }

    private func updateSubscription(_ assignment: String, _ values: [(any SQLBindable)?], _ ref: ChannelRef) throws {
        try write(.subscriptions) {
            let changed = try db.query("UPDATE subscription SET \(assignment) WHERE channel_key = ? RETURNING 1", arguments: values + [ref.key]) { $0.int(0) }
            guard !changed.isEmpty else { throw LibraryError.notFound }
        }
    }

    /// Returns false when the channel is already there.
    func insert(_ s: ChannelSubscription) throws -> Bool {
        try checkTrim(s.trimStart, s.trimEnd)
        try checkSpeed(s.playbackSpeed)
        return try db.run("""
            INSERT INTO subscription(channel_key, name, avatar, date_added, notify, trim_start, trim_end, speed, latest_upload)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING
            """, try storableKey(s.channel.ref), s.channel.name, s.channel.avatarURL, s.dateAdded, s.notify, s.trimStart, s.trimEnd,
            s.playbackSpeed, s.latestUpload) > 0
    }
}

// MARK: - Groups

extension LibraryStore {
    public func groups() throws -> [ChannelGroup] {
        try db.query("""
            SELECT id, name, symbol, (SELECT count(*) FROM group_member WHERE group_id = id) FROM channel_group ORDER BY sort_order
            """) { ChannelGroup(id: try $0.uuid(0), name: $0.string(1), symbol: $0.string(2), memberCount: $0.int(3)) }
    }

    @discardableResult
    public func createGroup(name: String, symbol: String) throws -> ChannelGroup {
        let group = ChannelGroup(id: UUID(), name: name, symbol: symbol)
        try write(.subscriptions) { try insertGroup(group.id, name: name, symbol: symbol) }
        return group
    }

    public func updateGroup(_ id: UUID, name: String, symbol: String) throws {
        try write(.subscriptions) {
            guard try db.run("UPDATE channel_group SET name = ?, symbol = ? WHERE id = ?", name, symbol, id) > 0 else { throw LibraryError.notFound }
        }
    }

    /// The channels stay subscribed.
    public func deleteGroup(_ id: UUID) throws {
        try write(.subscriptions) {
            guard try db.run("DELETE FROM channel_group WHERE id = ?", id) > 0 else { throw LibraryError.notFound }
        }
    }

    /// Groups left out of `ids` follow the listed ones.
    public func reorderGroups(_ ids: [UUID]) throws {
        try write(.subscriptions) { try reorder("channel_group", ids, in: db) }
    }

    public func addToGroup(_ id: UUID, channels: [ChannelRef]) throws {
        try write(.subscriptions) { for ref in channels { try insertMember(ref, of: id) } }
    }

    public func removeFromGroup(_ id: UUID, channels: [ChannelRef]) throws {
        try write(.subscriptions) {
            for ref in channels { try db.run("DELETE FROM group_member WHERE group_id = ? AND channel_key = ?", id, ref.key) }
        }
    }

    /// Replaces the group's members.
    public func setMembers(_ channels: [ChannelRef], of id: UUID) throws {
        try write(.subscriptions) {
            try db.run("DELETE FROM group_member WHERE group_id = ?", id)
            for ref in channels { try insertMember(ref, of: id) }
        }
    }

    public func groupIDs(containing ref: ChannelRef) throws -> Set<UUID> {
        Set(try db.query("SELECT group_id FROM group_member WHERE channel_key = ?", ref.key) { try $0.uuid(0) })
    }

    func insertGroup(_ id: UUID, name: String, symbol: String) throws {
        try db.run("""
            INSERT INTO channel_group SELECT ?, ?, ?, coalesce(max(sort_order) + 1, 0) FROM channel_group
            """, id, name, symbol)
    }

    func insertMember(_ ref: ChannelRef, of group: UUID) throws {
        let bothExist = try db.first("""
            SELECT EXISTS(SELECT 1 FROM subscription WHERE channel_key = ?) AND EXISTS(SELECT 1 FROM channel_group WHERE id = ?)
            """, ref.key, group) { $0.bool(0) }
        guard bothExist == true else { throw LibraryError.notFound }
        try db.run("INSERT INTO group_member VALUES (?, ?) ON CONFLICT DO NOTHING", group, ref.key)
    }
}
