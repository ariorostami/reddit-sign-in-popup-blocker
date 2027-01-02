import Foundation
import SkerryModel

/// YouTube without stream access. Without an API key it reads public feeds and oEmbed; with the user's own
/// YouTube Data API key it gains search, trending, comments and full listings.
/// Playback is always the official embedded player, and nothing is ever downloadable.
public struct YouTubeSource: MediaSource {
    /// `resolve` stops reading a playlist here. Each 50 items cost two quota units.
    public static let maxResolvedPlaylistItems = 500

    public let id = SourceID.youtube
    private let http: any HTTPClient
    private let apiKey: @Sendable () async -> String?
    private let bundleID: String
    private let regionCode: String?

    /// `apiKey` is asked before every call, so a key the user adds or removes takes effect at once.
    public init(http: any HTTPClient, apiKey: @escaping @Sendable () async -> String?, bundleID: String,
                regionCode: String? = Locale.current.region?.identifier) {
        self.http = http; self.apiKey = apiKey; self.bundleID = bundleID
        // Regions such as "419" are valid locales but a 400 for the API.
        self.regionCode = regionCode.flatMap { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isLetter } ? $0.uppercased() : nil }
    }

    public var capabilities: SourceCapabilities {
        get async {
            await key() == nil ? [] : [.search, .channelSearch, .trending, .comments, .searchSort, .searchLength, .searchAge]
        }
    }

    // MARK: Key required

    /// Uses one of the key's 100 daily searches per page. Search when the user submits, not while they type.
    public func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        let key = try await requireKey()
        let isMedia = query.scope == .media
        let order = switch query.sort {
        case .relevance: "relevance"
        case .newest: "date"
        case .mostViewed: "viewCount"
        }
        let hits: YTList<YTSearchHit> = try await api("search", [
            "part": "snippet", "q": query.text, "type": isMedia ? "video" : "channel", "maxResults": "25", "order": order,
            "safeSearch": "moderate", "regionCode": regionCode, "pageToken": page,
            "videoEmbeddable": isMedia ? "true" : nil,
            "videoDuration": isMedia && query.length != .any ? query.length.rawValue : nil,
            "publishedAfter": isMedia ? Self.publishedAfter(query.age, now: Date()) : nil,
        ], key: key)
        // Results carry no duration, view count or age restriction, so every hit is looked up before it is shown.
        let ids = (hits.items ?? []).compactMap { isMedia ? $0.id.videoId : $0.id.channelId }
        let results: [SearchResult] = isMedia
            ? try await items(ids: ids, key: key).map { .media($0) }
            : try await channels(ids: ids, key: key).map { .channel($0) }
        return Page(items: results, next: hits.nextPageToken)
    }

    public func trending(page: String?) async throws -> Page<MediaItem> {
        let list: YTList<YTVideo> = try await api("videos", [
            "part": Self.videoParts, "maxHeight": "720", "chart": "mostPopular", "regionCode": regionCode, "maxResults": "50", "pageToken": page,
        ], key: requireKey())
        return Page(items: (list.items ?? []).map(\.item), next: list.nextPageToken)
    }

    /// An empty page when the uploader turned comments off.
    public func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> {
        let list: YTList<YTCommentThread>? = try await commentList("commentThreads", [
            "part": "snippet", "videoId": videoID(ref), "order": "relevance", "textFormat": "plainText", "maxResults": "50", "pageToken": page,
        ])
        let comments = (list?.items ?? []).map { $0.snippet.topLevelComment.comment(replies: $0.snippet.totalReplyCount ?? 0) }
        return Page(items: comments, next: list?.nextPageToken)
    }

    public func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> {
        let list: YTList<YTComment>? = try await commentList("comments", [
            "part": "snippet", "parentId": commentID, "textFormat": "plainText", "maxResults": "50", "pageToken": page,
        ])
        return Page(items: (list?.items ?? []).map { $0.comment() }, next: list?.nextPageToken)
    }

    // MARK: Key optional

    /// The feed, in one request. Only when the feed fails and there is a key does it ask the API instead.
    public func latest(_ ref: ChannelRef) async throws -> [MediaItem] {
        let id = try channelID(ref)
        do {
            return try await feed(["channel_id": id]).items
        } catch let feedError as SourceError where feedError != .offline {
            guard let key = await key() else { throw feedError }
            do {
                return try await uploads(of: id, page: nil, key: key).items
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw feedError // what the retry schedule is built on; key trouble shows up wherever the key is needed
            }
        }
    }

    /// Without a key there is one page: the channel's 15 newest.
    public func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> {
        let id = try await openedChannelID(ref)
        if let page { return try await uploads(of: id, page: page, key: requireKey()) }
        return try await preferringAPI { key in
            do {
                return try await uploads(of: id, page: nil, key: key)
            } catch SourceError.notFound { // also the answer for a channel without uploads; the feed can tell the two apart
                return Page(items: try await feed(["channel_id": id]).items)
            }
        } otherwise: {
            Page(items: try await feed(["channel_id": id]).items)
        }
    }

    /// The returned summary always holds the "UC…" id, also when `ref` was a "@handle". Subscribe with that one.
    public func channel(_ ref: ChannelRef) async throws -> ChannelInfo {
        let id = try await openedChannelID(ref)
        return try await preferringAPI { key in
            guard let info = try await channels(ids: [id], key: key).first else { throw SourceError.notFound }
            return info
        } otherwise: {
            let feed = try await feed(["channel_id": id])
            return ChannelInfo(summary: ChannelSummary(ref: ChannelRef(.youtube, id: id), name: feed.authorName ?? feed.title),
                               webURL: YouTubeURL.channel(id: id))
        }
    }

    /// Without a key only the title, channel name and thumbnail are known, and the channel's ref is a "@handle".
    /// Throws `.unsupported` when the uploader does not allow the video outside YouTube.
    public func detail(_ ref: MediaRef) async throws -> MediaDetail {
        let id = try videoID(ref)
        return try await preferringAPI { key in
            guard let video = try await videos(ids: [id], key: key).first else { throw SourceError.notFound }
            guard video.status?.embeddable != false else { throw SourceError.unsupported }
            let description = video.snippet?.description ?? ""
            let isCC = video.status?.license == "creativeCommon"
            // No downloads even for Creative Commons: YouTube's own terms forbid saving, whatever the licence.
            return MediaDetail(
                item: video.item, descriptionText: description, playback: .youtubeEmbed(videoID: id), chapters: YouTubeChapters.parse(description),
                tags: video.snippet?.tags ?? [], likeCount: video.statistics?.likeCount.flatMap { Int($0) },
                licenseName: isCC ? "Creative Commons Attribution" : nil,
                licenseURL: isCC ? URL(string: "https://creativecommons.org/licenses/by/3.0/") : nil,
                hasComments: video.statistics?.commentCount != nil)
        } otherwise: {
            MediaDetail(item: try await oEmbed(id), playback: .youtubeEmbed(videoID: id))
        }
    }

    /// One page of a playlist. Without a key: the feed's 15 items and no further page.
    public func playlistItems(_ playlistID: String, page: String?) async throws -> Page<MediaItem> {
        guard YouTubeURL.isPlaylistID(playlistID) else { throw SourceError.badData("not a playlist id") }
        if let page { return try await playlistPage(playlistID, page: page, key: requireKey()) }
        return try await preferringAPI { key in
            try await playlistPage(playlistID, page: nil, key: key)
        } otherwise: {
            Page(items: try await feed(["playlist_id": playlistID]).items)
        }
    }

    /// Call this only for a link the user opened. Without a key, a handle or custom name needs one look at the
    /// channel's public page, which must not happen in the background or in bulk.
    /// Throws `.unsupported` for YouTube pages that are not a video, playlist or channel.
    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        guard YouTubeURL.isYouTube(url) else { return nil }
        switch YouTubeURL.parse(url) {
        case .video(let id, let startAt, _): return .media(MediaRef(.youtube, id: id), startAt: startAt)
        case .channel(let id): return .channel(ChannelRef(.youtube, id: id))
        case .handle(let name): return .channel(ChannelRef(.youtube, id: try await channelID(handle: name)))
        case .legacyName(let name, .user):
            return .channel(ChannelRef(.youtube, id: try await preferringAPI { key in
                try await firstChannelID(["part": "id", "forUsername": name], key: key)
            } otherwise: {
                guard let id = try await feed(["user": name]).channelID else { throw SourceError.badData("feed without a channel id") }
                return id
            }))
        case .legacyName(let name, .custom): // the API has no lookup for these
            return .channel(ChannelRef(.youtube, id: try await channelIDFromPage("c/" + YTRequest.encode(name))))
        case .playlist(let id): return try await playlist(id)
        case nil: throw SourceError.unsupported
        }
    }

    // MARK: Keyless requests

    private func feed(_ query: KeyValuePairs<String, String?>) async throws -> YouTubeFeed {
        try YouTubeFeedParser.parse(await http.get(YTRequest.url("https://www.youtube.com/feeds/videos.xml", query)).data)
    }

    private func oEmbed(_ id: String) async throws -> MediaItem {
        struct Reply: Decodable {
            var title: String
            var author_name: String?
            var author_url: String?
            var thumbnail_url: String?
            var width: Double?
            var height: Double?
        }
        let watch = YouTubeURL.watch(videoID: id)
        let url = try YTRequest.url("https://www.youtube.com/oembed", ["url": watch?.absoluteString, "format": "json"])
        let data: Data
        do {
            data = try await http.get(url).data
        } catch SourceError.http(400) { // how oEmbed says "no such video"
            throw SourceError.notFound
        } catch SourceError.http(401), SourceError.http(403) { // private, or embedding turned off
            throw SourceError.unsupported
        }
        let reply = try YTRequest.decode(Reply.self, data, "oEmbed")
        let author = reply.author_url.flatMap { URL(string: $0, relativeTo: URL(string: "https://www.youtube.com"))?.absoluteURL }
        let authorID: String? = switch author.flatMap(YouTubeURL.parse) {
        case .channel(let id): id
        case .handle(let name): "@" + name
        default: nil
        }
        let channel = authorID.map { ChannelSummary(ref: ChannelRef(.youtube, id: $0), name: reply.author_name ?? "") }
        let isTall = (reply.height ?? 0) > (reply.width ?? 0)
        return MediaItem(ref: MediaRef(.youtube, id: id), title: reply.title, channel: channel,
                         thumbnailURL: reply.thumbnail_url.flatMap { URL(string: $0) }, webURL: watch, kind: isTall ? .short : .video)
    }

    private func channelID(handle: String) async throws -> String {
        try await preferringAPI { key in
            try await firstChannelID(["part": "id", "forHandle": "@" + handle], key: key)
        } otherwise: {
            try await channelIDFromPage("@" + YTRequest.encode(handle))
        }
    }

    private func channelIDFromPage(_ path: String) async throws -> String {
        let page = try await http.get(YTRequest.url("https://www.youtube.com/" + path, [:]))
        guard let id = Self.autodiscoveredChannelID(in: page.data) else {
            throw SourceError.badData("the channel page does not advertise a feed")
        }
        return id
    }

    /// Reads standard feed autodiscovery, `<link rel="alternate" type="application/rss+xml" href="…">`, and nothing else on the page.
    static func autodiscoveredChannelID(in html: Data) -> String? {
        var from = html.startIndex
        while let type = html.range(of: Data("application/rss+xml".utf8), in: from..<html.endIndex) {
            from = type.upperBound
            guard let open = html.range(of: Data("<link".utf8), options: .backwards, in: html.startIndex..<type.lowerBound),
                  let close = html.range(of: Data(">".utf8), in: open.upperBound..<html.endIndex), close.lowerBound >= type.upperBound
            else { continue }
            let tag = String(decoding: html[open.upperBound..<close.lowerBound], as: UTF8.self)
            guard tag.contains("rel=\"alternate\""), let href = tag.range(of: "href=\""),
                  let end = tag.range(of: "\"", range: href.upperBound..<tag.endIndex) else { continue }
            let link = tag[href.upperBound..<end.lowerBound].replacingOccurrences(of: "&amp;", with: "&")
            if let id = URLComponents(string: link)?.queryItems?.first(where: { $0.name == "channel_id" })?.value, YouTubeURL.isChannelID(id) {
                return id
            }
        }
        return nil
    }

    // MARK: Data API

    private static let videoParts = "snippet,contentDetails,statistics,status,player"

    static func publishedAfter(_ age: SearchQuery.Age, now: Date) -> String? {
        let days: Double? = switch age {
        case .any: nil
        case .day: 1
        case .week: 7
        case .month: 30
        case .year: 365
        }
        return days.map { ISO8601DateFormatter().string(from: now - $0 * 86400) }
    }

    private func key() async -> String? {
        let key = await apiKey()?.trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    private func requireKey() async throws -> String {
        guard let key = await key() else { throw SourceError.needsAPIKey }
        return key
    }

    /// Uses the key when there is one. A spent, throttled or unusable key falls back to what works without one instead of
    /// blocking playback; the user still sees the error wherever a key is indispensable.
    private func preferringAPI<T: Sendable>(_ viaAPI: (String) async throws -> T, otherwise keyless: () async throws -> T) async throws -> T {
        if let key = await key() {
            do {
                return try await viaAPI(key)
            } catch SourceError.quotaExceeded, SourceError.invalidAPIKey, SourceError.rateLimited {}
        }
        return try await keyless()
    }

    private func apiData(_ path: String, _ query: KeyValuePairs<String, String?>, key: String) async throws -> Data {
        let url = try YTRequest.url("https://www.googleapis.com/youtube/v3/" + path, query, key: key)
        // Lets a key that the user restricted to this app's bundle id work.
        let response = try await http.send(HTTPRequest(url, headers: ["X-Ios-Bundle-Identifier": bundleID]))
        guard (200..<300).contains(response.status) else { throw YTAPIFailure(response) }
        return response.data
    }

    private func api<T: Decodable>(_ path: String, _ query: KeyValuePairs<String, String?>, key: String) async throws -> T {
        do {
            return try YTRequest.decode(T.self, await apiData(path, query, key: key), "YouTube \(path)")
        } catch let failure as YTAPIFailure {
            throw failure.sourceError
        }
    }

    private func commentList<T: Decodable>(_ path: String, _ query: KeyValuePairs<String, String?>) async throws -> T? {
        do {
            return try YTRequest.decode(T.self, await apiData(path, query, key: requireKey()), "YouTube \(path)")
        } catch let failure as YTAPIFailure {
            if failure.reasons.contains("commentsDisabled") { return nil }
            throw failure.sourceError
        }
    }

    func items(ids: [String]) async throws -> [MediaItem] { try await items(ids: ids, key: requireKey()) }

    private func items(ids: [String], key: String) async throws -> [MediaItem] { try await videos(ids: ids, key: key).map(\.item) }

    /// In the order of `ids`. Videos that are private, deleted or unavailable are missing from the API's answer and so from this one.
    private func videos(ids: [String], key: String) async throws -> [YTVideo] {
        var found: [String: YTVideo] = [:]
        for start in stride(from: 0, to: ids.count, by: 50) {
            let batch = ids[start..<min(start + 50, ids.count)].joined(separator: ",")
            // maxHeight makes the API report the player's proportions, the only official way to tell a Short.
            let list: YTList<YTVideo> = try await api("videos", ["part": Self.videoParts, "maxHeight": "720", "id": batch], key: key)
            for video in list.items ?? [] { found[video.id] = video }
        }
        return ids.compactMap { found[$0] }
    }

    private func channels(ids: [String], key: String) async throws -> [ChannelInfo] {
        guard !ids.isEmpty else { return [] }
        let list: YTList<YTChannel> = try await api("channels", [
            "part": "snippet,statistics,brandingSettings", "id": ids.joined(separator: ","), "maxResults": "50",
        ], key: key)
        let found = Dictionary((list.items ?? []).map { ($0.id, $0.info) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { found[$0] }
    }

    private func firstChannelID(_ query: KeyValuePairs<String, String?>, key: String) async throws -> String {
        let list: YTList<YTChannel> = try await api("channels", query, key: key)
        guard let id = list.items?.first?.id else { throw SourceError.notFound }
        return id
    }

    private func uploads(of channelID: String, page: String?, key: String) async throws -> Page<MediaItem> {
        try await playlistPage("UU" + channelID.dropFirst(2), page: page, key: key)
    }

    private func playlistPage(_ id: String, page: String?, key: String) async throws -> Page<MediaItem> {
        let list: YTList<YTPlaylistEntry> = try await api("playlistItems", [
            "part": "contentDetails", "playlistId": id, "maxResults": "50", "pageToken": page,
        ], key: key)
        let ids = (list.items ?? []).compactMap { $0.contentDetails?.videoId }
        return Page(items: try await items(ids: ids, key: key), next: list.nextPageToken)
    }

    private func playlist(_ id: String) async throws -> ResolvedLink {
        var (name, page) = try await preferringAPI { key in
            let found: YTList<YTPlaylist> = try await api("playlists", ["part": "snippet", "id": id], key: key)
            guard let playlist = found.items?.first else { throw SourceError.notFound }
            return (playlist.snippet?.title ?? "", try await playlistPage(id, page: nil, key: key))
        } otherwise: {
            let feed = try await feed(["playlist_id": id])
            return (feed.title, Page(items: feed.items))
        }
        // Past the first page an error is passed on: falling back to the feed would quietly cut a long playlist to 15.
        // Counted in pages, because a page of deleted videos comes back empty.
        var items = page.items, pagesLeft = Self.maxResolvedPlaylistItems / 50 - 1
        while let next = page.next, pagesLeft > 0 {
            page = try await playlistPage(id, page: next, key: requireKey())
            items += page.items
            pagesLeft -= 1
        }
        return .playlist(name: name, items: items)
    }

    // MARK: Refs

    private func videoID(_ ref: MediaRef) throws -> String {
        guard ref.source == .youtube, YouTubeURL.isVideoID(ref.id) else { throw SourceError.badData("not a YouTube video: \(ref.key)") }
        return ref.id
    }

    private func channelID(_ ref: ChannelRef) throws -> String {
        guard ref.source == .youtube, YouTubeURL.isChannelID(ref.id) else { throw SourceError.badData("not a YouTube channel: \(ref.key)") }
        return ref.id
    }

    /// Also takes the "@handle" refs that a keyless `detail` returns. For channels the user opens, never for background refresh.
    private func openedChannelID(_ ref: ChannelRef) async throws -> String {
        let name = String(ref.id.dropFirst())
        guard ref.source == .youtube, ref.id.hasPrefix("@"), YouTubeURL.isHandle(name) else { return try channelID(ref) }
        return try await channelID(handle: name)
    }
}
