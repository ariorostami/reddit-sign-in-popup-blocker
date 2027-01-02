import Foundation

/// One page of results. `next` is opaque to callers; pass it back to get the following page.
public struct Page<Element: Sendable>: Sendable {
    public var items: [Element]
    public var next: String?
    public init(items: [Element], next: String? = nil) { self.items = items; self.next = next }
}

public enum SearchResult: Identifiable, Hashable, Sendable {
    case media(MediaItem)
    case channel(ChannelInfo)
    public var id: String {
        switch self {
        case .media(let m): "m:" + m.id
        case .channel(let c): "c:" + c.id
        }
    }
}

public struct SearchQuery: Hashable, Codable, Sendable {
    public enum Scope: String, Codable, Sendable, CaseIterable { case media, channels }
    public enum Sort: String, Codable, Sendable, CaseIterable { case relevance, newest, mostViewed }
    public enum Length: String, Codable, Sendable, CaseIterable { case any, short, medium, long } // <4 min, 4–20, >20
    public enum Age: String, Codable, Sendable, CaseIterable { case any, day, week, month, year }
    public var text: String
    public var scope: Scope
    public var sort: Sort
    public var length: Length
    public var age: Age
    public init(text: String, scope: Scope = .media, sort: Sort = .relevance, length: Length = .any, age: Age = .any) {
        self.text = text; self.scope = scope; self.sort = sort; self.length = length; self.age = age
    }
}

public struct SourceCapabilities: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let search = Self(rawValue: 1 << 0)
    public static let channelSearch = Self(rawValue: 1 << 1)
    public static let trending = Self(rawValue: 1 << 2)
    public static let comments = Self(rawValue: 1 << 3)
    public static let searchSort = Self(rawValue: 1 << 4)
    public static let searchLength = Self(rawValue: 1 << 5)
    public static let searchAge = Self(rawValue: 1 << 6)
}

public enum ResolvedLink: Hashable, Sendable {
    case media(MediaRef, startAt: Double?)
    case channel(ChannelRef)
    /// A playlist on the source, returned as the items it holds.
    case playlist(name: String, items: [MediaItem])
}

public enum SourceError: Error, Equatable, Sendable {
    case notFound
    case unsupported
    case needsAPIKey
    case invalidAPIKey
    case quotaExceeded
    case rateLimited(retryAfter: Double?)
    case http(Int)
    case badData(String)
    case offline
}

public protocol MediaSource: Sendable {
    var id: SourceID { get }
    /// May change at run time (YouTube gains search once the user adds an API key).
    var capabilities: SourceCapabilities { get async }
    func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult>
    func trending(page: String?) async throws -> Page<MediaItem>
    func detail(_ ref: MediaRef) async throws -> MediaDetail
    func channel(_ ref: ChannelRef) async throws -> ChannelInfo
    func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem>
    /// Newest items for the subscription feed. Must be one cheap request.
    func latest(_ ref: ChannelRef) async throws -> [MediaItem]
    func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment>
    func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment>
    /// Returns nil when the URL does not belong to this source.
    func resolve(_ url: URL) async throws -> ResolvedLink?
}
