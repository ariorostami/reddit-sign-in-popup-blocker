import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

private let feedURL = "https://feeds.saltline.example/show.xml"

private let rss = #"""
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:podcast="https://podcastindex.org/namespace/1.0" xmlns:atom="http://www.w3.org/2005/Atom">
<channel>
 <title>Salt &amp; Line</title>
 <link>https://saltline.example/</link>
 <atom:link href="https://feeds.saltline.example/show.xml" rel="self" type="application/rss+xml"/>
 <language>en-GB</language>
 <description><![CDATA[<p>Stories from the <b>harbour</b>.</p>]]></description>
 <itunes:image href="https://img.saltline.example/show.jpg"/>
 <image><url>https://img.saltline.example/small.jpg</url><title>Wrong title</title><link>https://wrong.example</link></image>
 <item>
  <title>Fog horns</title><guid isPermaLink="false"> ep-2 </guid><pubDate>Tue, 08 Aug 2023 09:00:00 GMT</pubDate><link>https://saltline.example/2</link>
  <enclosure url="https://cdn.saltline.example/ep2.mp3?x=1&amp;y=2" length="5650889" type="audio/mpeg"/>
  <itunes:duration>17:59</itunes:duration><itunes:explicit>true</itunes:explicit><itunes:image href="https://img.saltline.example/2.jpg"/>
  <description>Short note</description><content:encoded><![CDATA[<p>Full notes &amp; links</p><p>Second</p>]]></content:encoded>
  <podcast:chapters url="https://cdn.saltline.example/ep2.json" type="application/json+chapters"/>
  <podcast:transcript url="https://cdn.saltline.example/ep2.vtt" type="text/vtt" language="de"/>
  <podcast:transcript url="https://cdn.saltline.example/ep2.srt" type="application/x-subrip"/>
  <podcast:transcript url="https://cdn.saltline.example/ep2.html" type="text/html"/>
 </item>
 <item><title>Blog post without sound</title><guid>ep-blog</guid><pubDate>Mon, 07 Aug 2023 09:00:00 GMT</pubDate></item>
 <item><title></title><pubDate>Sun, 06 Aug 2023 09:00:00 GMT</pubDate><enclosure url="https://cdn.saltline.example/ep1.m4v" length="0" type="video/x-m4v"/><itunes:duration>61</itunes:duration></item>
 <item><title>Untyped</title><guid>ep-0</guid><enclosure url="https://cdn.saltline.example/ep0.mp3"/></item>
 <item><title>A PDF</title><guid>pdf</guid><enclosure url="https://cdn.saltline.example/map.pdf" type="application/pdf"/></item>
 <item><title>Repeat</title><guid>ep-2</guid><enclosure url="https://cdn.saltline.example/dup.mp3" type="audio/mpeg"/></item>
</channel></rss>
"""#

private let atom = #"""
<feed xmlns="http://www.w3.org/2005/Atom" xml:lang="sv">
 <title>Skär Radio</title><subtitle>Öar</subtitle><link rel="alternate" href="https://skar.example/"/><logo>https://skar.example/l.png</logo>
 <entry><title type="html">Vind &amp;amp; våg</title><id>urn:1</id><updated>2024-02-01T10:00:00Z</updated><published>2024-01-31T10:00:00+01:00</published>
  <link rel="alternate" href="https://skar.example/1"/><link rel="enclosure" type="audio/mp4" length="42" href="https://skar.example/1.m4a"/>
  <content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Ett</p><p>Två</p></div></content></entry>
