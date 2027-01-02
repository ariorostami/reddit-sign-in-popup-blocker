import Foundation
import SkerryModel

public struct ArchiveSource: MediaSource {
    public let id = SourceID.archive
    public var capabilities: SourceCapabilities { [.search, .trending, .searchSort, .searchAge] }

    private static let host = "archive.org"
    private static let pageSize = 30
    /// Channel ids are collection identifiers, or this prefix and a creator's name. Identifiers never contain a colon.
    private static let creatorPrefix = "creator:"

    private let http: any HTTPClient
    private let now: @Sendable () -> Date

    public init(http: any HTTPClient, now: @escaping @Sendable () -> Date = { Date() }) {
        self.http = http; self.now = now
    }

    // MARK: Lists

    public func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        guard query.scope == .media else { throw SourceError.unsupported }
        let text = ArchiveQuery.escape(query.text)
        guard !text.isEmpty else { return Page(items: []) }
        let sort: String? = switch query.sort {
        case .relevance: nil
        case .newest: "publicdate desc"
        case .mostViewed: "downloads desc"
        }
        var q = "(\(text))"
        if let days = query.age.days {
            let day = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
            q += " AND publicdate:[\(now().addingTimeInterval(-Double(days) * 86_400).formatted(day)) TO \(now().formatted(day))]"
        }
        let r = try await list(q, sort: sort, page: page)
        return Page(items: r.items.map(SearchResult.media), next: r.next)
    }

    /// Most downloaded in the last week.
    public func trending(page: String?) async throws -> Page<MediaItem> { try await list(nil, sort: "week desc", page: page) }

    private func list(_ query: String?, sort: String?, page: String?, count: Int = pageSize) async throws -> Page<MediaItem> {
        guard let number = Int(page ?? "1"), number > 0 else { throw SourceError.badData("page token") }
        var p = [("q", ([query].compactMap { $0 } + [ArchiveQuery.allowed]).joined(separator: " AND "))]
        p += ["identifier", "title", "creator", "collection", "subject", "mediatype", "description", "publicdate", "runtime", "downloads", "access-restricted-item"]
            .map { ("fl[]", $0) }
        if let sort { p.append(("sort[]", sort)) }
        p += [("rows", String(count)), ("page", String(number)), ("output", "json")]
        let r = try SourceJSON(data: try await http.get(try SourceURL.make(Self.host, ["advancedsearch.php"], p)).data)["response"]
        guard r.isObject else { throw SourceError.badData("Archive search") }
        // The service refuses to page past 10,000 results.
        let hasNext = number * count < r["numFound"].int ?? 0 && (number + 1) * count <= 10_000
        return Page(items: r["docs"].array.compactMap { Self.item($0) }, next: hasNext ? String(number + 1) : nil)
    }

    // MARK: Channels

    private static func query(_ ref: ChannelRef) -> String {
        ref.id.hasPrefix(creatorPrefix) ? "creator:" + ArchiveQuery.phrase(String(ref.id.dropFirst(creatorPrefix.count)))
            : "collection:" + ArchiveQuery.phrase(ref.id)
    }

    public func channel(_ ref: ChannelRef) async throws -> ChannelInfo {
        if ref.id.hasPrefix(Self.creatorPrefix) {
            return ChannelInfo(summary: ChannelSummary(ref: ref, name: String(ref.id.dropFirst(Self.creatorPrefix.count))),
                               webURL: try SourceURL.make(Self.host, ["search"], [("query", Self.query(ref))]))
        }
        let m = try await metadata(ref.id)["metadata"]
        return ChannelInfo(summary: ChannelSummary(ref: ref, name: m["title"].string ?? ref.id, avatarURL: try SourceURL.make(Self.host, ["services", "img", ref.id])),
                           descriptionText: Self.description(m), webURL: try SourceURL.make(Self.host, ["details", ref.id]))
    }

    public func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> {
        try await list(Self.query(ref), sort: "publicdate desc", page: page)
    }

    public func latest(_ ref: ChannelRef) async throws -> [MediaItem] { try await channelItems(ref, page: nil).items }

    public func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }
    public func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }

    // MARK: Detail

    /// Missing and withdrawn ("dark") items both come back as 200 without metadata.
    private func metadata(_ id: String) async throws -> SourceJSON {
        let j = try SourceJSON(data: try await http.get(try SourceURL.make(Self.host, ["metadata", id])).data)
        guard j["is_dark"].bool != true, j["metadata"].isObject else { throw SourceError.notFound }
        return j
    }

    public func detail(_ ref: MediaRef) async throws -> MediaDetail {
        let j = try await metadata(ref.id), m = j["metadata"]
        guard var item = Self.item(m) else { throw SourceError.unsupported } // restricted, sensitive, or not film or sound
        let files = ArchiveFiles(j["files"].array, isAudioItem: item.kind == .audio)
        let related = try await optionalPart("Archive related", fallback: [MediaItem]()) {
            guard let channel = item.channel?.ref else { return [] }
            return try await list(Self.query(channel), sort: "downloads desc", page: nil, count: 12).items.filter { $0.ref != ref }
        }
        item.duration = files.media.first?.duration ?? item.duration

        func address(_ name: String) throws -> URL { try SourceURL.make(Self.host, ["download", ref.id] + name.split(separator: "/").map(String.init)) }
        let licenseURL = m["licenseurl"].url()
        let license = licenseURL.flatMap(OpenLicense.name)
        // The Archive hosts plenty it has no right to let others copy, so only an open licence counts as permission.
        let maySave = license != nil && !m["collection"].strings.contains("stream_only")
        return MediaDetail(
            item: item, descriptionText: Self.description(m) ?? "",
            playback: .streams(try files.media.map { StreamOption(url: try address($0.name), label: $0.label, height: $0.height, isAudioOnly: $0.isAudioOnly) }),
            captions: try files.captions.map {
                CaptionTrack(url: try address($0.name), languageCode: $0.language, label: LanguageName.label($0.language), isAutomatic: $0.isAutomatic)
            },
            tags: Self.subjects(m), licenseName: license, licenseURL: licenseURL,
            downloads: try maySave ? files.media.compactMap { f in
                guard let license else { return nil }
                return DownloadOption(url: try address(f.name), label: f.label, fileExtension: f.ext, byteSize: f.size, isAudioOnly: f.isAudioOnly,
                                      permission: .openLicense(license))
            } : [],
            related: related)
    }

    // MARK: Links

    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        let path = SourceURL.path(url)
        guard let host = url.host()?.lowercased(), host == Self.host || host == "www." + Self.host, path.count >= 2,
              ["details", "embed", "download"].contains(path[0]), !path[1].hasPrefix("@") else { return nil }
        let m = try await metadata(path[1])["metadata"]
        if m["mediatype"].string == "collection" { return .channel(ChannelRef(.archive, id: path[1])) }
        return Self.item(m).map { .media($0.ref, startAt: SourceURL.query(url, "start").flatMap(DurationText.parseStart)) }
    }

    // MARK: Mapping

    /// Works for search documents and item metadata, which share field names. Nil for anything Skerry does not show.
    private static func item(_ m: SourceJSON) -> MediaItem? {
        guard let id = m["identifier"].string, let type = m["mediatype"].string, ["movies", "audio", "etree"].contains(type),
              m["access-restricted-item"].bool != true, !ArchiveQuery.isExcluded(collections: m["collection"].strings, subjects: subjects(m)) else { return nil }
        let channel = m["creator"].strings.first.map { ChannelSummary(ref: ChannelRef(.archive, id: creatorPrefix + $0), name: $0) }
            ?? m["collection"].strings.first.map { ChannelSummary(ref: ChannelRef(.archive, id: $0), name: $0) }
        return MediaItem(
            ref: MediaRef(.archive, id: id), title: m["title"].strings.first.map(HTMLText.line) ?? id, channel: channel,
            thumbnailURL: try? SourceURL.make(host, ["services", "img", id]), webURL: try? SourceURL.make(host, ["details", id]),
            duration: m["runtime"].strings.first.flatMap(DurationText.parse),
            // When it was added. The work's own date would put a 1935 film at the bottom of every feed.
            publishedAt: m["publicdate"].strings.first.flatMap(DateText.parse),
            viewCount: m["downloads"].int, kind: type == "movies" ? .video : .audio, summary: description(m).map { String($0.prefix(300)) })
    }

    private static func subjects(_ m: SourceJSON) -> [String] {
        m["subject"].strings.flatMap { $0.split(separator: ";") }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func description(_ m: SourceJSON) -> String? {
        let text = m["description"].strings.map(HTMLText.plain).joined(separator: "\n")
        return text.isEmpty ? nil : text
    }
}
