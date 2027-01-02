import Foundation
import SkerryModel

/// Shapes and errors of the official YouTube Data API v3. Every field is optional because the API omits what it does not know.
struct YTList<Item: Decodable & Sendable>: Decodable, Sendable {
    var nextPageToken: String?
    var items: [Item]?
}

struct YTThumbnails: Decodable, Sendable {
    /// Text, not `URL`: decoding a blank address as a URL throws, which would lose the whole page of results.
    struct Image: Decodable, Sendable { var url: String? }
    var `default`: Image?
    var medium: Image?
    var high: Image?
    /// `medium` first: it is 16:9, while `high` has black bars.
    var best: URL? { [medium, high, `default`].lazy.compactMap { $0?.url.flatMap { URL(string: $0) } }.first }
}

struct YTSearchHit: Decodable, Sendable {
    struct ID: Decodable, Sendable { var videoId: String?; var channelId: String? }
    var id: ID
}

struct YTPlaylist: Decodable, Sendable {
    struct Snippet: Decodable, Sendable { var title: String? }
    var snippet: Snippet?
}

struct YTPlaylistEntry: Decodable, Sendable {
    struct ContentDetails: Decodable, Sendable { var videoId: String? }
    var contentDetails: ContentDetails?
}

struct YTVideo: Decodable, Sendable {
    struct Snippet: Decodable, Sendable {
        var publishedAt: String?
        var channelId: String?
        var title: String?
        var description: String?
        var thumbnails: YTThumbnails?
        var channelTitle: String?
        var tags: [String]?
        var liveBroadcastContent: String?
    }
    struct ContentDetails: Decodable, Sendable {
        struct Rating: Decodable, Sendable { var ytRating: String? }
        var duration: String?
        var contentRating: Rating?
    }
    struct Statistics: Decodable, Sendable { var viewCount: String?; var likeCount: String?; var commentCount: String? }
    struct Status: Decodable, Sendable { var license: String?; var embeddable: Bool? }
    struct Player: Decodable, Sendable { var embedWidth: String?; var embedHeight: String? }
    var id: String
    var snippet: Snippet?
    var contentDetails: ContentDetails?
    var statistics: Statistics?
    var status: Status?
    var player: Player?

