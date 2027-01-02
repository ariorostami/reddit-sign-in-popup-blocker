import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

private func video(_ id: String, title: String = "Sounding the bay", duration: String? = "PT15M51S", live: String = "none",
                   size: (Int, Int) = (1280, 720), rating: String = "{}") -> String {
    let duration = duration.map { "\"duration\":\"\($0)\"," } ?? ""
    return """
    {"kind":"youtube#video","id":"\(id)","snippet":{"publishedAt":"2026-10-02T06:00:00Z","channelId":"\(ytChannel)","title":"\(title)",
    "description":"Chart notes\\n0:00 Setting out\\n4:10 The reef\\n12:30 Home","thumbnails":{"default":{"url":"https://i.ytimg.com/vi/\(id)/default.jpg","width":120,"height":90},
    "medium":{"url":"https://i.ytimg.com/vi/\(id)/mqdefault.jpg","width":320,"height":180}},"channelTitle":"Harbour Light Workshop","tags":["bay","chart"],
    "liveBroadcastContent":"\(live)"},"contentDetails":{\(duration)"definition":"hd","caption":"true","contentRating":\(rating)},
    "statistics":{"viewCount":"9001","likeCount":"320","commentCount":"14"},
    "status":{"embeddable":true,"license":"youtube","madeForKids":false},"player":{"embedHtml":"<iframe>","embedWidth":"\(size.0)","embedHeight":"\(size.1)"}}
    """
}

private let channelJSON = """
{"items":[{"id":"\(ytChannel)","snippet":{"title":"Harbour Light Workshop","description":"Boats, slowly.","customUrl":"@harbour.light",
"thumbnails":{"medium":{"url":"https://yt3.example/a.jpg","width":240,"height":240}}},
"statistics":{"subscriberCount":"12300","videoCount":"80","hiddenSubscriberCount":false},
"brandingSettings":{"image":{"bannerExternalUrl":"https://yt3.example/banner"}},
"contentDetails":{"relatedPlaylists":{"uploads":"UUHarbourLightWorkshop01"}}}]}
"""

private func apiError(_ code: Int, _ reason: String, detail: String? = nil, metadata: String = "{}") -> (Int, String) {
    let details = detail.map { ",\"details\":[{\"@type\":\"type.googleapis.com/google.rpc.ErrorInfo\",\"reason\":\"\($0)\",\"domain\":\"googleapis.com\",\"metadata\":\(metadata)}]" } ?? ""
    return (code, "{\"error\":{\"code\":\(code),\"message\":\"m\",\"errors\":[{\"message\":\"m\",\"domain\":\"global\",\"reason\":\"\(reason)\"}]\(details)}}")
}

private func videosReply(_ r: HTTPRequest) -> (Int, String) {
    let ids = (r.ytQuery("id") ?? "").split(separator: ",")
    return (200, "{\"items\":[" + ids.map { video(String($0)) }.joined(separator: ",") + "]}")
}

@Suite struct YTKeyedSourceTests {
    let ref = ChannelRef(.youtube, id: ytChannel)
    let mediaRef = MediaRef(.youtube, id: ytVideo)

    @Test func capabilities() async {
        let caps = await ytSource(YTMockHTTP { _ in (200, "{}") }, key: "K").capabilities
        #expect(caps == [.search, .channelSearch, .trending, .comments, .searchSort, .searchLength, .searchAge])
    }

