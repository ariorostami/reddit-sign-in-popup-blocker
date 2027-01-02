import Foundation
import SkerryModel

public enum SponsorBlockAction: String, Codable, Sendable, CaseIterable, Hashable {
    case skip, mute
    /// Labels the whole video. Never seek on it.
    case full
    case poi, chapter
}

public enum SponsorBlockCategory: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case sponsor
    case selfPromo = "selfpromo"
    case exclusiveAccess = "exclusive_access"
    case interaction, intro, outro, preview, hook
    /// SponsorBlock advises leaving this off unless the user asks for it.
    case filler
    case musicOfftopic = "music_offtopic"
    case highlight = "poi_highlight"
    case chapter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sponsor: "Sponsor"
        case .selfPromo: "Self-promotion"
        case .exclusiveAccess: "Exclusive access"
        case .interaction: "Like and subscribe reminders"
        case .intro: "Intro"
        case .outro: "End cards and credits"
        case .preview: "Preview or recap"
        case .hook: "Hook or greeting"
        case .filler: "Filler"
        case .musicOfftopic: "Non-music part"
        case .highlight: "Highlight"
        case .chapter: "Chapter"
        }
    }

    /// SponsorBlock's own colours, which its users know the categories by.
    public var colorHex: String {
        switch self {
        case .sponsor: "#00d400"
        case .selfPromo: "#ffff00"
        case .exclusiveAccess: "#008a5c"
        case .interaction: "#cc00ff"
        case .intro: "#00ffff"
        case .outro: "#0202ed"
        case .preview: "#008fd6"
        case .hook: "#395699"
        case .filler: "#7300ff"
        case .musicOfftopic: "#ff9900"
        case .highlight: "#ff1684"
        case .chapter: "#ffd983"
        }
    }

    /// What the server accepts for this category; the first is the usual one.
    public var actions: [SponsorBlockAction] {
        switch self {
        case .sponsor, .selfPromo: [.skip, .mute, .full]
        case .exclusiveAccess: [.full]
        case .interaction, .intro, .outro, .preview, .hook, .filler: [.skip, .mute]
        case .musicOfftopic: [.skip]
        case .highlight: [.poi]
        case .chapter: [.chapter]
        }
    }
}

public struct SponsorBlockSegment: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var category: SponsorBlockCategory
    public var action: SponsorBlockAction
    public var start: Double
    public var end: Double
    public var votes: Int
    public var isLocked: Bool
    /// Length of the video when the segment was marked.
    public var videoDuration: Double?
    /// For chapters.
    public var title: String?
    public init(id: String, category: SponsorBlockCategory, action: SponsorBlockAction, start: Double, end: Double, votes: Int = 0,
                isLocked: Bool = false, videoDuration: Double? = nil, title: String? = nil) {
        self.id = id; self.category = category; self.action = action; self.start = start; self.end = end; self.votes = votes
        self.isLocked = isLocked; self.videoDuration = videoDuration; self.title = title
    }

    /// False when the video has been re-cut since the segment was marked, so its times no longer point at the right place.
    public func fits(duration: Double) -> Bool { videoDuration.map { abs($0 - duration) <= 1 } ?? true }
}

/// A segment the user marked and checked. SponsorBlock bans automated submissions.
public struct SponsorBlockDraft: Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double
    public var category: SponsorBlockCategory
    public var action: SponsorBlockAction
    public var title: String
    public init(start: Double, end: Double, category: SponsorBlockCategory, action: SponsorBlockAction? = nil, title: String = "") {
        self.start = start; self.end = end; self.category = category; self.action = action ?? category.actions[0]; self.title = title
    }

    public func isValid(videoDuration: Double) -> Bool {
        guard category.actions.contains(action), start.isFinite, end.isFinite, start >= 0, end <= videoDuration else { return false }
        switch action {
        case .full: return start == 0 && end == 0
        case .poi: return start == end
        case .chapter: return start < end && !title.isEmpty
        case .skip, .mute: return start < end
        }
    }
}

public enum SponsorBlockVote: Int, Sendable { case down = 0, up = 1, undo = 20 }

public enum SponsorBlockError: Error, Equatable, Sendable {
    case invalidDraft
    /// The server's own words, meant for the user.
    case rejected(String)
    case duplicate
}

/// Lookups send the first five characters of a hash, which many videos share, so the service does not learn what is being watched.
/// Voting and submitting are the user's own public contributions and do name the segment or video.
public struct SponsorBlockClient: Sendable {
    public static let attribution = "Uses SponsorBlock data from https://sponsor.ajay.app/"
    public static let licenseName = "CC BY-NC-SA 4.0"