    var item: MediaItem {
        let duration = contentDetails?.duration.flatMap(YTDuration.seconds)
        let kind: MediaKind = switch snippet?.liveBroadcastContent {
        case "live": .live
        case "upcoming": .upcoming
        default: isShort(duration) ? .short : .video
        }
        let channel = snippet?.channelId.map {
            ChannelSummary(ref: ChannelRef(.youtube, id: $0), name: snippet?.channelTitle ?? "")
        }
        return MediaItem(
            ref: MediaRef(.youtube, id: id), title: snippet?.title ?? "", channel: channel, thumbnailURL: snippet?.thumbnails?.best,
            webURL: YouTubeURL.watch(videoID: id), duration: kind == .live ? nil : duration,
            publishedAt: snippet?.publishedAt.flatMap(YTDate.parse), viewCount: statistics?.viewCount.flatMap { Int($0) }, kind: kind,
            isSensitive: contentDetails?.contentRating?.ytRating == "ytAgeRestricted",
            summary: snippet?.description.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// The API has no Shorts flag. Shorts are square or taller and at most three minutes long.
    private func isShort(_ duration: Double?) -> Bool {
        guard let duration, duration <= 180, let w = player?.embedWidth.flatMap(Double.init), let h = player?.embedHeight.flatMap(Double.init)
        else { return false }
        return h >= w
    }
}

struct YTChannel: Decodable, Sendable {
    struct Snippet: Decodable, Sendable { var title: String?; var description: String?; var thumbnails: YTThumbnails? }
    struct Statistics: Decodable, Sendable { var subscriberCount: String?; var hiddenSubscriberCount: Bool? }
    struct Branding: Decodable, Sendable {
        struct Image: Decodable, Sendable { var bannerExternalUrl: String? }
        var image: Image?
    }
    var id: String
    var snippet: Snippet?
    var statistics: Statistics?
    var brandingSettings: Branding?

    var info: ChannelInfo {
        ChannelInfo(
            summary: ChannelSummary(ref: ChannelRef(.youtube, id: id), name: snippet?.title ?? "", avatarURL: snippet?.thumbnails?.best),
            bannerURL: brandingSettings?.image?.bannerExternalUrl.flatMap { URL(string: $0) }, descriptionText: snippet?.description,
            subscriberCount: statistics?.hiddenSubscriberCount == true ? nil : statistics?.subscriberCount.flatMap { Int($0) },
            webURL: YouTubeURL.channel(id: id))
    }
}

struct YTComment: Decodable, Sendable {
    struct Author: Decodable, Sendable { var value: String? }
    struct Snippet: Decodable, Sendable {
        var authorDisplayName: String?
        var authorProfileImageUrl: String?
        var authorChannelId: Author?
        var textDisplay: String?
        var likeCount: Int?
        var publishedAt: String?
    }
    var id: String
    var snippet: Snippet?

    func comment(replies: Int = 0) -> Comment {
        let name = snippet?.authorDisplayName ?? ""
        return Comment(
            id: id, authorName: name, authorID: snippet?.authorChannelId?.value ?? name,
            avatarURL: snippet?.authorProfileImageUrl.flatMap { URL(string: $0) }, text: snippet?.textDisplay ?? "",
            publishedAt: snippet?.publishedAt.flatMap(YTDate.parse), likeCount: snippet?.likeCount, replyCount: replies)
    }
}

struct YTCommentThread: Decodable, Sendable {
    struct Snippet: Decodable, Sendable { var topLevelComment: YTComment; var totalReplyCount: Int? }
    var snippet: Snippet
}

/// A refusal from the Data API, kept with its reasons so that callers can treat some of them as ordinary answers.
struct YTAPIFailure: Error {
    var status: Int
    var reasons: Set<String>
    var isDailyLimit: Bool
    var retryAfter: Double?

    private struct Body: Decodable {
        struct Entry: Decodable { var reason: String?; var metadata: [String: String]? }
        struct Failure: Decodable { var errors: [Entry]?; var details: [Entry]? }
        var error: Failure
    }

    init(_ response: HTTPResponse) {
        status = response.status
        retryAfter = response.headers["retry-after"].flatMap(Double.init)
        // A gateway error has no JSON body; the status alone then decides.
        let body = try? JSONDecoder().decode(Body.self, from: response.data).error
        reasons = Set(((body?.details ?? []) + (body?.errors ?? [])).compactMap(\.reason))
        isDailyLimit = body?.details?.contains { $0.metadata?["quota_limit"]?.contains("PerDay") == true } ?? false
    }

    var sourceError: SourceError {
        func has(_ names: String...) -> Bool { !reasons.isDisjoint(with: names) }
        // A project without the YouTube API switched on is a key the user has to fix, so it reads as an unusable key.
        if has("API_KEY_INVALID", "API_KEY_IOS_APP_BLOCKED", "API_KEY_HTTP_REFERRER_BLOCKED", "API_KEY_IP_ADDRESS_BLOCKED",
               "API_KEY_ANDROID_APP_BLOCKED", "API_KEY_SERVICE_BLOCKED", "keyInvalid", "keyExpired", "ipRefererBlocked",
               "accessNotConfigured", "SERVICE_DISABLED", "CONSUMER_INVALID", "CONSUMER_SUSPENDED") { return .invalidAPIKey }
        if isDailyLimit || has("quotaExceeded", "dailyLimitExceeded") { return .quotaExceeded }
        if status == 429 || status == 503 || has("rateLimitExceeded", "userRateLimitExceeded", "RATE_LIMIT_EXCEEDED") {
            return .rateLimited(retryAfter: retryAfter)
        }
        return status == 404 ? .notFound : .http(status)
    }
}

enum YTDuration {
    /// ISO 8601 as YouTube writes it: `P1DT2H3M4S`. Nil when malformed, and for `P0D`, which live streams report.
    static func seconds(_ text: String) -> Double? {
        guard text.hasPrefix("P") else { return nil }
        let parts = text.dropFirst().split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false)
        var total = 0.0
        for (part, units) in zip(parts, [[("D", 86400.0)], [("H", 3600), ("M", 60), ("S", 1)]] as [[(Character, Double)]]) {
            var digits = "", remaining = units[...]
            for ch in part {
                if ch.isASCII, ch.isNumber { digits.append(ch); continue }
                guard let n = Int(digits), let i = remaining.firstIndex(where: { $0.0 == ch }) else { return nil }
                total += Double(n) * remaining[i].1
                remaining = remaining[(i + 1)...]
                digits = ""
            }
            guard digits.isEmpty else { return nil }
        }
        return total > 0 ? total : nil
    }
}

enum YTRequest {
    /// URLComponents leaves "+" alone, which servers read as a space, so the query is encoded here.
    static func url(_ base: String, _ query: KeyValuePairs<String, String?>, key: String? = nil) throws -> URL {
        let pairs = (Array(query) + [(key: "key", value: key)]).compactMap { name, value in value.map { name + "=" + encode($0) } }
        guard let url = URL(string: pairs.isEmpty ? base : base + "?" + pairs.joined(separator: "&")) else {
            throw SourceError.badData("cannot build a URL from \(base)")
        }
        return url
    }

    static func encode(_ text: String) -> String {
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data, _ what: String) throws -> T {
        do { return try JSONDecoder().decode(type, from: data) } catch { throw SourceError.badData("\(what): \(error)") }
    }
}
