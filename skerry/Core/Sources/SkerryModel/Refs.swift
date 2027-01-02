import Foundation

/// Where a piece of media comes from.
public enum SourceID: String, Codable, Sendable, CaseIterable, Hashable {
    case peertube, ccc, podcast, archive, youtube
    /// Files the user imported from the Files app.
    case local

    public var displayName: String {
        switch self {
        case .peertube: "PeerTube"
        case .ccc: "media.ccc.de"
        case .podcast: "Podcasts & RSS"
        case .archive: "Internet Archive"
        case .youtube: "YouTube"
        case .local: "My Files"
        }
    }

    /// True when Skerry plays the stream itself, which is what makes background audio,
    /// Picture in Picture, gestures, bullet comments and downloads possible.
    /// YouTube is only ever played through its official embedded player.
    public var usesNativePlayer: Bool { self != .youtube }
}

/// Identity of a playable item. `host` is the PeerTube instance, and empty for every other source.
/// For podcasts `id` is `<feed URL>\n<guid>`; see `podcast(feed:guid:)`.
public struct MediaRef: Hashable, Codable, Sendable {
    public var source: SourceID
    public var host: String
    public var id: String
    public init(_ source: SourceID, host: String = "", id: String) {
        self.source = source; self.host = host.lowercased(); self.id = id
    }
    /// Stable single-string form, used as the database key.
    public var key: String { "\(source.rawValue)|\(host)|\(id)" }
    public init?(key: String) {
        guard let p = RefKey.split(key) else { return nil }
        self.init(p.0, host: p.1, id: p.2)
    }
    public static func podcast(feed: String, guid: String) -> MediaRef {
        MediaRef(.podcast, id: feed + "\n" + guid)
    }
    /// Feed URL and guid for a podcast episode; nil for other sources.
    public var podcastParts: (feed: String, guid: String)? {
        guard source == .podcast, let nl = id.firstIndex(of: "\n") else { return nil }
        return (String(id[..<nl]), String(id[id.index(after: nl)...]))
    }
}

/// Identity of a channel, show or collection. Podcast: `id` is the feed URL.
/// PeerTube: `id` is the channel name without host. CCC: conference acronym. Archive: collection or creator id.
public struct ChannelRef: Hashable, Codable, Sendable {
    public var source: SourceID
    public var host: String
    public var id: String
    public init(_ source: SourceID, host: String = "", id: String) {
        self.source = source; self.host = host.lowercased(); self.id = id
    }
    public var key: String { "\(source.rawValue)|\(host)|\(id)" }
    public init?(key: String) {
        guard let p = RefKey.split(key) else { return nil }
        self.init(p.0, host: p.1, id: p.2)
    }
}

enum RefKey {
    static func split(_ key: String) -> (SourceID, String, String)? {
        guard let a = key.firstIndex(of: "|"), let source = SourceID(rawValue: String(key[..<a])) else { return nil }
        let rest = key[key.index(after: a)...]
        guard let b = rest.firstIndex(of: "|") else { return nil }
        let id = String(rest[rest.index(after: b)...])
        guard !id.isEmpty else { return nil }
        return (source, String(rest[..<b]), id)
    }
}
