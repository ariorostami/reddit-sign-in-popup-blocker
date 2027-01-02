import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

private let a = "framatube.org", b = "tilvids.com"
private let uuid1 = "3f0a9c52-7be1-4d86-9a3e-c41d5e6f7081"
private let uuid2 = "11111111-2222-4333-8444-555555555555"
private let uuid3 = "99999999-2222-4333-8444-555555555555"

private func video(_ uuid: String, _ name: String, host: String, channel: String = "harbour", views: Int = 10,
                   published: String = "2026-11-02T08:00:00.000Z", extra: String = "") -> String {
    """
    {"id":7,"uuid":"\(uuid)","shortUUID":"8Mvu6hvo79MAoVuZjbh5tT","name":"\(name)","truncatedDescription":"Short text","duration":125,
     "publishedAt":"\(published)","originallyPublishedAt":null,"category":{"id":null,"label":"Unknown"},"licence":{"id":null,"label":"Unknown"},
     "thumbnailPath":"/lazy-static/thumbnails/t.jpg","url":"https://\(host)/videos/watch/\(uuid)","views":\(views),"likes":4,"dislikes":1,
     "isLive":false,"nsfw":false,
     "channel":{"id":3,"name":"\(channel)","displayName":"Harbour Films","host":"\(host)","avatar":null,"avatars":[{"path":"/av/48.png","width":48},{"path":"/av/120.png","width":120}]},
     "account":{"id":1,"name":"ines","displayName":"Ines","host":"\(host)"}\(extra)}
    """
}

