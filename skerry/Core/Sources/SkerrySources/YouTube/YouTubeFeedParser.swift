import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SkerryModel

public struct YouTubeFeed: Hashable, Sendable {
    /// Nil for playlist feeds.
    public var channelID: String?
    public var title: String
    public var authorName: String?
    /// Newest first, at most 15. Never has durations: the feed does not carry them.
    public var items: [MediaItem]
    public init(channelID: String? = nil, title: String, authorName: String? = nil, items: [MediaItem]) {
        self.channelID = channelID; self.title = title; self.authorName = authorName; self.items = items
    }
}

/// Reads YouTube's public Atom feeds (`/feeds/videos.xml`).
public enum YouTubeFeedParser {
    public static func parse(_ data: Data) throws -> YouTubeFeed {
        let delegate = FeedDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw SourceError.badData("YouTube feed: " + (parser.parserError?.localizedDescription ?? "not XML"))
        }
        guard delegate.root == "feed" else { throw SourceError.badData("YouTube feed: root is \(delegate.root ?? "missing")") }
        let items = delegate.entries.compactMap(item)
        if items.isEmpty, !delegate.entries.isEmpty { throw SourceError.badData("YouTube feed: no entry has a video id") }
        // The feed-level id lacks its "UC"; the entry-level one is complete.
        let channelID = delegate.feed["yt:channelId"].flatMap { id in
            [id, "UC" + id].first(where: YouTubeURL.isChannelID)
        }
        return YouTubeFeed(channelID: channelID, title: delegate.feed["title"] ?? "", authorName: delegate.feed["name"], items: items)
    }

    private static func item(_ entry: [String: String]) -> MediaItem? {
        guard let id = entry["yt:videoId"], YouTubeURL.isVideoID(id) else { return nil }
        let link = entry["link"].flatMap { URL(string: $0) }
        let channel = entry["yt:channelId"].flatMap { channelID in
            YouTubeURL.isChannelID(channelID)
                ? ChannelSummary(ref: ChannelRef(.youtube, id: channelID), name: entry["name"] ?? "") : nil
        }
        return MediaItem(
            ref: MediaRef(.youtube, id: id), title: entry["title"] ?? "", channel: channel,
            thumbnailURL: entry["thumbnail"].flatMap { URL(string: $0) }, webURL: link ?? YouTubeURL.watch(videoID: id),
            publishedAt: entry["published"].flatMap(YTDate.parse), viewCount: entry["views"].flatMap { Int($0) },
            kind: link?.path.hasPrefix("/shorts/") == true ? .short : .video, summary: entry["media:description"])
    }
}

private final class FeedDelegate: NSObject, XMLParserDelegate {
    var root: String?
    var feed: [String: String] = [:]
    var entries: [[String: String]] = []
    private var inEntry = false
    private var text = ""

    private func set(_ name: String, _ value: String) {
        guard !value.isEmpty else { return }
        if inEntry { entries[entries.count - 1][name] = value } else { feed[name] = value }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String]) {
        if root == nil { root = name }
        text = ""
        switch name {
        case "entry": entries.append([:]); inEntry = true
        case "link" where attributes["rel"] == "alternate": set("link", attributes["href"] ?? "")
        case "media:thumbnail": set("thumbnail", attributes["url"] ?? "")
        case "media:statistics": set("views", attributes["views"] ?? "")
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "entry": inEntry = false
        case "title", "name", "published", "yt:videoId", "yt:channelId", "media:description":
            set(name, text.trimmingCharacters(in: .whitespacesAndNewlines))
        default: break
        }
        text = ""
    }
}

enum YTDate {
    static func parse(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let date = f.date(from: text) { return date }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }
}
