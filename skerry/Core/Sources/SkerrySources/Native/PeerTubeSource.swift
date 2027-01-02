import Foundation
import SkerryModel

public struct PeerTubeSource: MediaSource {
    public let id = SourceID.peertube
    public var capabilities: SourceCapabilities {
        [.search, .channelSearch, .trending, .comments, .searchSort, .searchLength, .searchAge]
    }

    private static let pageSize = 20
    private let http: any HTTPClient
    private let enabledHosts: @Sendable () async -> [String]
    private let now: @Sendable () -> Date

    /// `enabledHosts` is the user's choice; hosts outside `PeerTubeInstances` are ignored.
    public init(http: any HTTPClient, enabledHosts: @escaping @Sendable () async -> [String], now: @escaping @Sendable () -> Date = { Date() }) {
        self.http = http; self.enabledHosts = enabledHosts; self.now = now
    }

    // MARK: Lists across instances

    public func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        switch query.scope {
        case .channels:
            let found = try await onAllHosts(page) { host, start in
                // `host` keeps the server from listing channels it only mirrors.
                try await list(host, ["search", "video-channels"], start, [("search", query.text), ("searchTarget", "local"), ("host", host)], Self.channelInfo)
            }
            var seen = Set<String>()
            return Page(items: interleave(found.lists).filter { seen.insert($0.id).inserted }.map(SearchResult.channel), next: found.next)
        case .media:
            let params = Self.searchParameters(query, now: now())
            let found = try await onAllHosts(page) { host, start in
                try await list(host, ["search", "videos"], start, params, Self.item)
            }
            return Page(items: Self.merge(found.lists, sort: query.sort).map(SearchResult.media), next: found.next)
        }
    }

    public func trending(page: String?) async throws -> Page<MediaItem> {
        let found = try await onAllHosts(page) { host, start in
            try await list(host, ["videos"], start, [("sort", "-trending"), ("nsfw", "false"), ("isLocal", "true")], Self.item)
        }
        return Page(items: Self.merge(found.lists, sort: .relevance), next: found.next)
    }

    private static func searchParameters(_ query: SearchQuery, now: Date) -> [(String, String)] {
        // isLocal: each reviewed server answers only for what it hosts itself, not for servers it mirrors.
        var p = [("search", query.text), ("searchTarget", "local"), ("nsfw", "false"), ("isLocal", "true")]
        switch query.sort {
        case .relevance: p.append(("sort", "-match"))
        case .newest: p.append(("sort", "-publishedAt"))
        case .mostViewed: p.append(("sort", "-views"))
        }
        switch query.length {
        case .any: break
        case .short: p.append(("durationMax", "239"))
        case .medium: p += [("durationMin", "240"), ("durationMax", "1200")]
        case .long: p.append(("durationMin", "1201"))
        }
        if let days = query.age.days {
            p.append(("startDate", now.addingTimeInterval(-Double(days) * 86_400).formatted(.iso8601)))
        }
        return p
    }

    /// Queries every enabled host at once. The page token maps each host that has more to its next offset.
    private func onAllHosts<T: Sendable>(
        _ page: String?, _ fetch: @escaping @Sendable (_ host: String, _ start: Int) async throws -> (items: [T], next: Int?)
    ) async throws -> (lists: [[T]], next: String?) {
        var seen = Set<String>()
        var starts = await enabledHosts().map { $0.lowercased() }
            .filter { PeerTubeInstances.isReviewed($0) && seen.insert($0).inserted }.map { (host: $0, start: 0) }
        if let page {
            guard let token = try? JSONDecoder().decode([String: Int].self, from: Data(page.utf8)) else { throw SourceError.badData("page token") }
            starts = starts.compactMap { s in token[s.host].map { (s.host, $0) } }
        }
        guard !starts.isEmpty else { return ([], nil) }

        let results = await withTaskGroup(of: (Int, Result<(items: [T], next: Int?), any Error>).self) { group in
            for (i, s) in starts.enumerated() {
                group.addTask {
                    do { return (i, .success(try await fetch(s.host, s.start))) } catch { return (i, .failure(error)) }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }
        }
        try Task.checkCancellation()

        var lists: [[T]] = [], next: [String: Int] = [:], failures: [any Error] = []
        for (i, result) in results {
            switch result {
            case .success(let r):
                lists.append(r.items)
                next[starts[i].host] = r.next
            case .failure(let error):
                // Left out of the token, so a dead server cannot keep the list asking for more.
                logSourceIssue("PeerTube \(starts[i].host): \(error)")
                failures.append(error)
            }
        }
        if lists.isEmpty, let error = failures.first { throw error }
        guard !next.isEmpty else { return (lists, nil) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (lists, String(decoding: try encoder.encode(next), as: UTF8.self))
    }

    /// Two servers can list the same video through federation; the copy on its home server wins.
    private static func merge(_ lists: [[MediaItem]], sort: SearchQuery.Sort) -> [MediaItem] {
        var order: [String] = [], best: [String: MediaItem] = [:]
        for item in interleave(lists) {
            guard let known = best[item.ref.id] else { order.append(item.ref.id); best[item.ref.id] = item; continue }
            if known.ref.host != known.channel?.ref.host, item.ref.host == item.channel?.ref.host { best[item.ref.id] = item }
        }
        let items = order.compactMap { best[$0] }
        return switch sort {
        case .relevance: items
        case .newest: items.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
        case .mostViewed: items.sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
        }
    }

    /// One `{total, data}` page from one host. `next` counts raw entries, because filtered ones still take up offsets.
    private func list<T>(
        _ host: String, _ path: [String], _ start: Int, count: Int = pageSize, _ query: [(String, String)], _ map: (SourceJSON, String) -> T?
    ) async throws -> (items: [T], next: Int?) {
        let j = try await get(host, path, [("start", String(start)), ("count", String(count))] + query)
        let raw = j["data"].array
        let end = start + raw.count
        return (raw.compactMap { map($0, host) }, !raw.isEmpty && end < j["total"].int ?? 0 ? end : nil)
    }

    private func get(_ host: String, _ path: [String], _ query: [(String, String)] = []) async throws -> SourceJSON {
        guard PeerTubeInstances.isReviewed(host) else { throw SourceError.unsupported }
        return try SourceJSON(data: try await http.get(try SourceURL.make(host, ["api", "v1"] + path, query)).data)
    }

    // MARK: Detail

    public func detail(_ ref: MediaRef) async throws -> MediaDetail {
        let host = ref.host
        let v = try await get(host, ["videos", ref.id])
        guard let item = Self.item(v, host) else {
            if v["uuid"].string == nil { throw SourceError.badData("PeerTube video") }
            throw SourceError.unsupported // sensitive, or hosted on a server outside the reviewed list
        }
        async let captions = optionalPart("PeerTube captions", fallback: []) { try await self.captions(host, item.ref.id) }
        async let chapters = optionalPart("PeerTube chapters", fallback: []) { try await self.chapters(host, item.ref.id) }
        async let related = optionalPart("PeerTube related", fallback: [MediaItem]()) {
            guard let channel = item.channel?.ref else { return [] }
            return try await self.channelPage(channel, start: 0, count: 13).items.filter { $0.ref.id != item.ref.id }
        }

        let files = Self.playableFiles(v)
        var streams = v["streamingPlaylists"].array.compactMap { $0["playlistUrl"].url() }
            .map { StreamOption(url: $0, label: "Auto", isHLS: true) }
        streams += files.map { StreamOption(url: $0.url, label: $0.label, height: $0.height, isAudioOnly: $0.isAudioOnly) }
        let downloads = v["downloadEnabled"].bool == true ? files.map {
            DownloadOption(url: $0.downloadURL, label: $0.label, fileExtension: $0.url.pathExtension.lowercased(), byteSize: $0.size,
                           isAudioOnly: $0.isAudioOnly, permission: .publisherEnabled)
        } : []

        return try await MediaDetail(
            item: item,
            descriptionText: (v["description"].string ?? v["truncatedDescription"].string ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            playback: .streams(streams), chapters: chapters, captions: captions, tags: v["tags"].strings,
            likeCount: v["likes"].int, dislikeCount: v["dislikes"].int,
            licenseName: v["licence"]["id"].int == nil ? nil : v["licence"]["label"].string,
            hasComments: v["commentsEnabled"].bool ?? (v["commentsPolicy"]["id"].int != 2),
            downloads: downloads, related: related)
    }

    private struct File {
        var url: URL, downloadURL: URL, label: String, height: Int?, size: Int64?, isAudioOnly: Bool
    }

    /// Files AVPlayer can open, best first, one per resolution. Plain web files win over the HLS fragments of the same height.
    private static func playableFiles(_ v: SourceJSON) -> [File] {
        var seen = Set<Int>()
        return (v["files"].array + v["streamingPlaylists"].array.flatMap { $0["files"].array }).compactMap { f -> File? in
            guard let url = f["fileUrl"].url(), ["mp4", "m4v", "mov", "m4a", "mp3"].contains(url.pathExtension.lowercased()) else { return nil }
            let height = f["resolution"]["id"].int ?? f["height"].int ?? 0
            let isAudioOnly = f["hasVideo"].bool == false || height == 0
            // Servers can split audio and video into separate files; a silent file is useless on its own.
            guard isAudioOnly || f["hasAudio"].bool != false, seen.insert(isAudioOnly ? 0 : height).inserted else { return nil }
            return File(url: url, downloadURL: f["fileDownloadUrl"].url() ?? url,
                        label: isAudioOnly ? "Audio only" : f["resolution"]["label"].string ?? "\(height)p",
                        height: isAudioOnly ? nil : height, size: f["size"].int.map(Int64.init), isAudioOnly: isAudioOnly)
        }.sorted { ($0.height ?? 0) > ($1.height ?? 0) }
    }

    private func captions(_ host: String, _ video: String) async throws -> [CaptionTrack] {
        let base = try SourceURL.make(host, [])
        return try await get(host, ["videos", video, "captions"])["data"].array.compactMap { c in
            guard let url = c["fileUrl"].url() ?? c["captionPath"].url(relativeTo: base), let code = c["language"]["id"].string else { return nil }
            return CaptionTrack(url: url, languageCode: code, label: c["language"]["label"].string ?? code, isAutomatic: c["automaticallyGenerated"].bool ?? false)
        }
    }

    private func chapters(_ host: String, _ video: String) async throws -> [Chapter] {
        try await get(host, ["videos", video, "chapters"])["chapters"].array.compactMap { c in
            guard let start = c["timecode"].double, let title = c["title"].string else { return nil }
            return Chapter(start: start, title: title)
        }.sorted { $0.start < $1.start }
    }

    // MARK: Channels

    public func channel(_ ref: ChannelRef) async throws -> ChannelInfo {
        guard let info = Self.channelInfo(try await get(ref.host, ["video-channels", ref.id]), ref.host) else {
            throw SourceError.badData("PeerTube channel")
        }
        return info
    }

    public func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> {
        let r = try await channelPage(ref, start: try Self.offset(page), count: Self.pageSize)
        return Page(items: r.items, next: r.next.map(String.init))
    }

    public func latest(_ ref: ChannelRef) async throws -> [MediaItem] {
        try await channelPage(ref, start: 0, count: Self.pageSize).items
    }

    private func channelPage(_ ref: ChannelRef, start: Int, count: Int) async throws -> (items: [MediaItem], next: Int?) {
        try await list(ref.host, ["video-channels", ref.id, "videos"], start, count: count, [("sort", "-publishedAt"), ("nsfw", "false")], Self.item)
    }

    private static func offset(_ page: String?) throws -> Int {
        guard let page else { return 0 }
        guard let n = Int(page), n >= 0 else { throw SourceError.badData("page token") }
        return n
    }

    // MARK: Comments

    public func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> {
        let r = try await list(ref.host, ["videos", ref.id, "comment-threads"], try Self.offset(page), [("sort", "-createdAt")], Self.comment)
        return Page(items: r.items, next: r.next.map(String.init))
    }

    /// The server sends the whole thread at once; nested replies are returned flat, in reading order.
    public func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> {
        func flatten(_ node: SourceJSON) -> [Comment] {
            node["children"].array.flatMap { child in [Self.comment(child["comment"], ref.host)].compactMap { $0 } + flatten(child) }
        }
        return Page(items: flatten(try await get(ref.host, ["videos", ref.id, "comment-threads", commentID])))
    }

    private static func comment(_ c: SourceJSON, _ host: String) -> Comment? {
        guard let id = c["id"].string, c["isDeleted"].bool != true, c["heldForReview"].bool != true,
              let text = c["text"].string.map(HTMLText.plain), !text.isEmpty, let author = c["account"]["name"].string else { return nil }
        return Comment(id: id, authorName: c["account"]["displayName"].string ?? author, authorID: "\(author)@\(c["account"]["host"].string ?? host)",
                       avatarURL: image(c["account"]["avatars"], host), text: text, publishedAt: c["createdAt"].string.flatMap(DateText.parse),
                       replyCount: c["totalReplies"].int ?? 0)
    }

    // MARK: Links

    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        guard let host = url.host()?.lowercased(), PeerTubeInstances.isReviewed(host) else { return nil }
        let path = SourceURL.path(url)
        switch path.first {
        case "w" where path.count == 3 && path[1] == "p": return try await playlist(host, path[2])
        case "w" where path.count == 2: return try await video(host, path[1], url)
        case "videos" where path.count == 4 && path[2] == "playlist": return try await playlist(host, path[3])
        case "videos" where path.count == 3 && (path[1] == "watch" || path[1] == "embed"): return try await video(host, path[2], url)
        case "c" where path.count > 1, "video-channels" where path.count > 1:
            return Self.split(path[1], host).map { .channel(ChannelRef(.peertube, host: $0.host, id: $0.name)) }
        case "a" where path.count > 1, "accounts" where path.count > 1:
            // Skerry follows channels, not accounts; most accounts have exactly one.
            guard let account = Self.split(path[1], host) else { return nil }
            let channels = try await list(account.host, ["accounts", account.name, "video-channels"], 0, [], Self.channelInfo).items
            return channels.first.map { .channel($0.summary.ref) }
        default: return nil
        }
    }

    private func video(_ host: String, _ id: String, _ url: URL) async throws -> ResolvedLink? {
        let start = SourceURL.query(url, "start").flatMap(DurationText.parseStart)
        if let uuid = Self.uuid(id) { return .media(MediaRef(.peertube, host: host, id: uuid), startAt: start) }
        // Old numeric links: ask the server, so the same video never gets two identities.
        return Self.item(try await get(host, ["videos", id]), host).map { .media($0.ref, startAt: start) }
    }

    private func playlist(_ host: String, _ id: String) async throws -> ResolvedLink {
        let name = try await get(host, ["video-playlists", id])["displayName"].string ?? "PeerTube"
        var items: [MediaItem] = [], start: Int? = 0
        while let s = start {
            let r = try await list(host, ["video-playlists", id, "videos"], s, count: 100, []) { Self.item($0["video"], $1) }
            items += r.items
            start = r.next
        }
        return .playlist(name: name, items: items)
    }

    /// "name" or "name@host"; nil when the host is not reviewed.
    private static func split(_ handle: String, _ host: String) -> (name: String, host: String)? {
        let parts = handle.split(separator: "@", maxSplits: 1).map(String.init)
        guard let name = parts.first else { return nil }
        let home = parts.count == 2 ? parts[1].lowercased() : host
        return PeerTubeInstances.isReviewed(home) ? (name, home) : nil
    }

    /// Accepts a UUID or PeerTube's 22-character base-58 form of one.
    static func uuid(_ id: String) -> String? {
        if let u = UUID(uuidString: id) { return u.uuidString.lowercased() }
        let alphabet = Array("123456789abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ")
        guard id.count == 22 else { return nil }
        var bytes = [UInt8](repeating: 0, count: 16)
        for c in id {
            guard var carry = alphabet.firstIndex(of: c) else { return nil }
            for i in bytes.indices.reversed() {
                carry += Int(bytes[i]) * 58
                bytes[i] = UInt8(carry & 0xFF)
                carry >>= 8
            }
            guard carry == 0 else { return nil }
        }
        let hex = bytes.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(Array(hex)[$0]) }.joined(separator: "-")
    }

    // MARK: Mapping

    /// Nil for sensitive videos, malformed entries, and videos whose home server is not reviewed.
    private static func item(_ v: SourceJSON, _ host: String) -> MediaItem? {
        guard let uuid = v["uuid"].string?.lowercased(), let title = v["name"].string, v["nsfw"].bool != true,
              let channel = channelInfo(v["channel"], host) else { return nil }
        let isLive = v["isLive"].bool == true
        let waiting = isLive && v["state"]["id"].int == 4
        return MediaItem(
            ref: MediaRef(.peertube, host: host, id: uuid), title: title, channel: channel.summary,
            thumbnailURL: image(v["thumbnails"], host, minWidth: 400) ?? image(v["thumbnailPath"], host) ?? v["thumbnailUrl"].url(),
            webURL: try? SourceURL.make(host, v["shortUUID"].string.map { ["w", $0] } ?? ["videos", "watch", uuid]),
            duration: isLive ? nil : v["duration"].double.flatMap { $0 > 0 ? $0 : nil },
            publishedAt: v["publishedAt"].string.flatMap(DateText.parse), viewCount: v["views"].int,
            kind: waiting ? .upcoming : isLive ? .live : .video, summary: v["truncatedDescription"].string)
    }

    private static func channelInfo(_ c: SourceJSON, _ queriedHost: String) -> ChannelInfo? {
        let home = c["host"].string ?? queriedHost
        guard let name = c["name"].string, PeerTubeInstances.isReviewed(home) else { return nil }
        let ref = ChannelRef(.peertube, host: home, id: name)
        return ChannelInfo(
            summary: ChannelSummary(ref: ref, name: c["displayName"].string ?? name, avatarURL: image(c["avatars"], queriedHost, minWidth: 100)),
            bannerURL: image(c["banners"], queriedHost), descriptionText: c["description"].string,
            subscriberCount: c["followersCount"].int, webURL: try? SourceURL.make(home, ["c", name]))
    }

    /// Accepts a path, or a list of sizes from which the smallest one at least `minWidth` wide is taken.
    private static func image(_ j: SourceJSON, _ host: String, minWidth: Int = .max) -> URL? {
        let base = try? SourceURL.make(host, [])
        let sizes = j.array.sorted { ($0["width"].int ?? 0) < ($1["width"].int ?? 0) }
        guard let pick = sizes.first(where: { $0["width"].int ?? 0 >= minWidth }) ?? sizes.last else { return j.url(relativeTo: base) }
        return pick["fileUrl"].url() ?? pick["path"].url(relativeTo: base)
    }
}

/// First of each list, then second of each, so no source dominates the top.
func interleave<T>(_ lists: [[T]]) -> [T] {
    (0..<(lists.map(\.count).max() ?? 0)).flatMap { i in lists.compactMap { i < $0.count ? $0[i] : nil } }
}

extension SearchQuery.Age {
    var days: Int? {
        switch self {
        case .any: nil
        case .day: 1
        case .week: 7
        case .month: 31
        case .year: 366
        }
    }
}