private func list(_ total: Int, _ videos: String...) -> String { #"{"total":\#(total),"data":[\#(videos.joined(separator: ","))]}"# }

private func source(_ server: FakeServer, _ hosts: [String] = [a, b]) -> PeerTubeSource {
    PeerTubeSource(http: server, enabledHosts: { hosts }, now: { Date(timeIntervalSince1970: 1_800_000_000) })
}

@Suite struct PeerTubeTests {
    @Test func instanceListIsUsable() {
        #expect(PeerTubeInstances.all.count == 6)
        #expect(PeerTubeInstances.all.allSatisfy { !$0.name.isEmpty && !$0.summary.isEmpty && $0.host == $0.host.lowercased() })
        #expect(PeerTubeInstances.isReviewed("FramaTube.org"))
        #expect(!PeerTubeInstances.isReviewed("evil.example"))
    }

    @Test func searchMergesHostsAndDedupesToTheOrigin() async throws {
        let server = FakeServer([
            // The first host only has a federated copy of uuid1, whose home is the second host.
            "\(a)/api/v1/search/videos": list(40, video(uuid1, "Copy", host: b), video(uuid2, "Tides", host: a)),
            "\(b)/api/v1/search/videos": list(1, video(uuid1, "Original", host: b)),
        ])
        let page = try await source(server).search(SearchQuery(text: "sea & salt"), page: nil)
        let items = page.items.compactMap(\.media)
        #expect(items.map(\.title) == ["Original", "Tides"])
        #expect(items.map(\.ref) == [MediaRef(.peertube, host: b, id: uuid1), MediaRef(.peertube, host: a, id: uuid2)])
        let first = try #require(items.first)
        #expect(first.channel?.ref == ChannelRef(.peertube, host: b, id: "harbour"))
        #expect(first.channel?.avatarURL?.absoluteString == "https://\(b)/av/120.png")
        #expect(first.thumbnailURL?.absoluteString == "https://\(b)/lazy-static/thumbnails/t.jpg")
        #expect(first.webURL?.absoluteString == "https://\(b)/w/8Mvu6hvo79MAoVuZjbh5tT")
        #expect(first.duration == 125 && first.viewCount == 10 && first.kind == .video && first.summary == "Short text")
        let q = try #require(await server.queries("\(a)/api/v1/search/videos").first)
        #expect(q["search"] == "sea & salt" && q["nsfw"] == "false" && q["start"] == "0" && q["searchTarget"] == "local" && q["isLocal"] == "true")
    }

    @Test func nextPageOnlyAsksHostsThatHaveMore() async throws {
        let server = FakeServer([
            "\(a)/api/v1/search/videos": list(40, video(uuid1, "One", host: a), video(uuid2, "Two", host: a)),
            "\(b)/api/v1/search/videos": list(1, video(uuid3, "Three", host: b)),
        ])
        let s = source(server)
        let token = try #require(try await s.search(SearchQuery(text: "x"), page: nil).next)
        _ = try await s.search(SearchQuery(text: "x"), page: token)
        #expect(await server.queries("\(a)/api/v1/search/videos").map { $0["start"] } == ["0", "2"])
        #expect(await server.queries("\(b)/api/v1/search/videos").count == 1)
        await #expect(throws: SourceError.self) { _ = try await s.search(SearchQuery(text: "x"), page: "junk") }
    }

    @Test func oneFailingHostIsTolerated() async throws {
        let server = FakeServer(["\(b)/api/v1/videos": list(1, video(uuid3, "Three", host: b))])
        await server.on("\(a)/api/v1/videos", status: 500)
        let page = try await source(server).trending(page: nil)
        #expect(page.items.map(\.title) == ["Three"])
        #expect(page.next == nil)
        #expect(await server.queries("\(b)/api/v1/videos").first?["sort"] == "-trending")
        #expect(await server.queries("\(b)/api/v1/videos").first?["nsfw"] == "false")
    }

    @Test func allHostsFailingThrows() async throws {
        let server = FakeServer()
        await server.on("\(a)/api/v1/videos", status: 500)
        await server.on("\(b)/api/v1/videos", status: 500)
        await #expect(throws: SourceError.http(500)) { _ = try await source(server).trending(page: nil) }
    }

    @Test func unreviewedHostsAndSensitiveItemsAreDropped() async throws {
        let server = FakeServer(["\(a)/api/v1/videos": list(3, video(uuid1, "Elsewhere", host: "unlisted.example"),
            video(uuid2, "Adult", host: a).replacingOccurrences(of: #""nsfw":false"#, with: #""nsfw":true"#), video(uuid3, "Good", host: a), "{}")])
        // An unreviewed host in the user's setting is never contacted.
        let page = try await source(server, [a, "unlisted.example"]).trending(page: nil)
        #expect(page.items.map(\.title) == ["Good"])
        #expect(await server.requests.allSatisfy { $0.url.host() == a })
    }

    @Test func noEnabledHostsIsAnEmptyPage() async throws {
        #expect(try await source(FakeServer(), []).trending(page: nil).items.isEmpty)
    }

    @Test func filtersAndSortsAreSent() async throws {
        let server = FakeServer([
            "\(a)/api/v1/search/videos": list(1, video(uuid1, "Old", host: a, published: "2020-01-01T00:00:00Z")),
            "\(b)/api/v1/search/videos": list(1, video(uuid2, "New", host: b, published: "2026-01-01T00:00:00Z")),
        ])
        let s = source(server)
        let page = try await s.search(SearchQuery(text: "x", sort: .newest, length: .medium, age: .week), page: nil)
        #expect(page.items.compactMap(\.media?.title) == ["New", "Old"])
        _ = try await s.search(SearchQuery(text: "x", sort: .mostViewed, length: .short), page: nil)
        _ = try await s.search(SearchQuery(text: "x", length: .long), page: nil)
        let q = await server.queries("\(a)/api/v1/search/videos")
        #expect(q[0]["sort"] == "-publishedAt" && q[0]["durationMin"] == "240" && q[0]["durationMax"] == "1200")
        #expect(q[0]["startDate"] == "2027-01-08T08:00:00Z")
        #expect(q[1]["sort"] == "-views" && q[1]["durationMax"] == "239" && q[1]["durationMin"] == nil)
        #expect(q[2]["sort"] == "-match" && q[2]["durationMin"] == "1201" && q[2]["startDate"] == nil)
    }

    @Test func channelSearch() async throws {
        let server = FakeServer(["\(a)/api/v1/search/video-channels": #"""
        {"total":2,"data":[{"id":1,"name":"harbour","displayName":"Harbour Films","host":"framatube.org","followersCount":12,"description":"Boats.","avatars":[],"banners":[{"path":"/b.jpg","width":1920}]},
        {"id":2,"name":"far","displayName":"Far","host":"unlisted.example"}]}
        """#])
        let page = try await source(server, [a]).search(SearchQuery(text: "boats", scope: .channels), page: nil)
        let c = try #require(page.items.first?.channel)
        #expect(page.items.count == 1)
        #expect(c.summary.ref == ChannelRef(.peertube, host: a, id: "harbour"))
        #expect(c.subscriberCount == 12 && c.descriptionText == "Boats." && c.bannerURL?.absoluteString == "https://\(a)/b.jpg")
        #expect(c.webURL?.absoluteString == "https://\(a)/c/harbour")
    }

    private func detailServer(downloads: Bool) -> FakeServer {
        let extra = #"""
        ,"description":"Long **text**.\nLine two","tags":["boats","sea"],"commentsEnabled":true,"downloadEnabled":\#(downloads),"state":{"id":1,"label":"Published"},
        "licence":{"id":2,"label":"Attribution - Share Alike"},
        "files":[{"resolution":{"id":480,"label":"480p"},"height":480,"size":100,"fileUrl":"https://cdn.example/w-480.mp4","fileDownloadUrl":"https://framatube.org/download/w-480.mp4"},
                 {"resolution":{"id":480,"label":"480p"},"height":480,"size":90,"fileUrl":"https://cdn.example/w-480.webm","fileDownloadUrl":"https://framatube.org/download/w-480.webm"}],
        "streamingPlaylists":[{"id":8,"type":1,"playlistUrl":"https://framatube.org/hls/master.m3u8","files":[
          {"resolution":{"id":1080,"label":"1080p"},"height":1080,"size":5000000000,"hasAudio":true,"hasVideo":true,"fileUrl":"https://framatube.org/f-1080.mp4","fileDownloadUrl":"https://framatube.org/download/f-1080.mp4"},
          {"resolution":{"id":720,"label":"720p"},"height":720,"size":5,"hasAudio":false,"hasVideo":true,"fileUrl":"https://framatube.org/f-720-mute.mp4"},
          {"resolution":{"id":480,"label":"480p"},"height":480,"size":5,"hasAudio":true,"hasVideo":true,"fileUrl":"https://framatube.org/f-480.mp4"},
          {"resolution":{"id":0,"label":"Audio only"},"height":0,"size":3,"hasAudio":true,"hasVideo":false,"fileUrl":"https://framatube.org/f-0.mp4","fileDownloadUrl":"https://framatube.org/download/f-0.mp4"}]}]
        """#
        return FakeServer([
            "\(a)/api/v1/videos/\(uuid1)": video(uuid1, "Tides", host: a, extra: extra),
            "\(a)/api/v1/videos/\(uuid1)/captions": #"""
            {"total":2,"data":[{"language":{"id":"ar","label":"Arabic"},"automaticallyGenerated":true,"captionPath":"/c-ar.vtt"},
             {"language":{"id":"en","label":"English"},"automaticallyGenerated":false,"captionPath":"/c-en.vtt","fileUrl":"https://cdn.example/c-en.vtt"}]}
            """#,
            "\(a)/api/v1/videos/\(uuid1)/chapters": #"{"chapters":[{"title":"Ebb","timecode":30},{"title":"Start","timecode":0}]}"#,
            "\(a)/api/v1/video-channels/harbour/videos": list(2, video(uuid1, "Tides", host: a), video(uuid2, "Other", host: a)),
        ])
    }

    @Test func detail() async throws {
        let d = try await source(detailServer(downloads: true)).detail(MediaRef(.peertube, host: a, id: uuid1))
        #expect(d.playback.options.map(\.url.absoluteString) == ["https://framatube.org/hls/master.m3u8", "https://framatube.org/f-1080.mp4",
            "https://cdn.example/w-480.mp4", "https://framatube.org/f-0.mp4"])
        #expect(d.playback.options.map(\.isHLS) == [true, false, false, false])
        #expect(d.playback.options.map(\.isAudioOnly) == [false, false, false, true])
        #expect(d.playback.options.map(\.label) == ["Auto", "1080p", "480p", "Audio only"])
        #expect(d.downloads.map(\.url.absoluteString) == ["https://framatube.org/download/f-1080.mp4", "https://framatube.org/download/w-480.mp4", "https://framatube.org/download/f-0.mp4"])
        #expect(d.downloads.allSatisfy { $0.permission == .publisherEnabled && $0.fileExtension == "mp4" })
        #expect(d.downloads.first?.byteSize == 5_000_000_000)
        #expect(d.captions.map(\.url.absoluteString) == ["https://framatube.org/c-ar.vtt", "https://cdn.example/c-en.vtt"])
        #expect(d.captions.map(\.isAutomatic) == [true, false])
        #expect(d.chapters == [Chapter(start: 0, title: "Start"), Chapter(start: 30, title: "Ebb")])
        #expect(d.descriptionText == "Long **text**.\nLine two")
        #expect(d.licenseName == "Attribution - Share Alike" && d.likeCount == 4 && d.dislikeCount == 1 && d.hasComments && d.tags == ["boats", "sea"])
        #expect(d.related.map(\.title) == ["Other"])
    }

    @Test func noDownloadsUnlessThePublisherEnabledThem() async throws {
        #expect(try await source(detailServer(downloads: false)).detail(MediaRef(.peertube, host: a, id: uuid1)).downloads.isEmpty)
    }

    @Test func detailSurvivesMissingExtras() async throws {
        let server = detailServer(downloads: true)
        await server.on("\(a)/api/v1/videos/\(uuid1)/captions", status: 500)
        await server.on("\(a)/api/v1/videos/\(uuid1)/chapters", status: 404)
        await server.on("\(a)/api/v1/video-channels/harbour/videos", status: 500)
        let d = try await source(server).detail(MediaRef(.peertube, host: a, id: uuid1))
        #expect(d.captions.isEmpty && d.chapters.isEmpty && d.related.isEmpty && !d.playback.options.isEmpty)
    }

    @Test func detailRefusesUnreviewedAndSensitive() async throws {
        let server = FakeServer(["\(a)/api/v1/videos/\(uuid1)": video(uuid1, "X", host: a).replacingOccurrences(of: #""nsfw":false"#, with: #""nsfw":true"#),
                                 "\(a)/api/v1/videos/\(uuid2)": video(uuid2, "X", host: "unlisted.example")])
        for ref in [MediaRef(.peertube, host: a, id: uuid1), MediaRef(.peertube, host: a, id: uuid2), MediaRef(.peertube, host: "unlisted.example", id: uuid1)] {
            await #expect(throws: SourceError.unsupported) { _ = try await source(server).detail(ref) }
        }
        #expect(await server.requests.allSatisfy { $0.url.host() == a })
    }

    @Test func liveStates() async throws {
        let live = video(uuid1, "On air", host: a, extra: #","state":{"id":1,"label":"Published"}"#).replacingOccurrences(of: #""isLive":false"#, with: #""isLive":true"#)
        let waiting = video(uuid2, "Soon", host: a, extra: #","state":{"id":4,"label":"Waiting for livestream"}"#).replacingOccurrences(of: #""isLive":false"#, with: #""isLive":true"#)
        let items = try await source(FakeServer(["\(a)/api/v1/videos": list(2, live, waiting)]), [a]).trending(page: nil).items
        #expect(items.map(\.kind) == [.live, .upcoming])
        #expect(items.map(\.duration) == [nil, nil])
    }

    @Test func commentsAndReplies() async throws {
        let account = #""account":{"name":"bo","displayName":"Bo","host":"other.example","avatars":[{"path":"/p.png","width":48}]}"#
        let server = FakeServer([
            "\(a)/api/v1/videos/\(uuid1)/comment-threads": #"""
            {"total":30,"data":[{"id":5,"threadId":5,"text":"<p>At 1:20 &amp; after</p>","createdAt":"2026-11-02T09:00:00.000Z","isDeleted":false,"totalReplies":2,\#(account)},
            {"id":6,"threadId":6,"text":"","isDeleted":true,"deletedAt":"2026-11-02T09:00:00.000Z","totalReplies":0,"account":null}]}
            """#,
            "\(a)/api/v1/videos/\(uuid1)/comment-threads/5": #"""
            {"comment":{"id":5,"text":"root",\#(account)},"children":[{"comment":{"id":8,"text":"first",\#(account)},"children":[{"comment":{"id":9,"text":"nested",\#(account)},"children":[]}]},
            {"comment":{"id":10,"text":"second",\#(account)},"children":[]}]}
            """#,
        ])
        let s = source(server), ref = MediaRef(.peertube, host: a, id: uuid1)
        let page = try await s.comments(ref, page: nil)
        #expect(page.items.count == 1)
        let c = try #require(page.items.first)
        #expect(c.id == "5" && c.text == "At 1:20 & after" && c.authorName == "Bo" && c.authorID == "bo@other.example" && c.replyCount == 2)
        #expect(page.next == "2")
        _ = try await s.comments(ref, page: page.next)
        #expect(await server.queries("\(a)/api/v1/videos/\(uuid1)/comment-threads").map { $0["start"] } == ["0", "2"])
        #expect(try await s.replies(ref, commentID: "5", page: nil).items.map(\.text) == ["first", "nested", "second"])
    }

    @Test func channelPages() async throws {
        let server = FakeServer([
            "\(a)/api/v1/video-channels/harbour": #"{"name":"harbour","displayName":"Harbour Films","host":"framatube.org","followersCount":3,"description":"Boats."}"#,
            "\(a)/api/v1/video-channels/harbour/videos": list(3, video(uuid1, "One", host: a)),
        ])
        let s = source(server), ref = ChannelRef(.peertube, host: a, id: "harbour")
        #expect(try await s.channel(ref).summary.name == "Harbour Films")
        let page = try await s.channelItems(ref, page: nil)
        #expect(page.next == "1")
        #expect(try await s.latest(ref).map(\.title) == ["One"])
        #expect(await server.requests.count == 3)
        #expect(await server.queries("\(a)/api/v1/video-channels/harbour/videos").first?["sort"] == "-publishedAt")
        await #expect(throws: SourceError.unsupported) { _ = try await s.latest(ChannelRef(.peertube, host: "unlisted.example", id: "x")) }
    }

    @Test func resolveVideos() async throws {
        let server = FakeServer(["\(a)/api/v1/videos/1717": video(uuid2, "Legacy", host: a)])
        let s = source(server)
        let ref = MediaRef(.peertube, host: a, id: uuid1)
        #expect(try await s.resolve(url("https://framatube.org/w/8Mvu6hvo79MAoVuZjbh5tT?start=1m30s")) == .media(ref, startAt: 90))
        #expect(try await s.resolve(url("https://www.framatube.org/videos/watch/\(uuid1.uppercased())")) == nil)
        #expect(try await s.resolve(url("https://framatube.org/videos/watch/\(uuid1.uppercased())")) == .media(ref, startAt: nil))
        #expect(try await s.resolve(url("https://framatube.org/videos/embed/\(uuid1)")) == .media(ref, startAt: nil))
        #expect(await server.requests.isEmpty)
        #expect(try await s.resolve(url("https://framatube.org/videos/watch/1717")) == .media(MediaRef(.peertube, host: a, id: uuid2), startAt: nil))
        #expect(try await s.resolve(url("https://unlisted.example/w/8Mvu6hvo79MAoVuZjbh5tT")) == nil)
        #expect(try await s.resolve(url("https://framatube.org/about")) == nil)
    }

    @Test func resolveChannelsAndAccounts() async throws {
        let server = FakeServer(["\(a)/api/v1/accounts/ines/video-channels": #"{"total":1,"data":[{"name":"harbour","displayName":"H","host":"framatube.org"}]}"#])
        let s = source(server)
        let channel = ResolvedLink.channel(ChannelRef(.peertube, host: a, id: "harbour"))
        #expect(try await s.resolve(url("https://framatube.org/c/harbour/videos")) == channel)
        #expect(try await s.resolve(url("https://framatube.org/video-channels/harbour")) == channel)
        #expect(try await s.resolve(url("https://tilvids.com/c/harbour@framatube.org")) == channel)
        #expect(try await s.resolve(url("https://framatube.org/c/harbour@unlisted.example")) == nil)
        #expect(try await s.resolve(url("https://framatube.org/a/ines/videos")) == channel)
    }

    @Test func resolvePlaylist() async throws {
        let server = FakeServer([
            "\(a)/api/v1/video-playlists/abc": #"{"displayName":"Winter set"}"#,
            "\(a)/api/v1/video-playlists/abc/videos": #"{"total":3,"data":[{"position":1,"video":\#(video(uuid1, "One", host: a))},{"position":2,"video":null},{"position":3,"video":\#(video(uuid2, "Two", host: a))}]}"#,
        ])
        guard case .playlist(let name, let items) = try await source(server).resolve(url("https://framatube.org/w/p/abc?playlistPosition=1")) else {
            Issue.record("expected a playlist"); return
        }
        #expect(name == "Winter set" && items.map(\.title) == ["One", "Two"])
    }
}