    private let http: any HTTPClient
    private let userAgent: String

    /// `userAgent` is stored by SponsorBlock with each submission, as "Skerry/1.0".
    public init(http: any HTTPClient, userAgent: String = "Skerry") { self.http = http; self.userAgent = userAgent }

    /// A new random private id for voting and submitting. Treat it like a password: keep it in the Keychain.
    public static func makeUserID() -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<36).map { _ in alphabet[Int.random(in: alphabet.indices)] })
    }

    /// Sorted by start. Empty when nobody has marked this video.
    public func segments(videoID: String, categories: Set<SponsorBlockCategory>) async throws -> [SponsorBlockSegment] {
        struct Entry: Decodable {
            struct Segment: Decodable {
                var segment: [Double]
                var UUID: String
                var category: String
                var actionType: String
                var locked: Int?
                var votes: Int?
                var videoDuration: Double?
                var description: String?
            }
            var videoID: String
            var segments: [Segment]
        }
        guard !categories.isEmpty else { return [] }
        let actions = Set(categories.flatMap(\.actions))
        let url = try YTRequest.url("https://sponsor.ajay.app/api/skipSegments/" + YTExtras.hashPrefix(videoID, 5), [
            "categories": YTExtras.json(categories.map(\.rawValue).sorted()), "actionTypes": YTExtras.json(actions.map(\.rawValue).sorted()),
        ])
        guard let data = try await YTExtras.getIfAny(url, http) else { return [] }
        return try YTRequest.decode([Entry].self, data, "SponsorBlock")
            .filter { $0.videoID == videoID }
            .flatMap(\.segments)
            .compactMap { s -> SponsorBlockSegment? in
                // Categories added after this version are skipped rather than failing the whole answer.
                guard let category = SponsorBlockCategory(rawValue: s.category), let action = SponsorBlockAction(rawValue: s.actionType),
                      s.segment.count == 2, s.segment[0] >= 0, s.segment[1] >= s.segment[0] else { return nil }
                return SponsorBlockSegment(
                    id: s.UUID, category: category, action: action, start: s.segment[0], end: s.segment[1], votes: s.votes ?? 0,
                    isLocked: (s.locked ?? 0) != 0, videoDuration: s.videoDuration.flatMap { $0 > 0 ? $0 : nil },
                    title: s.description.flatMap { $0.isEmpty ? nil : $0 })
            }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
    }

    public func vote(_ vote: SponsorBlockVote, segmentID: String, userID: String) async throws {
        let url = try YTRequest.url("https://sponsor.ajay.app/api/voteOnSponsorTime", [
            "UUID": segmentID, "userID": userID, "type": String(vote.rawValue),
        ])
        _ = try await post(HTTPRequest(url, method: "POST"))
    }

    /// Returns the new segments' ids.
    public func submit(_ drafts: [SponsorBlockDraft], videoID: String, videoDuration: Double, userID: String) async throws -> [String] {
        struct Body: Encodable {
            struct Segment: Encodable { var segment: [Double]; var category: String; var actionType: String; var description: String }
            var videoID: String
            var userID: String
            var userAgent: String
            var service = "YouTube"
            var videoDuration: Double
            var segments: [Segment]
        }
        struct Created: Decodable { var UUID: String }
        guard YouTubeURL.isVideoID(videoID), videoDuration.isFinite, userID.count >= 30, !drafts.isEmpty,
              drafts.allSatisfy({ $0.isValid(videoDuration: videoDuration) }) else { throw SponsorBlockError.invalidDraft }
        let body = Body(videoID: videoID, userID: userID, userAgent: userAgent, videoDuration: videoDuration, segments: drafts.map {
            .init(segment: [$0.start, $0.end], category: $0.category.rawValue, actionType: $0.action.rawValue, description: $0.title)
        })
        let url = try YTRequest.url("https://sponsor.ajay.app/api/skipSegments", [:])
        let data = try await post(HTTPRequest(url, method: "POST", headers: ["Content-Type": "application/json"], body: JSONEncoder().encode(body)))
        return try YTRequest.decode([Created].self, data, "SponsorBlock").map(\.UUID)
    }

    private func post(_ request: HTTPRequest) async throws -> Data {
        let r = try await http.send(request)
        switch r.status {
        case 200..<300: return r.data
        case 400, 403: throw SponsorBlockError.rejected(String(decoding: r.data.prefix(1000), as: UTF8.self))
        case 409: throw SponsorBlockError.duplicate
        case 429, 503: throw SourceError.rateLimited(retryAfter: r.headers["retry-after"].flatMap(Double.init))
        default: throw SourceError.http(r.status)
        }
    }
}
