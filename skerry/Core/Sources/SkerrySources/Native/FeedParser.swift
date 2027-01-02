import Foundation
import SkerryModel
#if canImport(FoundationXML)
import FoundationXML
#endif

struct PodcastFeed: Sendable {
    var title: String
    var link: URL?
    var description: String?
    var imageURL: URL?
    var language: String?
    /// Newest first, and only entries with something playable.
    var episodes: [PodcastEpisode]
}

struct PodcastEpisode: Sendable {
    var guid: String
    var title: String
    var mediaURL: URL
    /// From the address, or from the declared type when the address is a script or has none.
    var fileExtension: String
    var isVideo: Bool
    var byteSize: Int64?
    var publishedAt: Date?
    var duration: Double?
    var description: String?
    var imageURL: URL?
    var link: URL?
    var isExplicit: Bool
    var chaptersURL: URL?
    var transcripts: [CaptionTrack]
}

/// Reads RSS 2.0 (also RSS 1.0) and Atom with the iTunes, content and Podcasting 2.0 extensions.
enum FeedParser {
    static func parse(_ data: Data) throws -> PodcastFeed {
        let first = FeedReader(data)
        if first.finished, let feed = first.feed() { return feed }
        // Many real feeds are not well-formed XML. Repair the usual mistakes once, and keep what could be read.
        let second = FeedReader(repaired(data))
        guard let feed = second.feed() else { throw SourceError.badData("not an RSS or Atom feed") }
        if !second.finished { logSourceIssue("feed \"\(feed.title)\" is malformed; kept \(feed.episodes.count) episodes") }
        return feed
    }

    /// Decodes HTML entities XML does not know, escapes bare ampersands, and drops control characters and anything before the first tag.
    private static func repaired(_ data: Data) -> Data {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        var s = text[(text.firstIndex(of: "<") ?? text.endIndex)...]
        // The text is UTF-8 from here on, whatever the declaration said.
        if s.hasPrefix("<?xml"), let end = s.range(of: "?>") { s = s[end.upperBound...] }

        var out = String.UnicodeScalarView()
        func put(_ text: some Sequence<Unicode.Scalar>) { out.append(contentsOf: text.lazy.filter(isAllowed)) }
        let c = Array(s.unicodeScalars)
        var i = 0, inCDATA = false
        while i < c.count {
            if c[i] == "<", c[i...].starts(with: "<![CDATA[".unicodeScalars) { inCDATA = true }
            if c[i] == "]", c[i...].starts(with: "]]>".unicodeScalars) { inCDATA = false }
            if c[i] == "&", !inCDATA {
                var name = String.UnicodeScalarView()
                let semi = c[(i + 1)...].prefix(10).firstIndex(of: ";")
                if let semi { name.append(contentsOf: c[(i + 1)..<semi]) }
                if let semi, !["amp", "lt", "gt", "quot", "apos"].contains(String(name)), let text = HTMLText.decodeEntity(String(name)) {
                    put((text == "&" ? "&amp;" : text == "<" ? "&lt;" : text).unicodeScalars)
                    i = semi + 1
                    continue
                }
                let isKnown = semi != nil && ["amp", "lt", "gt", "quot", "apos"].contains(String(name))
                put((isKnown ? "&" : "&amp;").unicodeScalars)
            } else {
                put(CollectionOfOne(c[i]))
            }
            i += 1
        }
        return Data(String(out).utf8)
    }

    /// One forbidden character, even written as a reference, makes XML parsers give up on the whole document.
    private static func isAllowed(_ c: Unicode.Scalar) -> Bool {
        c.value >= 32 && c.value != 0xFFFE && c.value != 0xFFFF || c == "\n" || c == "\t" || c == "\r"
    }
}