    @Test func searchSendsFiltersAndEnriches() async throws {
        let http = YTMockHTTP { r in
            if r.url.path.hasSuffix("/search") {
                return (200, """
                {"nextPageToken":"CAUQAA","items":[{"id":{"kind":"youtube#video","videoId":"\(ytShort)"},"snippet":{"title":"A &amp;#39;B"}},
                {"id":{"kind":"youtube#video","videoId":"gone0000000"}},{"id":{"kind":"youtube#video","videoId":"\(ytVideo)"}}]}
                """)
            }
            return (200, "{\"items\":[\(video(ytVideo)),\(video(ytShort, title: "A 'B", duration: "PT40S", size: (405, 720)))]}")
        }
        let q = SearchQuery(text: "salt & tide+wind", sort: .newest, length: .medium, age: .week)
        let page = try await ytSource(http, key: " K1 ").search(q, page: "TOK")
        #expect(page.next == "CAUQAA")
        // Search order is kept; a video the API no longer returns is dropped.
        #expect(page.items.map(\.id) == ["m:youtube||\(ytShort)", "m:youtube||\(ytVideo)"])
        guard case .media(let short) = page.items[0], case .media(let long) = page.items[1] else { Issue.record("not media"); return }
        #expect(short.kind == .short)
        #expect(short.title == "A 'B")
        #expect(long.duration == 951)
        #expect(long.viewCount == 9001)
        #expect(long.kind == .video)
        #expect(long.thumbnailURL?.lastPathComponent == "mqdefault.jpg")

        let r = http.requests[0]
        #expect(r.headers["X-Ios-Bundle-Identifier"] == "org.example.Skerry")
        #expect(r.ytQuery("key") == "K1")
        #expect(r.ytQuery("q") == "salt & tide+wind")
        #expect(r.url.absoluteString.contains("q=salt%20%26%20tide%2Bwind"))
        #expect(r.ytQuery("type") == "video")
        #expect(r.ytQuery("order") == "date")
        #expect(r.ytQuery("videoDuration") == "medium")
        #expect(r.ytQuery("videoEmbeddable") == "true")
        #expect(r.ytQuery("pageToken") == "TOK")
        #expect(r.ytQuery("publishedAfter")?.hasSuffix("Z") == true)
        #expect(http.requests.count == 2)
        #expect(http.requests[1].headers["X-Ios-Bundle-Identifier"] == "org.example.Skerry")
    }

    @Test func publishedAfter() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(YouTubeSource.publishedAfter(.any, now: now) == nil)
        #expect(YouTubeSource.publishedAfter(.day, now: now) == "2027-01-14T08:00:00Z")
        #expect(YouTubeSource.publishedAfter(.year, now: now) == "2026-01-15T08:00:00Z")
    }

    @Test func channelSearch() async throws {
        let http = YTMockHTTP { r in
            r.url.path.hasSuffix("/search") ? (200, "{\"items\":[{\"id\":{\"kind\":\"youtube#channel\",\"channelId\":\"\(ytChannel)\"}}]}") : (200, channelJSON)
        }
        let page = try await ytSource(http, key: "K").search(SearchQuery(text: "boats", scope: .channels, length: .long, age: .day), page: nil)
        guard case .channel(let c)? = page.items.first else { Issue.record("no channel"); return }
        #expect(c.subscriberCount == 12300)
        #expect(c.summary.avatarURL?.absoluteString == "https://yt3.example/a.jpg")
        #expect(http.requests[0].ytQuery("type") == "channel")
        // These need type=video; sending them with type=channel is a 400.
        #expect(http.requests[0].ytQuery("videoDuration") == nil)
        #expect(http.requests[0].ytQuery("videoEmbeddable") == nil)
    }

    @Test func emptySearchSkipsEnrichment() async throws {
        let http = YTMockHTTP { _ in (200, "{\"items\":[]}") }
        #expect(try await ytSource(http, key: "K").search(SearchQuery(text: "zz"), page: nil).items.isEmpty)
        #expect(http.requests.count == 1)
    }

