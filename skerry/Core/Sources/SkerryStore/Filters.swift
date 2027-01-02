import Foundation
import SkerryModel

public struct BlockedChannel: Identifiable, Hashable, Codable, Sendable {
    public var channel: ChannelSummary
    public var blockedAt: Date
    public var id: String { channel.ref.key }
    public init(channel: ChannelSummary, blockedAt: Date) { self.channel = channel; self.blockedAt = blockedAt }
}

public struct BlockedAuthor: Identifiable, Hashable, Codable, Sendable {
    public var source: SourceID
    /// `Comment.authorID`.
    public var authorID: String
    public var name: String
    public var blockedAt: Date
    public var id: String { "\(source.rawValue)|\(authorID)" }
    public init(source: SourceID, authorID: String, name: String, blockedAt: Date = Date()) {
        self.source = source; self.authorID = authorID; self.name = name; self.blockedAt = blockedAt
    }
}

/// A filter as saved. Applying it is SkerryLogic's business.
public struct StoredFilterRule: Identifiable, Hashable, Codable, Sendable {
    public enum Field: String, Codable, Sendable, CaseIterable { case title, channel, comment }
    /// Lists the rule applies to. The raw values are those of SkerryLogic's `FilterScope`.
    public enum Scope: String, Codable, Sendable, CaseIterable { case search, trending, related, channel, feed, playlist, comments }
    public var id: UUID
    public var pattern: String
    public var isRegex: Bool
    public var field: Field
    public var scopes: Set<Scope>
    public var isEnabled: Bool
    public init(id: UUID = UUID(), pattern: String, isRegex: Bool, field: Field, scopes: Set<Scope>, isEnabled: Bool = true) {
        self.id = id; self.pattern = pattern; self.isRegex = isRegex; self.field = field; self.scopes = scopes; self.isEnabled = isEnabled
    }
}

/// A part of an item the user wants skipped.
public struct UserSegment: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var media: MediaRef
    /// Seconds.
    public var start: Double
    public var end: Double
    public var label: String
    public init(id: UUID = UUID(), media: MediaRef, start: Double, end: Double, label: String) {
        self.id = id; self.media = media; self.start = start; self.end = end; self.label = label
    }
}

extension LibraryStore {
    /// Most recently blocked first.
    public func blockedChannels() throws -> [BlockedChannel] {
        try db.query("SELECT channel_key, name, avatar, blocked_at FROM blocked_channel ORDER BY blocked_at DESC, channel_key") {
            BlockedChannel(channel: ChannelSummary(ref: try channelRef($0, 0), name: $0.string(1), avatarURL: $0.url(2)), blockedAt: $0.date(3))
        }
    }

    public func block(_ channel: ChannelSummary, at date: Date = Date()) throws {
        try write(.filters) { try insert(BlockedChannel(channel: channel, blockedAt: date)) }
    }

    public func unblock(_ ref: ChannelRef) throws {
        try write(.filters) { try db.run("DELETE FROM blocked_channel WHERE channel_key = ?", ref.key) }
    }

    /// Most recently blocked first.
    public func blockedAuthors() throws -> [BlockedAuthor] {
        try db.query("SELECT source, author_id, name, blocked_at FROM blocked_author ORDER BY blocked_at DESC, source, author_id") {
            guard let source = SourceID(rawValue: $0.string(0)) else { throw LibraryError.corruptRecord($0.string(0)) }
            return BlockedAuthor(source: source, authorID: $0.string(1), name: $0.string(2), blockedAt: $0.date(3))
        }
    }

    public func block(_ author: BlockedAuthor) throws {
        try write(.filters) { try insert(author) }
    }

    public func unblockAuthor(_ authorID: String, source: SourceID) throws {
        try write(.filters) { try db.run("DELETE FROM blocked_author WHERE source = ? AND author_id = ?", source.rawValue, authorID) }
    }

    /// In the order they were made.
    public func filterRules() throws -> [StoredFilterRule] {
        try db.query("SELECT id, pattern, is_regex, field, scopes, enabled FROM filter_rule ORDER BY rowid") {
            let id = try $0.uuid(0)
            let names = $0.string(4).split(separator: ",")
            let scopes = names.compactMap { StoredFilterRule.Scope(rawValue: String($0)) }
            guard let field = StoredFilterRule.Field(rawValue: $0.string(3)), scopes.count == names.count else {
                throw LibraryError.corruptRecord(id.uuidString)
            }
            return StoredFilterRule(id: id, pattern: $0.string(1), isRegex: $0.bool(2), field: field, scopes: Set(scopes), isEnabled: $0.bool(5))
        }
    }

    /// Adds the rule, or replaces the one with its id.
    public func save(_ rule: StoredFilterRule) throws {
        try write(.filters) { try put(rule) }
    }

    public func deleteFilterRule(_ id: UUID) throws {
        try write(.filters) { try db.run("DELETE FROM filter_rule WHERE id = ?", id) }
    }

    /// By start time.
    public func segments(for ref: MediaRef) throws -> [UserSegment] {
        try segments("WHERE media_key = ?", [ref.key])
    }

    /// Adds the segment, or replaces the one with its id.
    public func save(_ segment: UserSegment) throws {
        try write(.filters) { try put(segment) }
    }

    public func deleteSegment(_ id: UUID) throws {
        try write(.filters) { try db.run("DELETE FROM user_segment WHERE id = ?", id) }
    }

    func segments(_ condition: String, _ arguments: [(any SQLBindable)?]) throws -> [UserSegment] {
        try db.query("SELECT id, media_key, start, end, label FROM user_segment \(condition) ORDER BY media_key, start, id", arguments: arguments) {
            UserSegment(id: try $0.uuid(0), media: try mediaRef($0, 1), start: $0.double(2), end: $0.double(3), label: $0.string(4))
        }
    }

    func put(_ rule: StoredFilterRule) throws {
        try db.run("""
            INSERT INTO filter_rule(id, pattern, is_regex, field, scopes, enabled) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET pattern = excluded.pattern, is_regex = excluded.is_regex, field = excluded.field,
                                          scopes = excluded.scopes, enabled = excluded.enabled
            """, rule.id, rule.pattern, rule.isRegex, rule.field.rawValue, rule.scopes.map(\.rawValue).sorted().joined(separator: ","), rule.isEnabled)
    }

    func put(_ s: UserSegment) throws {
        guard s.start.isFinite, s.end.isFinite, s.start >= 0, s.start < s.end else { throw LibraryError.invalidValue("segment \(s.start)-\(s.end)") }
        try db.run("INSERT OR REPLACE INTO user_segment VALUES (?, ?, ?, ?, ?)", s.id, try storableKey(s.media), s.start, s.end, s.label)
    }

    func insert(_ b: BlockedChannel) throws {
        try db.run("INSERT INTO blocked_channel VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING",
                   try storableKey(b.channel.ref), b.channel.name, b.channel.avatarURL, b.blockedAt)
    }

    func insert(_ b: BlockedAuthor) throws {
        try db.run("INSERT INTO blocked_author VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING", b.source.rawValue, b.authorID, b.name, b.blockedAt)
    }
}
