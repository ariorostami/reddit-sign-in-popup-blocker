import Foundation
import SkerryModel

public struct PodcastSource: MediaSource {
    public let id = SourceID.podcast
    public var capabilities: SourceCapabilities { [.search, .channelSearch] }

    private static let pageSize = 50
    private let http: any HTTPClient
    private let cache: FeedCache
    private let country: String

    /// `country` is the two-letter Apple directory to search.
    public init(http: any HTTPClient, country: String = "US") {
        self.http = http; self.country = country; cache = FeedCache(http: http)
    }

    /// Finds shows, whatever the query's scope: results are always `.channel`.
    /// Apple's directory only supplies the feed address, name and store link; its terms tie the artwork and
    /// previews to promoting the store, so everything else comes from the show's own feed.
    public func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        let found = try await apple("search", [("term", query.text), ("media", "podcast"), ("entity", "podcast"), ("limit", "50"), ("country", country)])
        var seen = Set<URL>()
        return Page(items: found.compactMap { r in
            guard let feed = r["feedUrl"].url(), seen.insert(feed).inserted, let name = r["collectionName"].string ?? r["trackName"].string else { return nil }
            return .channel(ChannelInfo(summary: ChannelSummary(ref: ChannelRef(.podcast, id: feed.absoluteString), name: name),
                                        webURL: (r["trackViewUrl"].string ?? r["collectionViewUrl"].string).flatMap { SourceURL.parse($0) }))
        })
    }

    private func apple(_ call: String, _ query: [(String, String)]) async throws -> [SourceJSON] {
        try SourceJSON(data: try await http.get(try SourceURL.make("itunes.apple.com", [call], query)).data)["results"].array
    }

    public func trending(page: String?) async throws -> Page<MediaItem> { throw SourceError.unsupported }

    // MARK: Shows and episodes

    /// How long an opened feed is reused before asking the server again.
    private static let reuse: TimeInterval = 300

    private func feed(_ address: String, maxAge: TimeInterval = reuse) async throws -> PodcastFeed {
        guard let url = SourceURL.parse(address) else { throw SourceError.badData("feed address") }
        return try await cache.feed(url, maxAge: maxAge)
    }

    public func channel(_ ref: ChannelRef) async throws -> ChannelInfo {
        let f = try await feed(ref.id)
        return ChannelInfo(summary: Self.summary(f, ref), descriptionText: f.description, webURL: f.link)
    }

    public func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> {
        guard let start = Int(page ?? "0"), start >= 0 else { throw SourceError.badData("page token") }
        let f = try await feed(ref.id, maxAge: page == nil ? 0 : Self.reuse)
        let summary = Self.summary(f, ref), end = start + Self.pageSize
        return Page(items: f.episodes.dropFirst(start).prefix(Self.pageSize).map { Self.item($0, f, summary) },
                    next: end < f.episodes.count ? String(end) : nil)
    }

    public func latest(_ ref: ChannelRef) async throws -> [MediaItem] { try await channelItems(ref, page: nil).items }

    public func detail(_ ref: MediaRef) async throws -> MediaDetail {
        guard let (address, guid) = ref.podcastParts else { throw SourceError.badData("podcast reference") }
        var f = try await feed(address)
        if !f.episodes.contains(where: { $0.guid == guid }) { f = try await feed(address, maxAge: 0) }
        guard let e = f.episodes.first(where: { $0.guid == guid }) else { throw SourceError.notFound }
        let summary = Self.summary(f, ChannelRef(.podcast, id: address))

        let chapters = try await optionalPart("podcast chapters", fallback: [Chapter]()) {
            guard let url = e.chaptersURL else { return [] }
            return Self.chapters(try SourceJSON(data: try await http.get(url).data))
        }
        let label = e.isVideo ? "Video" : "Audio"
        let isHLS = e.fileExtension == "m3u8"
        // A playlist is not a file to save.
        let downloads = isHLS ? [] : [DownloadOption(url: e.mediaURL, label: label, fileExtension: e.fileExtension,
                                                     byteSize: e.byteSize, isAudioOnly: !e.isVideo, permission: .feedEnclosure)]
        return MediaDetail(
            item: Self.item(e, f, summary), descriptionText: e.description ?? "",
            playback: .streams([StreamOption(url: e.mediaURL, label: label, isAudioOnly: !e.isVideo, isHLS: isHLS)]),
            chapters: chapters, captions: e.transcripts,
            // itunes:explicit mostly means strong language, which Apple's own app shows too, so it is a label and not `isSensitive`.
            tags: e.isExplicit ? ["Explicit"] : [],
            downloads: downloads, related: f.episodes.filter { $0.guid != guid }.prefix(10).map { Self.item($0, f, summary) })
    }

    private static func chapters(_ j: SourceJSON) -> [Chapter] {
        j["chapters"].array.compactMap { c in
            guard let start = c["startTime"].double, let title = c["title"].string, c["toc"].bool != false else { return nil }
            return Chapter(start: start, title: title)
        }.sorted { $0.start < $1.start }
    }

    private static func summary(_ f: PodcastFeed, _ ref: ChannelRef) -> ChannelSummary {
        ChannelSummary(ref: ref, name: f.title, avatarURL: f.imageURL)
    }

    private static func item(_ e: PodcastEpisode, _ f: PodcastFeed, _ channel: ChannelSummary) -> MediaItem {
        MediaItem(ref: .podcast(feed: channel.ref.id, guid: e.guid), title: e.title, channel: channel, thumbnailURL: e.imageURL ?? f.imageURL,
                  webURL: e.link, duration: e.duration, publishedAt: e.publishedAt, kind: e.isVideo ? .video : .audio,
                  summary: e.description.map { String($0.prefix(300)) })
    }

    public func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }
    public func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }

    // MARK: Links

    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        if url.host()?.lowercased() == "podcasts.apple.com" { return try await resolveApple(url) }
        guard let feed = Self.feedAddress(url) else { return nil }
        do {
            let f = try await cache.feed(feed, maxAge: Self.reuse)
            return f.episodes.isEmpty ? nil : .channel(ChannelRef(.podcast, id: feed.absoluteString))
        } catch SourceError.badData {
            return nil // looked like a feed, but is an ordinary page
        }
    }

    /// The web address of a URL that looks like a feed. Only these are fetched, so pasting any other link costs no request.
    private static func feedAddress(_ url: URL) -> URL? {
        var s = url.absoluteString
        let scheme = url.scheme?.lowercased() ?? ""
        let isFeedScheme = ["feed", "podcast", "pcast", "itpc"].contains(scheme)
        if isFeedScheme {
            s = String(s.dropFirst(scheme.count + 1))
            if s.hasPrefix("//") { s = "https:" + s }
        }
        guard let web = SourceURL.parse(s) else { return nil }
        let host = web.host()?.lowercased() ?? "", parts = SourceURL.path(web).map { $0.lowercased() }
        let looksLikeFeed = ["rss", "xml", "atom", "rdf"].contains(web.pathExtension.lowercased())
            || parts.contains { ["feed", "feeds", "rss", "atom", "podcast.xml"].contains($0) }
            || host.hasPrefix("feeds.") || host.hasPrefix("feed.") || host.hasPrefix("rss.")
            || SourceURL.query(web, "format")?.lowercased() == "xml" || SourceURL.query(web, "feed") != nil
        return isFeedScheme || looksLikeFeed ? web : nil
    }

    /// podcasts.apple.com/<country>/podcast/<name>/id<show>?i=<episode>
    private func resolveApple(_ url: URL) async throws -> ResolvedLink? {
        let path = SourceURL.path(url)
        guard let show = path.last(where: { $0.hasPrefix("id") && Int($0.dropFirst(2)) != nil })?.dropFirst(2) else { return nil }
        let store = path.first.flatMap { $0.count == 2 ? $0 : nil } ?? country
        let base = [("id", String(show)), ("media", "podcast"), ("country", store)]
        if let episode = SourceURL.query(url, "i") {
            let found = try await apple("lookup", base + [("entity", "podcastEpisode"), ("limit", "200")])
            let address = found.lazy.compactMap { $0["feedUrl"].url() }.first
            if let guid = found.first(where: { $0["trackId"].string == episode })?["episodeGuid"].string, let address {
                return .media(.podcast(feed: address.absoluteString, guid: guid), startAt: nil)
            }
        }
        return try await apple("lookup", base + [("entity", "podcast")]).lazy.compactMap { $0["feedUrl"].url() }.first
            .map { .channel(ChannelRef(.podcast, id: $0.absoluteString)) }
    }
}
