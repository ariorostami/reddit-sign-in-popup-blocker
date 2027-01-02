import Foundation
import SkerryModel
@testable import SkerrySources
import Testing

/// What works without an API key, and the three optional services. Nothing here asks YouTube for a stream.
@Suite(.enabled(if: Live.isOn, "Set SKERRY_LIVE=1 to ask the real services"), .timeLimit(.minutes(5)))
struct YouTubeLiveTests {
    private func source(_ client: LiveClient) -> YouTubeSource { YouTubeSource(http: client, apiKey: { nil }, bundleID: "com.ariorostami.skerry") }

    @Test func handleAndFeed() async {
        let ref = await Live.check("YouTube", "handle to channel id") { client in
            let link = try await source(client).resolve(try need(URL(string: "https://www.youtube.com/@BlenderOfficial"), "odd address"))
            guard case .channel(let ref) = link else { throw SourceError.badData("not a channel") }
            try need(YouTubeURL.isChannelID(ref.id), "not a channel id: \(ref.id)")
            return (ref, ref.id)
        }
        guard let ref else { return }
        await Live.check("YouTube", "channel feed") { client in
            let info = try await source(client).channel(ref)
            let items = try await source(client).latest(ref)
            // The feed has no lengths.
            try Live.expectComplete(items, needsLength: false)
            try need(items.allSatisfy { YouTubeURL.isVideoID($0.ref.id) && $0.channel?.ref == ref }, "an entry lacks its id or channel")
            try need(items.contains { $0.viewCount != nil }, "no view counts")
            return ((), "\(info.summary.name), \(items.count) videos")
        }
    }

    @Test func embedDetails() async {
        await Live.check("YouTube", "oEmbed") { client in
            let detail = try await source(client).detail(MediaRef(.youtube, id: "aqz-KE-bpKQ"))
            try need(detail.playback == .youtubeEmbed(videoID: "aqz-KE-bpKQ") && detail.downloads.isEmpty, "not YouTube's player")
            try need(!detail.item.title.isEmpty && detail.item.channel?.name.isEmpty == false && detail.item.thumbnailURL != nil, "no title, channel or picture")
            return ((), detail.item.title)
        }
    }

    /// A video that is old and popular enough for every service to know it.
    private static let famous = "dQw4w9WgXcQ"

    @Test func sponsorBlock() async {
        await Live.check("SponsorBlock", "segments") { client in
            // Any single video can lose its segments in a vote, so ask for several with long spoken or silent parts around the music.
            let videos = [Self.famous, "9bZkp7q19f0", "kJQP7kiw5Fk", "OPf0YbXqDm0", "fJ9rUzIMcZQ", "RgKAFK5djSk", "JGwWNGJdvx8", "hT_nvWreIhg", "09R8_2nJtjg"]
            var found: [SponsorBlockSegment] = [], known = 0
            for video in videos {
                // Decoding covers every video that shares the hash prefix, not only this one.
                let segments = try await SponsorBlockClient(http: client).segments(videoID: video, categories: Set(SponsorBlockCategory.allCases))
                found += segments
                if !segments.isEmpty { known += 1 }
            }
            try need(!found.isEmpty, "no segments for any of \(videos.count) very popular videos")
            try need(found.contains { $0.videoDuration != nil }, "no segment says how long the video was")
            return ((), "\(known) of \(videos.count) videos have segments: \(Set(found.map(\.category.rawValue)).sorted().joined(separator: ", "))")
        }
    }

    @Test func deArrow() async {
        struct Branding: Decodable {
            struct Title: Decodable { var title: String; var original: Bool; var votes: Int; var locked: Bool }
            var titles: [Title]
        }
        await Live.check("DeArrow", "titles") { client in
            let title = try await DeArrowClient(http: client).title(videoID: Self.famous)
            // No title is a normal answer, so look at the document too.
            let url = try need(URL(string: "https://sponsor.ajay.app/api/branding/" + YTExtras.hashPrefix(Self.famous, 4)), "odd address")
            let all = try JSONDecoder().decode([String: Branding].self, from: try await client.get(url).data)
            try need(all.values.contains { !$0.titles.isEmpty }, "no titles for any of \(all.count) videos")
            return ((), "\(all.count) videos share the prefix; title: \(title ?? "original")")
        }
    }

    @Test func dislikes() async {
        await Live.check("Return YouTube Dislike", "estimate") { client in
            let estimate = try need(try await DislikeClient(http: client).estimate(videoID: Self.famous), "not known")
            try need(estimate.likes > 1000 && estimate.dislikes > 0, "unlikely numbers: \(estimate)")
            return ((), "\(estimate.likes) likes, about \(estimate.dislikes) dislikes")
        }
    }
}
