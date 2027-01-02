import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct YTKeylessSourceTests {
    let ref = ChannelRef(.youtube, id: ytChannel)
    let feed = YTMockHTTP { _ in (200, ytFeedXML) }

    @Test func capabilitiesAreEmptyAndKeyedCallsSaySo() async throws {
        let http = YTMockHTTP { _ in (500, "") }
        for source in [ytSource(http), ytSource(http, key: "  ")] {
            #expect(await source.capabilities == [])
            await #expect(throws: SourceError.needsAPIKey) { try await source.search(SearchQuery(text: "x"), page: nil) }
            await #expect(throws: SourceError.needsAPIKey) { try await source.trending(page: nil) }
            await #expect(throws: SourceError.needsAPIKey) { try await source.comments(MediaRef(.youtube, id: ytVideo), page: nil) }
            await #expect(throws: SourceError.needsAPIKey) { try await source.replies(MediaRef(.youtube, id: ytVideo), commentID: "c", page: nil) }
        }
        #expect(http.requests.isEmpty)
    }

    @Test func latestIsOneFeedRequest() async throws {
        let items = try await ytSource(feed).latest(ref)
        #expect(items.count == 2)
        #expect(feed.requests.map(\.url.absoluteString) == ["https://www.youtube.com/feeds/videos.xml?channel_id=\(ytChannel)"])
    }

    @Test func channelItemsHasOnePage() async throws {
        let page = try await ytSource(feed).channelItems(ref, page: nil)
        #expect(page.items.count == 2)
        #expect(page.next == nil)
        await #expect(throws: SourceError.needsAPIKey) { try await ytSource(feed).channelItems(ref, page: "CAUQAA") }
    }

    @Test func channelFromFeed() async throws {
        let info = try await ytSource(feed).channel(ref)
        #expect(info.summary == ChannelSummary(ref: ref, name: "Harbour Light Workshop"))
        #expect(info.webURL?.absoluteString == "https://www.youtube.com/channel/\(ytChannel)")
    }

    @Test func refsFromElsewhereAreRejectedWithoutARequest() async {
        let http = YTMockHTTP { _ in (200, "") }
        let s = ytSource(http)
        await #expect(throws: SourceError.self) { try await s.latest(ChannelRef(.peertube, host: "a.example", id: ytChannel)) }
        // Background refresh must never fall into fetching a page.
        await #expect(throws: SourceError.self) { try await s.latest(ChannelRef(.youtube, id: "@harbour")) }
        await #expect(throws: SourceError.self) { try await s.detail(MediaRef(.youtube, id: "nope&x=1")) }
        #expect(http.requests.isEmpty)
    }

    @Test func feedFailuresPassThrough() async {
        await #expect(throws: SourceError.notFound) { try await ytSource(YTMockHTTP { _ in (404, "<html>") }).latest(ref) }
        await #expect(throws: SourceError.http(500)) { try await ytSource(YTMockHTTP { _ in (500, "") }).latest(ref) }
        let busy = YTMockHTTP(headers: ["Retry-After": "120"]) { _ in (503, "") }
        await #expect(throws: SourceError.rateLimited(retryAfter: 120)) { try await ytSource(busy).latest(ref) }
    }

    static func oembed(width: Int = 200, height: Int = 113) -> String {
        """
        {"title":"Re-gluing a dinghy","author_name":"Harbour Light Workshop","author_url":"https://www.youtube.com/@harbour.light","type":"video",
        "height":\(height),"width":\(width),"version":"1.0","provider_name":"YouTube","thumbnail_height":360,"thumbnail_width":480,
        "thumbnail_url":"https://i.ytimg.com/vi/\(ytVideo)/hqdefault.jpg","html":"<iframe></iframe>"}
        """
    }

    @Test func detailByOEmbed() async throws {
        let http = YTMockHTTP { _ in (200, Self.oembed()) }
        let d = try await ytSource(http).detail(MediaRef(.youtube, id: ytVideo))
        #expect(d.playback == .youtubeEmbed(videoID: ytVideo))
        #expect(d.downloads.isEmpty)
        #expect(!d.hasComments)
        #expect(d.item.title == "Re-gluing a dinghy")
        #expect(d.item.kind == .video)
        #expect(d.item.channel?.name == "Harbour Light Workshop")
        #expect(d.item.channel?.ref.id == "@harbour.light")
        #expect(http.requests.count == 1)
        #expect(http.requests[0].url.path == "/oembed")
        #expect(http.requests[0].ytQuery("url") == "https://www.youtube.com/watch?v=\(ytVideo)")
        #expect(http.requests[0].url.absoluteString.contains("url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3D\(ytVideo)"))
        #expect(http.requests[0].ytQuery("format") == "json")
    }

    @Test func tallOEmbedIsAShort() async throws {
        let d = try await ytSource(YTMockHTTP { _ in (200, Self.oembed(width: 113, height: 200)) }).detail(MediaRef(.youtube, id: ytVideo))
        #expect(d.item.kind == .short)
    }

    @Test(arguments: [(400, SourceError.notFound), (404, .notFound), (401, .unsupported), (403, .unsupported), (500, .http(500))])
    func oembedErrors(_ status: Int, _ error: SourceError) async {
        await #expect(throws: error) { try await ytSource(YTMockHTTP { _ in (status, "Bad Request") }).detail(MediaRef(.youtube, id: ytVideo)) }
    }

    static let page = """
    <!DOCTYPE html><html><head><link rel="canonical" href="https://www.youtube.com/channel/UCwrongWrongWrongWrong00">
    <link rel="alternate" media="handheld" href="https://m.youtube.com/@harbour.light">
    <link title="RSS" type="application/rss+xml" rel="alternate" href="https://www.youtube.com/feeds/videos.xml?channel_id=\(ytChannel)">
    <meta property="og:title" content="Harbour"></head><body>{"channelId":"UCwrongWrongWrongWrong00"}</body></html>
    """

    @Test func handleUsesOnlyTheAutodiscoveryTag() async throws {
        let http = YTMockHTTP { _ in (200, Self.page) }
        let link = try await ytSource(http).resolve(try ytURL("https://youtube.com/@harbour.light/videos"))
        #expect(link == .channel(ref))
        #expect(http.requests.map(\.url.absoluteString) == ["https://www.youtube.com/@harbour.light"])
    }

    @Test func handleWithoutTagIsAnError() async throws {
        let html = Self.page.replacingOccurrences(of: "application/rss+xml", with: "text/plain")
        let url = try ytURL("https://youtube.com/@harbour.light")
        await #expect(throws: SourceError.self) { try await ytSource(YTMockHTTP { _ in (200, html) }).resolve(url) }
    }

    @Test func openingAHandleRefResolvesItOnceThenUsesTheFeed() async throws {
        let http = YTMockHTTP { $0.url.path == "/feeds/videos.xml" ? (200, ytFeedXML) : (200, Self.page) }
        let info = try await ytSource(http).channel(ChannelRef(.youtube, id: "@harbour.light"))
        #expect(info.summary.ref == ref)
        #expect(http.requests.count == 2)
    }

    @Test func legacyNames() async throws {
        let http = YTMockHTTP { $0.url.path == "/feeds/videos.xml" ? (200, ytFeedXML) : (200, Self.page) }
        let s = ytSource(http)
        #expect(try await s.resolve(try ytURL("https://youtube.com/user/harbour")) == .channel(ref))
        #expect(try await s.resolve(try ytURL("https://youtube.com/c/Harbour")) == .channel(ref))
        #expect(http.requests.map(\.url.absoluteString) == ["https://www.youtube.com/feeds/videos.xml?user=harbour", "https://www.youtube.com/c/Harbour"])
    }

    @Test func otherLinks() async throws {
        let s = ytSource(feed)
        #expect(try await s.resolve(try ytURL("https://youtu.be/\(ytVideo)?t=5")) == .media(MediaRef(.youtube, id: ytVideo), startAt: 5))
        #expect(try await s.resolve(try ytURL("https://youtube.com/channel/\(ytChannel)")) == .channel(ref))
        #expect(try await s.resolve(try ytURL("https://peertube.example/w/abc")) == nil)
        #expect(feed.requests.isEmpty)
        await #expect(throws: SourceError.unsupported) { try await s.resolve(try ytURL("https://youtube.com/results?search_query=x")) }
        let list = try await s.resolve(try ytURL("https://youtube.com/playlist?list=PLtideTables2026"))
        guard case .playlist(let name, let items) = list else { Issue.record("not a playlist"); return }
        #expect(name == "Harbour Light Workshop")
        #expect(items.count == 2)
        #expect(feed.requests.last?.ytQuery("playlist_id") == "PLtideTables2026")
    }

    @Test(arguments: ["https://www.youtube.com/youtubei/v1/player", "https://rr1.googlevideo.com/videoplayback", "https://www.youtube.com/watch?v=\(ytVideo)",
                      "https://www.youtube.com/get_video_info", "http://www.youtube.com/oembed"])
    func theAllowListItselfRefusesStreamEndpoints(_ text: String) throws {
        #expect(!YTMockHTTP.isAllowed(HTTPRequest(try ytURL(text))))
    }
}