    @Test func trending() async throws {
        let body = "{\"nextPageToken\":\"N\",\"items\":[\(video(ytVideo, duration: "P0D", live: "live")),\(video(ytShort, duration: nil, live: "upcoming")),"
            + "\(video("ageLimited0", rating: "{\"ytRating\":\"ytAgeRestricted\"}"))]}"
        let http = YTMockHTTP { _ in (200, body) }
        let page = try await ytSource(http, key: "K").trending(page: nil)
        #expect(page.next == "N")
        #expect(page.items.map(\.kind) == [.live, .upcoming, .video])
        #expect(page.items.map(\.duration) == [nil, nil, 951])
        #expect(page.items.map(\.isSensitive) == [false, false, true])
        #expect(http.requests[0].ytQuery("chart") == "mostPopular")
        #expect(http.requests[0].ytQuery("regionCode") == "IE")
    }

    @Test func detail() async throws {
        let http = YTMockHTTP(videosReply)
        let d = try await ytSource(http, key: "K").detail(mediaRef)
        #expect(d.playback == .youtubeEmbed(videoID: ytVideo))
        #expect(d.downloads.isEmpty)
        #expect(d.likeCount == 320)
        #expect(d.tags == ["bay", "chart"])
        #expect(d.hasComments)
        #expect(d.item.channel?.ref == ref)
        #expect(d.chapters == [Chapter(start: 0, title: "Setting out"), Chapter(start: 250, title: "The reef"), Chapter(start: 750, title: "Home")])
        await #expect(throws: SourceError.notFound) {
            try await ytSource(YTMockHTTP { _ in (200, "{\"items\":[]}") }, key: "K").detail(mediaRef)
        }
    }

    @Test func licensedVideoStillHasNoDownloads() async throws {
        let body = "{\"items\":[" + video(ytVideo).replacingOccurrences(of: "\"license\":\"youtube\"", with: "\"license\":\"creativeCommon\"") + "]}"
        let d = try await ytSource(YTMockHTTP { _ in (200, body) }, key: "K").detail(mediaRef)
        #expect(d.licenseName == "Creative Commons Attribution")
        #expect(d.downloads.isEmpty)
    }

    @Test func channelAndHiddenSubscribers() async throws {
        let info = try await ytSource(YTMockHTTP { _ in (200, channelJSON) }, key: "K").channel(ref)
        #expect(info.subscriberCount == 12300)
        #expect(info.bannerURL?.absoluteString == "https://yt3.example/banner")
        #expect(info.descriptionText == "Boats, slowly.")
        let hidden = channelJSON.replacingOccurrences(of: "\"hiddenSubscriberCount\":false", with: "\"hiddenSubscriberCount\":true")
        #expect(try await ytSource(YTMockHTTP { _ in (200, hidden) }, key: "K").channel(ref).subscriberCount == nil)
    }

    @Test func channelItemsPageThroughUploads() async throws {
        let http = YTMockHTTP { r in
            guard r.url.path.hasSuffix("/playlistItems") else { return videosReply(r) }
            return (200, "{\"nextPageToken\":\"P3\",\"items\":[{\"snippet\":{\"title\":\"x\",\"resourceId\":{\"videoId\":\"\(ytVideo)\"}},\"contentDetails\":{\"videoId\":\"\(ytVideo)\"}}]}")
        }
        let page = try await ytSource(http, key: "K").channelItems(ref, page: "P2")
        #expect(page.items.map(\.ref.id) == [ytVideo])
        #expect(page.items[0].duration == 951)
        #expect(page.next == "P3")
        #expect(http.requests[0].ytQuery("playlistId") == "UUHarbourLightWorkshop01")
        #expect(http.requests[0].ytQuery("pageToken") == "P2")
    }

    @Test func enrichmentBatchesBy50() async throws {
        let ids = (0..<120).map { "vid" + String(format: "%08d", $0) }
        let http = YTMockHTTP(videosReply)
        let items = try await ytSource(http, key: "K").items(ids: ids)
        #expect(items.map(\.ref.id) == ids)
        #expect(http.requests.map { $0.ytQuery("id")?.split(separator: ",").count } == [50, 50, 20])
    }

    @Test func handleAndUserByAPI() async throws {
        let http = YTMockHTTP { _ in (200, channelJSON) }
        let s = ytSource(http, key: "K")
        #expect(try await s.resolve(try ytURL("https://youtube.com/@harbour.light")) == .channel(ref))
        #expect(try await s.resolve(try ytURL("https://youtube.com/user/harbour")) == .channel(ref))
        #expect(http.requests[0].ytQuery("forHandle") == "@harbour.light")
        #expect(http.requests[1].ytQuery("forUsername") == "harbour")
    }

    @Test func playlistByAPIReadsEveryPage() async throws {
        let http = YTMockHTTP { r in
            switch r.url.lastPathComponent {
            case "playlists": return (200, "{\"items\":[{\"id\":\"PLknots2026\",\"snippet\":{\"title\":\"Knots\"}}]}")
            case "playlistItems":
                return r.ytQuery("pageToken") == nil
                    ? (200, "{\"nextPageToken\":\"B\",\"items\":[{\"contentDetails\":{\"videoId\":\"\(ytVideo)\"}}]}")
                    : (200, "{\"items\":[{\"contentDetails\":{\"videoId\":\"\(ytShort)\"}}]}")
            default: return videosReply(r)
            }
        }
        let link = try await ytSource(http, key: "K").resolve(try ytURL("https://youtube.com/playlist?list=PLknots2026"))
        guard case .playlist(let name, let items) = link else { Issue.record("not a playlist"); return }
        #expect(name == "Knots")
        #expect(items.map(\.ref.id) == [ytVideo, ytShort])
    }

    @Test func comments() async throws {
        let c = { (id: String, author: String) in
            "{\"id\":\"\(id)\",\"snippet\":{\"authorDisplayName\":\"@tern\",\"authorProfileImageUrl\":\"https://yt3.example/t.jpg\",\(author)\"textDisplay\":\"Fine <work>\",\"likeCount\":3,\"publishedAt\":\"2026-10-03T10:00:00Z\"}}"
        }
        let withAuthor = c("Ug1", "\"authorChannelId\":{\"value\":\"UCtern\"},"), anonymous = c("Ug2", "")
        let http = YTMockHTTP { r in
            r.url.path.hasSuffix("/commentThreads")
                ? (200, "{\"nextPageToken\":\"C2\",\"items\":[{\"id\":\"Ug1\",\"snippet\":{\"totalReplyCount\":2,\"topLevelComment\":\(withAuthor)}}]}")
                : (200, "{\"items\":[\(anonymous)]}")
        }
        let s = ytSource(http, key: "K")
        let page = try await s.comments(mediaRef, page: nil)
        #expect(page.next == "C2")
        #expect(page.items == [Comment(id: "Ug1", authorName: "@tern", authorID: "UCtern", avatarURL: URL(string: "https://yt3.example/t.jpg"),
                                       text: "Fine <work>", publishedAt: Date(timeIntervalSince1970: 1_791_021_600), likeCount: 3, replyCount: 2)])
        #expect(http.requests[0].ytQuery("textFormat") == "plainText")
        let replies = try await s.replies(mediaRef, commentID: "Ug1", page: nil)
        #expect(replies.items.first?.authorID == "@tern")
        #expect(http.requests[1].ytQuery("parentId") == "Ug1")
    }

    @Test func disabledCommentsAreAnEmptyPage() async throws {
        let http = YTMockHTTP { _ in apiError(403, "commentsDisabled") }
        let page = try await ytSource(http, key: "K").comments(mediaRef, page: nil)
        #expect(page.items.isEmpty && page.next == nil)
    }

    @Test func errorMapping() async {
        let cases: [((Int, String), SourceError)] = [
            (apiError(400, "badRequest", detail: "API_KEY_INVALID"), .invalidAPIKey),
            (apiError(403, "forbidden", detail: "API_KEY_IOS_APP_BLOCKED"), .invalidAPIKey),
            (apiError(403, "accessNotConfigured"), .invalidAPIKey),
            (apiError(403, "forbidden", detail: "SERVICE_DISABLED"), .invalidAPIKey),
            (apiError(403, "quotaExceeded"), .quotaExceeded),
            (apiError(429, "rateLimitExceeded", detail: "RATE_LIMIT_EXCEEDED", metadata: "{\"quota_limit\":\"SearchPerDayPerProject\"}"), .quotaExceeded),
            (apiError(429, "rateLimitExceeded", detail: "RATE_LIMIT_EXCEEDED"), .rateLimited(retryAfter: 30)),
            (apiError(404, "videoNotFound"), .notFound),
            (apiError(400, "badRequest"), .http(400)),
            ((502, "<html>"), .http(502)),
        ]
        for (reply, expected) in cases {
            let s = ytSource(YTMockHTTP(headers: ["Retry-After": "30"]) { _ in reply }, key: "K")
            await #expect(throws: expected, "\(reply.1)") { try await s.search(SearchQuery(text: "x"), page: nil) }
        }
        await #expect(throws: SourceError.self) {
            try await ytSource(YTMockHTTP { _ in (200, "not json") }, key: "K").trending(page: nil)
        }
    }

    @Test func spentQuotaFallsBackToTheKeylessRoute() async throws {
        let http = YTMockHTTP { r in
            switch r.url.path {
            case "/oembed": (200, YTKeylessSourceTests.oembed())
            case "/feeds/videos.xml": (200, ytFeedXML)
            default: apiError(403, "quotaExceeded")
            }
        }
        let s = ytSource(http, key: "K")
        #expect(try await s.detail(mediaRef).item.title == "Re-gluing a dinghy")
        #expect(try await s.channel(ref).summary.name == "Harbour Light Workshop")
        #expect(try await s.channelItems(ref, page: nil).items.count == 2)
        await #expect(throws: SourceError.quotaExceeded) { try await s.channelItems(ref, page: "P2") }
    }

    @Test func brokenFeedFallsBackToTheAPI() async throws {
        let http = YTMockHTTP { r in
            switch r.url.lastPathComponent {
            case "videos.xml": (404, "")
            case "playlistItems": (200, "{\"items\":[{\"contentDetails\":{\"videoId\":\"\(ytVideo)\"}}]}")
            default: videosReply(r)
            }
        }
        #expect(try await ytSource(http, key: "K").latest(ref).count == 1)
        // With both down, the feed's own error drives the retry schedule.
        let down = YTMockHTTP { r in r.url.lastPathComponent == "videos.xml" ? (404, "") : apiError(403, "quotaExceeded") }
        await #expect(throws: SourceError.notFound) { try await ytSource(down, key: "K").latest(ref) }
    }

    @Test func aBrokenKeyDoesNotBlockPlayback() async throws {
        for failure in [apiError(400, "badRequest", detail: "API_KEY_INVALID"), apiError(403, "accessNotConfigured"),
                        apiError(429, "rateLimitExceeded", detail: "RATE_LIMIT_EXCEEDED")] {
            let http = YTMockHTTP { r in
                switch r.url.path {
                case "/oembed": (200, YTKeylessSourceTests.oembed())
                case "/feeds/videos.xml": (200, ytFeedXML)
                default: failure
                }
            }
            let s = ytSource(http, key: "K")
            #expect(try await s.detail(mediaRef).item.title == "Re-gluing a dinghy")
            #expect(try await s.channel(ref).summary.name == "Harbour Light Workshop")
            #expect(try await s.channelItems(ref, page: nil).items.count == 2)
            // The user still learns about it wherever the key is indispensable.
            await #expect(throws: SourceError.self) { try await s.search(SearchQuery(text: "x"), page: nil) }
            await #expect(throws: SourceError.self) { try await s.comments(mediaRef, page: nil) }
        }
    }

    @Test func suspendedProjectIsAnUnusableKey() async {
        let s = ytSource(YTMockHTTP { _ in apiError(403, "forbidden", detail: "CONSUMER_SUSPENDED") }, key: "K")
        await #expect(throws: SourceError.invalidAPIKey) { try await s.trending(page: nil) }
    }

    @Test func videoThatMayNotBeEmbeddedIsUnsupported() async {
        let body = "{\"items\":[" + video(ytVideo).replacingOccurrences(of: "\"embeddable\":true", with: "\"embeddable\":false") + "]}"
        await #expect(throws: SourceError.unsupported) { try await ytSource(YTMockHTTP { _ in (200, body) }, key: "K").detail(mediaRef) }
    }

    /// The API says playlistNotFound for the uploads of a channel that has none; its feed is simply empty.
    @Test func channelWithoutUploadsIsEmptyNotMissing() async throws {
        let http = YTMockHTTP { r in
            r.url.path == "/feeds/videos.xml" ? (200, "<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>New</title></feed>") : apiError(404, "playlistNotFound")
        }
        #expect(try await ytSource(http, key: "K").channelItems(ref, page: nil).items.isEmpty)
        let gone = YTMockHTTP { r in r.url.path == "/feeds/videos.xml" ? (404, "") : apiError(404, "playlistNotFound") }
        await #expect(throws: SourceError.notFound) { try await ytSource(gone, key: "K").channelItems(ref, page: nil) }
    }

    @Test func oneBlankImageAddressDoesNotLoseThePage() async throws {
        let blank = video(ytVideo).replacingOccurrences(of: "https://i.ytimg.com/vi/\(ytVideo)/mqdefault.jpg", with: "")
        let page = try await ytSource(YTMockHTTP { _ in (200, "{\"items\":[\(blank),\(video(ytShort))]}") }, key: "K").trending(page: nil)
        #expect(page.items.count == 2)
        #expect(page.items.first?.thumbnailURL?.lastPathComponent == "default.jpg")
        let noBanner = channelJSON.replacingOccurrences(of: "https://yt3.example/banner", with: "")
        #expect(try await ytSource(YTMockHTTP { _ in (200, noBanner) }, key: "K").channel(ref).bannerURL == nil)
    }

    @Test func quotaRunningOutMidPlaylistIsAnErrorNotAShortPlaylist() async throws {
        let http = YTMockHTTP { r in
            switch r.url.lastPathComponent {
            case "videos.xml": return (200, ytFeedXML)
            case "playlists": return (200, "{\"items\":[{\"id\":\"PLknots2026\",\"snippet\":{\"title\":\"Knots\"}}]}")
            case "playlistItems" where r.ytQuery("pageToken") == nil:
                return (200, "{\"nextPageToken\":\"B\",\"items\":[{\"contentDetails\":{\"videoId\":\"\(ytVideo)\"}}]}")
            case "playlistItems": return apiError(403, "quotaExceeded")
            default: return videosReply(r)
            }
        }
        let url = try ytURL("https://youtube.com/playlist?list=PLknots2026")
        await #expect(throws: SourceError.quotaExceeded) { try await ytSource(http, key: "K").resolve(url) }
    }

    @Test func resolvingAPlaylistOfVanishedVideosStops() async throws {
        let http = YTMockHTTP { r in
            switch r.url.lastPathComponent {
            case "playlists": return (200, "{\"items\":[{\"id\":\"PLknots2026\",\"snippet\":{\"title\":\"Knots\"}}]}")
            case "playlistItems":
                // Keeps the unfixed version from hanging the suite.
                if (r.ytQuery("pageToken")?.count ?? 0) > 40 { return (500, "") }
                return (200, "{\"nextPageToken\":\"\((r.ytQuery("pageToken") ?? "") + "x")\",\"items\":[{\"contentDetails\":{\"videoId\":\"gone0000000\"}}]}")
            default: return (200, "{\"items\":[]}")
            }
        }
        let link = try await ytSource(http, key: "K").resolve(try ytURL("https://youtube.com/playlist?list=PLknots2026"))
        #expect(link == .playlist(name: "Knots", items: []))
        #expect(http.requests.filter { $0.url.lastPathComponent == "playlistItems" }.count == YouTubeSource.maxResolvedPlaylistItems / 50)
    }

    @Test(arguments: [("PT15M51S", 951.0), ("PT1H2M3S", 3723), ("P1DT2H", 93600), ("P2D", 172800), ("PT40S", 40)])
    func durations(_ text: String, _ seconds: Double) { #expect(YTDuration.seconds(text) == seconds) }

    @Test(arguments: ["P0D", "PT0S", "", "P", "PT", "15M", "PT5X", "PT99999999999999999999S", "-PT5S", "PT5S5"])
    func badDurations(_ text: String) { #expect(YTDuration.seconds(text) == nil) }

    @Test func chaptersFollowYouTubesRules() {
        #expect(YouTubeChapters.parse("0:00 A\n0:05 B").isEmpty) // fewer than three
        #expect(YouTubeChapters.parse("0:30 A\n1:00 B\n2:00 C").isEmpty) // must start at zero
        #expect(YouTubeChapters.parse("0:00 A\n3:00 B\n2:00 C").isEmpty) // must ascend
        #expect(YouTubeChapters.parse("(0:00) - A\n• 1:02:03 B\nsee 4:00 for more\n1:10:00 | C").map(\.start) == [0, 3723, 4200])
        #expect(YouTubeChapters.parse("(0:00) - A\n• 1:02:03 B\n1:10:00 | C").map(\.title) == ["A", "B", "C"])
    }
}
