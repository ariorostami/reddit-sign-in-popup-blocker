import Foundation
import SkerryModel

public struct CCCSource: MediaSource {
    public let id = SourceID.ccc
    public var capabilities: SourceCapabilities { [.search, .trending] }

    private static let host = "api.media.ccc.de"
    private let http: any HTTPClient
    private let now: @Sendable () -> Date

    public init(http: any HTTPClient, now: @escaping @Sendable () -> Date = { Date() }) { self.http = http; self.now = now }

    private func get(_ path: [String], _ query: [(String, String)] = []) async throws -> HTTPResponse {
        try await http.get(try SourceURL.make(Self.host, ["public"] + path, query))
    }

    private func events(_ path: [String], _ query: [(String, String)] = []) async throws -> [MediaItem] {
        try SourceJSON(data: try await get(path, query).data)["events"].array.compactMap { Self.item($0) }
    }

    public func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        guard query.scope == .media else { throw SourceError.unsupported }
        guard let number = Int(page ?? "1") else { throw SourceError.badData("page token") }
        let r = try await get(["events", "search"], [("q", query.text), ("page", String(number))])
        let items = try SourceJSON(data: r.data)["events"].array.compactMap { Self.item($0) }
        let hasNext = r.headers["link"]?.contains("rel=\"next\"") ?? false
        return Page(items: items.map(SearchResult.media), next: hasNext ? String(number + 1) : nil)
    }

    /// The service has no trending list: first the latest releases ordered by views, then the most viewed talks of each year, newest year first.
    public func trending(page: String?) async throws -> Page<MediaItem> {
        guard let page else {
            let year = now().formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year())
            return Page(items: try await events(["events", "recent"]).sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }, next: year)
        }
        guard let year = Int(page) else { throw SourceError.badData("page token") }
        return Page(items: try await events(["events", "popular"], [("year", page)]), next: year > 2000 ? String(year - 1) : nil)
    }

    public func detail(_ ref: MediaRef) async throws -> MediaDetail {
        let e = try SourceJSON(data: try await get(["events", ref.id]).data)
        guard let item = Self.item(e) else { throw SourceError.badData("CCC event") }
        let related = e["related"].array.sorted { ($0["weight"].int ?? 0) > ($1["weight"].int ?? 0) }
            .compactMap { $0["event_guid"].string }.filter { $0 != ref.id }.prefix(6)
        let speakers = e["persons"].strings.joined(separator: ", ")
        let description = [e["subtitle"].string, speakers, e["description"].string].compactMap { $0 }.map(HTMLText.plain)
            .filter { !$0.isEmpty }.joined(separator: "\n\n")
        // No DownloadOption: media.ccc.de states the licence per video inside the file, page or credits,
        // and the API has no field for it, so Skerry cannot record a permission (design rule 2).
        return MediaDetail(item: item, descriptionText: description, playback: .streams(Self.streams(e)), captions: Self.captions(e),
                           tags: e["tags"].strings.filter { Int($0) == nil }, related: try await events(withIDs: Array(related)))
    }

    /// The API only gives ids for related talks, so each one is a request.
    private func events(withIDs ids: [String]) async throws -> [MediaItem] {
        try await withThrowingTaskGroup(of: (Int, MediaItem?).self) { group in
            for (i, id) in ids.enumerated() {
                group.addTask {
                    (i, try await optionalPart("CCC related \(id)", fallback: nil) {
                        Self.item(try SourceJSON(data: try await get(["events", id]).data))
                    })
                }
            }
            return try await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
    }

    public func channel(_ ref: ChannelRef) async throws -> ChannelInfo {
        try Self.channel(try await conference(ref), ref)
    }

    /// A conference arrives whole, so there is only one page.
    public func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> {
        let c = try await conference(ref)
        let summary = try Self.channel(c, ref).summary
        return Page(items: c["events"].array.compactMap { Self.item($0, channel: summary) }
            .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) })
    }

    public func latest(_ ref: ChannelRef) async throws -> [MediaItem] {
        try await channelItems(ref, page: nil).items
    }

    private func conference(_ ref: ChannelRef) async throws -> SourceJSON {
        try SourceJSON(data: try await get(["conferences", ref.id]).data)
    }

    public func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }
    public func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }

    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        let path = SourceURL.path(url)
        guard url.host()?.lowercased() == "media.ccc.de", path.count >= 2 else { return nil }
        switch path[0] {
        case "v":
            guard let item = Self.item(try SourceJSON(data: try await get(["events", path[1]]).data)) else { throw SourceError.badData("CCC event") }
            let time = url.fragment().flatMap { $0.hasPrefix("t=") ? String($0.dropFirst(2)) : nil } ?? SourceURL.query(url, "t")
            return .media(item.ref, startAt: time.flatMap(DurationText.parseStart))
        case "c": return .channel(ChannelRef(.ccc, id: path[1]))
        default: return nil
        }
    }

    // MARK: Mapping

    private static func channel(_ c: SourceJSON, _ ref: ChannelRef) throws -> ChannelInfo {
        guard let title = c["title"].string else { throw SourceError.badData("CCC conference") }
        return ChannelInfo(summary: ChannelSummary(ref: ref, name: title, avatarURL: c["logo_url"].url()),
                           descriptionText: c["description"].string.map(HTMLText.plain), webURL: try SourceURL.make("media.ccc.de", ["c", ref.id]))
    }

    private static func item(_ e: SourceJSON, channel: ChannelSummary? = nil) -> MediaItem? {
        guard let guid = e["guid"].string, let title = e["title"].string else { return nil }
        let conference = e["conference_url"].url().map { ChannelRef(.ccc, id: ($0.pathExtension == "json" ? $0.deletingPathExtension() : $0).lastPathComponent) }
            .map { ChannelSummary(ref: $0, name: e["conference_title"].string ?? $0.id) }
        return MediaItem(ref: MediaRef(.ccc, id: guid), title: title, channel: channel ?? conference,
                         thumbnailURL: e["thumb_url"].url() ?? e["poster_url"].url(), webURL: e["frontend_link"].url(),
                         duration: (e["duration"].double ?? e["length"].double).flatMap { $0 > 0 ? $0 : nil },
                         publishedAt: (e["release_date"].string ?? e["date"].string).flatMap(DateText.parse),
                         viewCount: e["view_count"].int, summary: e["description"].string.map(HTMLText.plain))
    }

    private static func streams(_ e: SourceJSON) -> [StreamOption] {
        let original = e["original_language"].string
        // Ranks compare left to right; higher is better.
        let ranked: [(StreamOption, [Int])] = e["recordings"].array.compactMap { r in
            guard let url = r["recording_url"].url(), let mime = r["mime_type"].string?.lowercased() else { return nil }
            let languages = (r["language"].string ?? "").split(separator: "-").map(String.init)
            let names = languages.map(LanguageName.label).joined(separator: " + ")
            func label(_ kind: String) -> String { names.isEmpty ? kind : "\(kind) · \(names)" }
            let hasOriginal = original.map(languages.contains) == true ? 1 : 0
            if mime.hasPrefix("audio/mpeg") {
                return (StreamOption(url: url, label: label("Audio"), isAudioOnly: true), [0, 0, hasOriginal, languages.count])
            }
            // AV1 in mp4 exists too, and most iPhones cannot decode it.
            guard mime.hasPrefix("video/mp4"), !mime.contains("av01") else { return nil }
            let height = r["height"].int ?? 0
            let isSlides = r["folder"].string?.lowercased().contains("slides") == true
            let quality = height > 0 ? "\(height)p" : "Video"
            return (StreamOption(url: url, label: label(isSlides ? "Slides \(quality)" : quality), height: height > 0 ? height : nil),
                    [isSlides ? 1 : 2, height, hasOriginal, languages.count])
        }
        return ranked.sorted { $1.1.lexicographicallyPrecedes($0.1) }.map(\.0)
    }

    private static func captions(_ e: SourceJSON) -> [CaptionTrack] {
        e["recordings"].array.compactMap { r in
            guard let mime = r["mime_type"].string?.lowercased(), mime.hasPrefix("application/x-subrip") || mime.hasPrefix("text/vtt"),
                  let url = r["recording_url"].url() else { return nil }
            let code = r["language"].string ?? "und"
            return CaptionTrack(url: url, languageCode: code, label: LanguageName.label(code), isAutomatic: r["state"].string == "autogenerated")
        }
    }
}