/// Names are matched with their usual prefixes instead of resolving namespaces, because feeds often forget to declare them.
private final class FeedReader: NSObject, XMLParserDelegate {
    private struct Entry {
        var text: [String: String] = [:]
        var enclosures: [[String: String]] = []
        var transcripts: [[String: String]] = []
        var image: String?, chapters: String?, link: String?
    }

    private(set) var finished = false
    private var isFeed = false
    private var stack: [String] = []
    private var show = Entry()
    private var entry: Entry?
    private var entries: [Entry] = []
    private var language: String?
    private var buffer = ""
    /// Depth of the element whose text is being collected; markup nested in it is kept for the HTML converter.
    private var captureDepth: Int?

    private static let textFields: Set<String> = [
        "title", "guid", "id", "pubdate", "dc:date", "published", "updated", "link", "description", "subtitle", "summary", "content", "logo", "url",
        "content:encoded", "itunes:duration", "itunes:explicit", "itunes:summary", "itunes:title", "language",
    ]

    init(_ data: Data) {
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        finished = parser.parse()
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        let name = name.lowercased(), parent = stack.last
        stack.append(name)
        if captureDepth != nil { buffer += "<\(name)>"; return }

        // Only direct children count: <image><title>, <source><link> and everything in <podcast:liveItem> are about something else.
        let isDirect = ["channel", "feed", "item", "entry"].contains(parent)
        switch name {
        case "channel": isFeed = true
        case "feed":
            isFeed = true
            language = attributes["xml:lang"]
        case "item", "entry": entry = Entry()
        case "enclosure" where isDirect: entry?.enclosures.append(attributes)
        case "podcast:transcript" where isDirect: entry?.transcripts.append(attributes)
        case "podcast:chapters" where isDirect: entry?.chapters = attributes["url"]
        case "itunes:image" where isDirect: edit { $0.image = attributes["href"] ?? $0.image }
        case "link" where isDirect, "atom:link" where isDirect:
            guard let href = attributes["href"] else { break }
            switch attributes["rel"] ?? "alternate" {
            case "alternate": edit { $0.link = $0.link ?? href }
            case "enclosure": entry?.enclosures.append(["url": href, "type": attributes["type"] ?? "", "length": attributes["length"] ?? ""])
            default: break
            }
        default: break
        }
        let isImageURL = parent == "image" && name == "url" && entry == nil
        if Self.textFields.contains(name), isImageURL || isDirect {
            captureDepth = stack.count
            buffer = ""
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let name = name.lowercased()
        defer { stack.removeLast() }
        if let depth = captureDepth {
            guard stack.count == depth else { buffer += "</\(name)>"; return }
            captureDepth = nil
            let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { edit { $0.text[name] = $0.text[name] ?? text } }
        } else if name == "item" || name == "entry", let done = entry {
            entries.append(done)
            entry = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if captureDepth != nil { buffer += string }
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        if captureDepth != nil { buffer += String(decoding: block, as: UTF8.self) }
    }

    private func edit(_ change: (inout Entry) -> Void) {
        guard var e = entry else { return change(&show) }
        change(&e)
        entry = e
    }

    // MARK: Result

    func feed() -> PodcastFeed? {
        guard isFeed else { return nil }
        let language = show.text["language"] ?? language
        var seen = Set<String>()
        var episodes = entries.compactMap { Self.episode($0, language: language) }.filter { seen.insert($0.guid).inserted }
        // Serials often list the oldest episode first. Without dates the feed's own order is all there is;
        // a few undated episodes stay beside the one listed before them.
        if var near = episodes.lazy.compactMap(\.publishedAt).first {
            episodes = episodes.map { e in near = e.publishedAt ?? near; return (near, e) }.sorted { $0.0 > $1.0 }.map(\.1)
        }
        let link = Self.url(show.text["link"] ?? show.link)
        return PodcastFeed(
            title: show.text["title"].map(HTMLText.line) ?? link?.host() ?? "Podcast", link: link,
            description: (show.text["description"] ?? show.text["itunes:summary"] ?? show.text["subtitle"]).map(HTMLText.plain),
            imageURL: Self.url(show.image ?? show.text["logo"] ?? show.text["url"]), language: language, episodes: episodes)
    }

    private static func url(_ s: String?) -> URL? { s.flatMap { SourceURL.parse($0) } }

    private static func episode(_ e: Entry, language: String?) -> PodcastEpisode? {
        for enclosure in e.enclosures {
            guard let url = url(enclosure["url"]), let isVideo = isVideo(type: enclosure["type"] ?? "", url) else { continue }
            let t = e.text
            let description = t["content:encoded"] ?? t["content"] ?? t["description"] ?? t["itunes:summary"] ?? t["summary"]
            return PodcastEpisode(
                guid: t["guid"] ?? t["id"] ?? url.absoluteString,
                title: (t["title"] ?? t["itunes:title"]).map(HTMLText.line) ?? url.deletingPathExtension().lastPathComponent,
                mediaURL: url, fileExtension: fileExtension(type: enclosure["type"] ?? "", url, isVideo: isVideo), isVideo: isVideo, byteSize: enclosure["length"].flatMap { Int64($0) }.flatMap { $0 > 0 ? $0 : nil },
                publishedAt: (t["pubdate"] ?? t["published"] ?? t["dc:date"] ?? t["updated"]).flatMap(DateText.parse),
                duration: t["itunes:duration"].flatMap(DurationText.parse), description: description.map(HTMLText.plain),
                imageURL: self.url(e.image), link: self.url(t["link"] ?? e.link),
                isExplicit: ["true", "yes", "explicit"].contains(t["itunes:explicit"]?.lowercased()),
                chaptersURL: self.url(e.chapters), transcripts: e.transcripts.compactMap { transcript($0, language: language) })
        }
        return nil
    }

    /// Nil when the enclosure is not something AVPlayer can open.
    private static func isVideo(type: String, _ url: URL) -> Bool? {
        let type = type.lowercased(), ext = url.pathExtension.lowercased()
        if ["ogg", "oga", "opus", "ogv", "webm", "mkv"].contains(ext) || type.contains("ogg") || type.contains("webm") || type.contains("opus") { return nil }
        if type.hasPrefix("video/") { return true }
        if type.hasPrefix("audio/") { return false }
        if videoExtensions.contains(ext) { return true }
        return audioExtensions.contains(ext) ? false : nil
    }

    private static let videoExtensions = ["mp4", "m4v", "mov", "m3u8"]
    private static let audioExtensions = ["mp3", "m4a", "m4b", "aac", "wav", "flac"]

    private static func fileExtension(type: String, _ url: URL, isVideo: Bool) -> String {
        let ext = url.pathExtension.lowercased()
        if videoExtensions.contains(ext) || audioExtensions.contains(ext) { return ext }
        let subtype = type.lowercased().split(separator: ";").first?.split(separator: "/").last.map(String.init) ?? ""
        switch subtype {
        case "quicktime": return "mov"
        case "x-m4v": return "m4v"
        case "aac", "x-aac", "aacp": return "aac"
        case "wav", "x-wav", "wave": return "wav"
        case "flac", "x-flac": return "flac"
        case "mp4", "m4a", "x-m4a", "x-m4b": return isVideo ? "mp4" : "m4a"
        default: return isVideo ? "mp4" : "mp3"
        }
    }

    /// Only timed formats; HTML and plain-text transcripts cannot follow playback.
    private static func transcript(_ a: [String: String], language: String?) -> CaptionTrack? {
        guard let url = url(a["url"]) else { return nil }
        let type = a["type"]?.lowercased() ?? ""
        guard type.contains("vtt") || type.contains("srt") || type.contains("subrip") else { return nil }
        let code = a["language"] ?? language ?? "und"
        return CaptionTrack(url: url, languageCode: code, label: LanguageName.label(code))
    }
}
