import Foundation

public enum MediaKind: String, Codable, Sendable, Hashable { case video, audio, short, live, upcoming }

public struct ChannelSummary: Hashable, Codable, Sendable {
    public var ref: ChannelRef
    public var name: String
    public var avatarURL: URL?
    public init(ref: ChannelRef, name: String, avatarURL: URL? = nil) {
        self.ref = ref; self.name = name; self.avatarURL = avatarURL
    }
}

/// What lists show. Cheap to build from a feed or a search result.
public struct MediaItem: Identifiable, Hashable, Codable, Sendable {
    public var ref: MediaRef
    public var title: String
    public var channel: ChannelSummary?
    public var thumbnailURL: URL?
    public var webURL: URL?
    /// Seconds. Nil when the source does not say (YouTube feeds, live streams).
    public var duration: Double?
    public var publishedAt: Date?
    public var viewCount: Int?
    public var kind: MediaKind
    /// Marked sensitive by its source. Skerry always hides these.
    public var isSensitive: Bool
    public var summary: String?
    public var id: String { ref.key }
    public init(ref: MediaRef, title: String, channel: ChannelSummary? = nil, thumbnailURL: URL? = nil, webURL: URL? = nil,
                duration: Double? = nil, publishedAt: Date? = nil, viewCount: Int? = nil, kind: MediaKind = .video,
                isSensitive: Bool = false, summary: String? = nil) {
        self.ref = ref; self.title = title; self.channel = channel; self.thumbnailURL = thumbnailURL; self.webURL = webURL
        self.duration = duration; self.publishedAt = publishedAt; self.viewCount = viewCount; self.kind = kind
        self.isSensitive = isSensitive; self.summary = summary
    }
}

public struct ChannelInfo: Identifiable, Hashable, Codable, Sendable {
    public var summary: ChannelSummary
    public var bannerURL: URL?
    public var descriptionText: String?
    public var subscriberCount: Int?
    public var webURL: URL?
    public var id: String { summary.ref.key }
    public init(summary: ChannelSummary, bannerURL: URL? = nil, descriptionText: String? = nil,
                subscriberCount: Int? = nil, webURL: URL? = nil) {
        self.summary = summary; self.bannerURL = bannerURL; self.descriptionText = descriptionText
        self.subscriberCount = subscriberCount; self.webURL = webURL
    }
}

public struct StreamOption: Identifiable, Hashable, Codable, Sendable {
    public var url: URL
    public var label: String
    public var height: Int?
    public var isAudioOnly: Bool
    public var isHLS: Bool
    public var id: String { url.absoluteString }
    public init(url: URL, label: String, height: Int? = nil, isAudioOnly: Bool = false, isHLS: Bool = false) {
        self.url = url; self.label = label; self.height = height; self.isAudioOnly = isAudioOnly; self.isHLS = isHLS
    }
}

/// Exists only when the source or the item's licence permits saving a copy.
/// A source must never create one for media whose permission it cannot establish.
public struct DownloadOption: Identifiable, Hashable, Codable, Sendable {
    /// Why saving is allowed, shown to the user and kept with the file.
    public enum Permission: Hashable, Codable, Sendable {
        case publisherEnabled            // PeerTube downloadEnabled
        case feedEnclosure               // podcast RSS enclosure
        case openLicense(String)         // licence name or URL
    }
    public var url: URL
    public var label: String
    public var fileExtension: String
    public var byteSize: Int64?
    public var isAudioOnly: Bool
    public var permission: Permission
    public var id: String { url.absoluteString }
    public init(url: URL, label: String, fileExtension: String, byteSize: Int64? = nil, isAudioOnly: Bool = false, permission: Permission) {
        self.url = url; self.label = label; self.fileExtension = fileExtension; self.byteSize = byteSize
        self.isAudioOnly = isAudioOnly; self.permission = permission
    }
}

public enum Playback: Hashable, Codable, Sendable {
    /// Best default first.
    case streams([StreamOption])
    case youtubeEmbed(videoID: String)
}

public struct Chapter: Hashable, Codable, Sendable {
    public var start: Double
    public var title: String
    public init(start: Double, title: String) { self.start = start; self.title = title }
}

public struct CaptionTrack: Identifiable, Hashable, Codable, Sendable {
    public var url: URL
    public var languageCode: String
    public var label: String
    public var isAutomatic: Bool
    public var id: String { url.absoluteString }
    public init(url: URL, languageCode: String, label: String, isAutomatic: Bool = false) {
        self.url = url; self.languageCode = languageCode; self.label = label; self.isAutomatic = isAutomatic
    }
}

public struct MediaDetail: Hashable, Codable, Sendable {
    public var item: MediaItem
    /// Plain text. Sources strip HTML before this point.
    public var descriptionText: String
    public var playback: Playback
    public var chapters: [Chapter]
    public var captions: [CaptionTrack]
    public var tags: [String]
    public var likeCount: Int?
    public var dislikeCount: Int?
    public var licenseName: String?
    public var licenseURL: URL?
    public var hasComments: Bool
    public var downloads: [DownloadOption]
    public var related: [MediaItem]
    public init(item: MediaItem, descriptionText: String = "", playback: Playback, chapters: [Chapter] = [], captions: [CaptionTrack] = [],
                tags: [String] = [], likeCount: Int? = nil, dislikeCount: Int? = nil, licenseName: String? = nil, licenseURL: URL? = nil,
                hasComments: Bool = false, downloads: [DownloadOption] = [], related: [MediaItem] = []) {
        self.item = item; self.descriptionText = descriptionText; self.playback = playback; self.chapters = chapters; self.captions = captions
        self.tags = tags; self.likeCount = likeCount; self.dislikeCount = dislikeCount; self.licenseName = licenseName; self.licenseURL = licenseURL
        self.hasComments = hasComments; self.downloads = downloads; self.related = related
    }
}

public struct Comment: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var authorName: String
    /// Stable author id used by the block list.
    public var authorID: String
    public var avatarURL: URL?
    public var text: String
    public var publishedAt: Date?
    public var likeCount: Int?
    public var replyCount: Int
    public init(id: String, authorName: String, authorID: String, avatarURL: URL? = nil, text: String, publishedAt: Date? = nil,
                likeCount: Int? = nil, replyCount: Int = 0) {
        self.id = id; self.authorName = authorName; self.authorID = authorID; self.avatarURL = avatarURL; self.text = text
        self.publishedAt = publishedAt; self.likeCount = likeCount; self.replyCount = replyCount
    }
}