</feed>
"""#

private let ref2 = MediaRef.podcast(feed: feedURL, guid: "ep-2")

private func server() -> FakeServer {
    FakeServer(["feeds.saltline.example/show.xml": rss,
                "cdn.saltline.example/ep2.json": #"{"version":"1.2.0","chapters":[{"startTime":94.5,"title":"Later"},{"startTime":0,"title":"Intro"},{"startTime":50,"title":"Hidden","toc":false},{"startTime":60}]}"#])
}

@Suite struct FeedParserTests {
    @Test func rssFeed() throws {
        let f = try FeedParser.parse(Data(rss.utf8))
        #expect(f.title == "Salt & Line" && f.link?.absoluteString == "https://saltline.example/" && f.language == "en-GB")
        #expect(f.description == "Stories from the harbour." && f.imageURL?.absoluteString == "https://img.saltline.example/show.jpg")
        #expect(f.episodes.map(\.guid) == ["ep-2", "https://cdn.saltline.example/ep1.m4v", "ep-0"])
        let e = f.episodes[0]
        #expect(e.title == "Fog horns" && e.mediaURL.absoluteString == "https://cdn.saltline.example/ep2.mp3?x=1&y=2" && e.byteSize == 5_650_889)
        #expect(e.duration == 1079 && e.isExplicit && !e.isVideo && e.description == "Full notes & links\n\nSecond")
        #expect(e.imageURL?.absoluteString == "https://img.saltline.example/2.jpg" && e.link?.absoluteString == "https://saltline.example/2")
        #expect(try e.publishedAt == date("2023-08-08T09:00:00Z"))
        #expect(e.transcripts.map(\.languageCode) == ["de", "en-GB"])
        #expect(f.episodes[1].isVideo && f.episodes[1].byteSize == nil && f.episodes[1].title == "ep1" && f.episodes[1].duration == 61)
        #expect(!f.episodes[2].isVideo)
    }

    @Test func atomFeed() throws {
        let f = try FeedParser.parse(Data(atom.utf8))
        #expect(f.title == "Skär Radio" && f.description == "Öar" && f.imageURL?.absoluteString == "https://skar.example/l.png" && f.link?.absoluteString == "https://skar.example/")
        let e = try #require(f.episodes.first)
        #expect(e.guid == "urn:1" && e.title == "Vind & våg" && e.mediaURL.absoluteString == "https://skar.example/1.m4a" && e.description == "Ett\n\nTvå")
        #expect(try e.publishedAt == date("2024-01-31T09:00:00Z"))
        #expect(e.link?.absoluteString == "https://skar.example/1")
    }

    @Test func sloppyFeedsStillParse() throws {
        // Leading blank line, HTML entity, bare ampersand, undeclared namespace prefix, control character.
        let sloppy = "\n<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?><rss><channel><title>Rock &nbsp;& Roll caf\u{E9}</title>\u{8}<item><title>A &eacute; B</title><itunes:duration>5</itunes:duration><enclosure url=\"https://x.example/a.mp3?a=1&b=2\" type=\"audio/mpeg\"/></item></channel></rss>"
        let data = try #require(sloppy.data(using: .isoLatin1))
        let f = try FeedParser.parse(data)
        #expect(f.title == "Rock & Roll café")
        #expect(f.episodes.first?.title == "A é B" && f.episodes.first?.mediaURL.query() == "a=1&b=2" && f.episodes.first?.duration == 5)
    }

    @Test func oldestFirstFeedsAreTurnedAround() throws {
        func item(_ n: Int) -> String { "<item><title>\(n)</title><pubDate>0\(n) Aug 2023 09:00:00 GMT</pubDate><enclosure url=\"https://x.example/\(n).mp3\" type=\"audio/mpeg\"/></item>" }
        let f = try FeedParser.parse(Data("<rss><channel><title>S</title>\(item(1))\(item(2))\(item(3))</channel></rss>".utf8))
        #expect(f.episodes.map(\.title) == ["3", "2", "1"])
    }

    @Test func notAFeed() {
        #expect(throws: SourceError.self) { try FeedParser.parse(Data("<html><body><p>Hi</p></body></html>".utf8)) }
        #expect(throws: SourceError.self) { try FeedParser.parse(Data("nothing".utf8)) }
        #expect(throws: SourceError.self) { try FeedParser.parse(Data()) }
    }

    @Test func truncatedFeedKeepsCompleteEpisodes() throws {
        let cut = try #require(rss.range(of: "<title>Untyped"))
        #expect(try FeedParser.parse(Data(rss[..<cut.lowerBound].utf8)).episodes.count == 2)
    }
}

@Suite struct PodcastTests {
    @Test func searchUsesAppleOnlyToFindFeeds() async throws {
        let s = FakeServer(["itunes.apple.com/search": #"""
        {"resultCount":2,"results":[{"kind":"podcast","collectionName":"Salt & Line","trackName":"Salt & Line","artistName":"Mira Holt","feedUrl":"https://feeds.saltline.example/show.xml",
         "trackViewUrl":"https://podcasts.apple.com/us/podcast/id1","artworkUrl600":"https://apple.example/a.jpg","genres":["History"]},{"kind":"podcast","collectionName":"No feed"}]}
        """#])
        let page = try await PodcastSource(http: s).search(SearchQuery(text: "salt line"), page: nil)
        let c = try #require(page.items.first?.channel)
        #expect(page.items.count == 1 && page.next == nil)
        #expect(c.summary == ChannelSummary(ref: ChannelRef(.podcast, id: feedURL), name: "Salt & Line"))
        #expect(c.webURL?.absoluteString == "https://podcasts.apple.com/us/podcast/id1")
        let q = try #require(await s.queries("itunes.apple.com/search").first)
        #expect(q["term"] == "salt line" && q["media"] == "podcast" && q["entity"] == "podcast" && q["country"] == "US")
    }

    @Test func itemsAndChannel() async throws {
        let p = PodcastSource(http: server()), show = ChannelRef(.podcast, id: feedURL)
        let c = try await p.channel(show)
        #expect(c.summary.name == "Salt & Line" && c.summary.avatarURL != nil && c.descriptionText == "Stories from the harbour.")
        let items = try await p.channelItems(show, page: nil).items
        #expect(items.map(\.ref) == [ref2, .podcast(feed: feedURL, guid: "https://cdn.saltline.example/ep1.m4v"), .podcast(feed: feedURL, guid: "ep-0")])
        #expect(items.map(\.kind) == [.audio, .video, .audio])
        #expect(items[0].thumbnailURL?.lastPathComponent == "2.jpg" && items[1].thumbnailURL?.lastPathComponent == "show.jpg")
        #expect(items.allSatisfy { !$0.isSensitive })
        #expect(try await p.latest(show) == items)
    }

    @Test func detail() async throws {
        let d = try await PodcastSource(http: server()).detail(ref2)
        #expect(d.item.title == "Fog horns" && d.descriptionText == "Full notes & links\n\nSecond")
        #expect(d.playback.options.count == 1 && d.playback.options[0].isAudioOnly)
        #expect(d.chapters == [Chapter(start: 0, title: "Intro"), Chapter(start: 94.5, title: "Later")])
        #expect(d.captions.map(\.url.pathExtension) == ["vtt", "srt"])
        #expect(d.downloads == [DownloadOption(url: try url("https://cdn.saltline.example/ep2.mp3?x=1&y=2"), label: "Audio", fileExtension: "mp3", byteSize: 5_650_889, isAudioOnly: true, permission: .feedEnclosure)])
        #expect(d.tags == ["Explicit"])
        #expect(d.related.map(\.title) == ["ep1", "Untyped"])
    }

    @Test func unknownEpisodeIsNotFound() async throws {
        await #expect(throws: SourceError.notFound) { _ = try await PodcastSource(http: server()).detail(.podcast(feed: feedURL, guid: "zzz")) }
        await #expect(throws: SourceError.self) { _ = try await PodcastSource(http: server()).detail(MediaRef(.podcast, id: "junk")) }
    }

    @Test func conditionalRequests() async throws {
        let s = server()
        await s.on("feeds.saltline.example/show.xml") { r in
            r.headers["If-None-Match"] == "\"v1\"" && r.headers["If-Modified-Since"] == "Tue, 08 Aug 2023 09:00:00 GMT"
                ? .init(status: 304) : .init(headers: ["ETag": "\"v1\"", "Last-Modified": "Tue, 08 Aug 2023 09:00:00 GMT"], body: rss)
        }
        let p = PodcastSource(http: s), show = ChannelRef(.podcast, id: feedURL)
        #expect(try await p.latest(show).count == 3)
        #expect(try await p.latest(show).count == 3)
        #expect(await s.requests.count == 2)
        // Opening an episode right after the list needs no second look at the feed.
        _ = try await p.channel(show)
        #expect(await s.requests.count == 2)
    }

    @Test func cacheEvictsLeastRecentlyUsed() async throws {
        let s = FakeServer(["x.example/1": rss, "x.example/2": rss])
        let cache = FeedCache(http: s, maxEpisodes: 4)
        _ = try await cache.feed(url("https://x.example/1"), maxAge: 300)
        _ = try await cache.feed(url("https://x.example/2"), maxAge: 300)
        _ = try await cache.feed(url("https://x.example/2"), maxAge: 300)
        #expect(await s.requests.count == 2)
        _ = try await cache.feed(url("https://x.example/1"), maxAge: 300)
        #expect(await s.requests.count == 3)
    }

    @Test func resolveFeeds() async throws {
        let s = server()
        await s.on("blog.example/feed/") { _ in .init(body: "<rss><channel><title>Words</title><item><title>t</title></item></channel></rss>") }
        await s.on("blog.example/data.xml") { _ in .init(body: "<html></html>") }
        let p = PodcastSource(http: s), show = ResolvedLink.channel(ChannelRef(.podcast, id: feedURL))
        #expect(try await p.resolve(url(feedURL)) == show)
        #expect(try await p.resolve(url("feed://feeds.saltline.example/show.xml")) == show)
        #expect(try await p.resolve(url("https://blog.example/feed/")) == nil)
        #expect(try await p.resolve(url("https://blog.example/data.xml")) == nil)
        let before = await s.requests.count
        #expect(try await p.resolve(url("https://blog.example/about")) == nil)
        #expect(try await p.resolve(url("mailto:someone@blog.example")) == nil)
        #expect(await s.requests.count == before)
        await #expect(throws: SourceError.notFound) { _ = try await p.resolve(url("https://blog.example/gone.rss")) }
    }

    @Test func resolveAppleLinks() async throws {
        let s = server()
        await s.on("itunes.apple.com/lookup") { r in
            let show = #"{"wrapperType":"track","kind":"podcast","collectionId":77,"feedUrl":"https://feeds.saltline.example/show.xml"}"#
            let episode = #"{"wrapperType":"podcastEpisode","trackId":1000623780975,"episodeGuid":"ep-2","feedUrl":"https://feeds.saltline.example/show.xml"}"#
            return .init(body: #"{"results":[\#(r.url.absoluteString.contains("podcastEpisode") ? show + "," + episode : show)]}"#)
        }
        let p = PodcastSource(http: s), show = ResolvedLink.channel(ChannelRef(.podcast, id: feedURL))
        #expect(try await p.resolve(url("https://podcasts.apple.com/gb/podcast/salt-line/id77")) == show)
        #expect(try await p.resolve(url("https://podcasts.apple.com/gb/podcast/salt-line/id77?i=1000623780975")) == .media(ref2, startAt: nil))
        #expect(try await p.resolve(url("https://podcasts.apple.com/gb/podcast/salt-line/id77?i=5")) == show)
        #expect(try await p.resolve(url("https://podcasts.apple.com/gb/charts")) == nil)
        let q = await s.queries("itunes.apple.com/lookup")
        #expect(q.allSatisfy { $0["id"] == "77" && $0["country"] == "gb" })
    }
}
