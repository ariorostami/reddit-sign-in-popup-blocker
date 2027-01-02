import Foundation
import Testing
@testable import SkerrySources

@Suite struct YTURLTests {
    static let playlist = "PLtideTables2026abcdef"

    @Test(arguments: [
        "https://www.youtube.com/watch?v=\(ytVideo)",
        "http://youtube.com/watch?feature=shared&v=\(ytVideo)&pp=zz",
        "https://m.youtube.com/watch?v=\(ytVideo)",
        "https://music.youtube.com/watch?v=\(ytVideo)&si=abc",
        "https://youtu.be/\(ytVideo)?si=abc",
        "https://www.youtube.com/shorts/\(ytVideo)",
        "https://www.youtube.com/live/\(ytVideo)?feature=share",
        "https://www.youtube.com/embed/\(ytVideo)",
        "https://www.youtube-nocookie.com/embed/\(ytVideo)",
        "https://www.youtube.com/v/\(ytVideo)",
        "https://WWW.YouTube.com/watch/?v=\(ytVideo)",
        "youtube.com/watch?v=\(ytVideo)",
        "https://www.youtube.com/attribution_link?a=x&u=%2Fwatch%3Fv%3D\(ytVideo)%26feature%3Dshare",
    ])
    func video(_ text: String) throws {
        let url = try #require(URL(string: text))
        #expect(YouTubeURL.parse(url) == .video(id: ytVideo, startAt: nil, playlistID: nil))
    }

    @Test(arguments: [
        ("https://youtu.be/\(ytVideo)?t=90", 90),
        ("https://www.youtube.com/watch?v=\(ytVideo)&t=90s", 90),
        ("https://www.youtube.com/watch?v=\(ytVideo)&t=1h2m3s", 3723),
        ("https://www.youtube.com/watch?v=\(ytVideo)&t=2m", 120),
        ("https://www.youtube.com/watch?v=\(ytVideo)#t=1m5s", 65),
        ("https://www.youtube.com/embed/\(ytVideo)?start=42", 42),
    ] as [(String, Double)])
    func startTime(_ text: String, _ seconds: Double) throws {
        let url = try #require(URL(string: text))
        #expect(YouTubeURL.parse(url) == .video(id: ytVideo, startAt: seconds, playlistID: nil))
    }

    @Test(arguments: ["abc", "", "0", "-5", "1h2x", "99999999999999999999h", "s"])
    func unusableStartTimeIsIgnored(_ t: String) throws {
        let url = try #require(URL(string: "https://youtu.be/\(ytVideo)?t=\(t)"))
        #expect(YouTubeURL.parse(url) == .video(id: ytVideo, startAt: nil, playlistID: nil))
    }

    @Test func everythingElse() throws {
        let cases: [(String, YouTubeURL.Target?)] = [
            ("https://www.youtube.com/watch?v=\(ytVideo)&list=\(Self.playlist)&index=3", .video(id: ytVideo, startAt: nil, playlistID: Self.playlist)),
            ("https://www.youtube.com/playlist?list=\(Self.playlist)", .playlist(id: Self.playlist)),
            ("https://music.youtube.com/playlist?list=\(Self.playlist)", .playlist(id: Self.playlist)),
            ("https://www.youtube.com/embed/videoseries?list=\(Self.playlist)", .playlist(id: Self.playlist)),
            ("https://www.youtube.com/channel/\(ytChannel)", .channel(id: ytChannel)),
            ("https://www.youtube.com/channel/\(ytChannel)/videos", .channel(id: ytChannel)),
            ("https://www.youtube.com/@harbour.light", .handle("harbour.light")),
            ("https://www.youtube.com/@harbour.light/streams?x=1", .handle("harbour.light")),
            ("https://www.youtube.com/@%E6%B8%AF%E3%81%AE%E7%81%AF", .handle("港の灯")),
            ("https://www.youtube.com/c/HarbourLight", .legacyName("HarbourLight", .custom)),
            ("https://www.youtube.com/user/harbourlight", .legacyName("harbourlight", .user)),
            ("https://www.youtube.com/results?search_query=dinghy", nil),
            ("https://www.youtube.com/", nil),
            ("https://www.youtube.com/channel/UCshort", nil),
            ("https://www.youtube.com/watch?v=tooshort", nil),
            ("https://www.youtube.com/@", nil),
            ("https://www.youtube.com/@bad%2Fslash", nil),
            // Dot segments would be folded away by the HTTP stack and fetch some other page.
            ("https://www.youtube.com/c/%2E%2E", nil),
            ("https://www.youtube.com/user/%2E", nil),
            ("https://www.youtube.com/@..", nil),
            ("https://youtube.com.evil.example/watch?v=\(ytVideo)", nil),
            ("https://notyoutube.com/watch?v=\(ytVideo)", nil),
            ("ftp://www.youtube.com/watch?v=\(ytVideo)", nil),
            ("https://www.youtube.com/attribution_link?u=https%3A%2F%2Fevil.example%2Fwatch%3Fv%3D\(ytVideo)", nil),
        ]
        for (text, expected) in cases {
            let url = try #require(URL(string: text))
            #expect(YouTubeURL.parse(url) == expected, "\(text)")
        }
    }

    @Test func builders() throws {
        #expect(YouTubeURL.watch(videoID: ytVideo)?.absoluteString == "https://www.youtube.com/watch?v=\(ytVideo)")
        #expect(YouTubeURL.watch(videoID: ytVideo, startAt: 61.9)?.absoluteString == "https://www.youtube.com/watch?v=\(ytVideo)&t=61")
        #expect(YouTubeURL.watch(videoID: "bad id") == nil)
        #expect(YouTubeURL.watch(videoID: ytVideo, startAt: .infinity)?.absoluteString == "https://www.youtube.com/watch?v=\(ytVideo)")
        #expect(YouTubeURL.channel(id: ytChannel)?.absoluteString == "https://www.youtube.com/channel/\(ytChannel)")
        #expect(YouTubeURL.channel(id: "@x") == nil)
        #expect(YouTubeURL.playlist(id: Self.playlist)?.absoluteString == "https://www.youtube.com/playlist?list=\(Self.playlist)")
        #expect(YouTubeURL.playlist(id: "a&b") == nil)
    }
}
