import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

private func episode(_ title: String, _ inside: String = "", url: String? = nil, type: String = "audio/mpeg") -> String {
    "<item><title>\(title)</title>\(inside)<enclosure url=\"\(url ?? "https://x.example/\(title).mp3")\" type=\"\(type)\"/></item>"
}

private func feed(_ inside: String) throws -> PodcastFeed {
    try FeedParser.parse(Data("<rss><channel><title>S</title>\(inside)</channel></rss>".utf8))
}

/// Cases found in review: input that is common in the wild or hostile, and was read wrongly.
@Suite struct NativeReviewTests {
    // MARK: Text

    @Test func listItemsWithParagraphsStayOnOneLine() {
        #expect(HTMLText.plain("<ul><li><p>a</p></li><li><div>b</div></li><li></li><li>c</li></ul><p>d</p>") == "• a\n\n• b\n•\n• c\n\nd")
    }

    @Test(arguments: ["Tue, 08 Aug 2023 09:00:00 AEST", "Tue, 08 Aug 2023 09:00:00 GMT+00:00", "Tue, 08 Aug 2023 09:00:00 (UTC)"])
    func unknownZoneNamesCountAsUTC(_ text: String) {
        #expect(DateText.parse(text)?.timeIntervalSince1970 == 1_691_485_200)
    }

    /// Foundation alone encodes the percent signs again once anything else in the address needs encoding.
    @Test(arguments: [
        ("https://x.example/Folge%2012 – Meer.mp3?a=b%26c d", "https://x.example/Folge%2012%20%E2%80%93%20Meer.mp3?a=b%26c%20d"),
        ("https://x.example/100% sea.mp3", "https://x.example/100%25%20sea.mp3"),
        ("https://x.example/plain%20one.mp3?q=[1]", "https://x.example/plain%20one.mp3?q=%5B1%5D"),
        ("https://m\u{FC}ve.example/a%20b c", "https://xn--mve-hoa.example/a%20b%20c"),
    ]) func halfEncodedAddresses(_ text: String, _ expected: String) {
        #expect(SourceURL.parse(text)?.absoluteString == expected)
    }

    // MARK: Feeds

    @Test func oneUndatedEpisodeDoesNotKeepAFeedOldestFirst() throws {
        let f = try feed(episode("1", "<pubDate>01 Aug 2023 09:00:00 GMT</pubDate>") + episode("2", "<pubDate>soon</pubDate>")
            + episode("3", "<pubDate>03 Aug 2023 09:00:00 GMT</pubDate>") + episode("4", "<pubDate>04 Aug 2023 09:00:00 GMT</pubDate>"))
        let titles = f.episodes.map(\.title)
        #expect(titles.prefix(2) == ["4", "3"] && Set(titles) == ["1", "2", "3", "4"])
    }

    @Test func nestedElementsDoNotOverrideTheShow() throws {
        let f = try feed("""
            <itunes:image href="https://x.example/show.jpg"/>
            <podcast:liveItem status="ended"><title>Live</title><itunes:image href="https://x.example/live.jpg"/><link href="https://x.example/live"/></podcast:liveItem>
            """ + episode("a"))
        #expect(f.title == "S" && f.imageURL?.absoluteString == "https://x.example/show.jpg" && f.link == nil)
    }

    @Test func repairDropsReferencesToForbiddenCharacters() throws {
        let f = try feed(episode("one & two&#8; &#xFFFF;\u{FFFE}", url: "https://x.example/1.mp3") + episode("b"))
        #expect(f.episodes.map(\.title) == ["one & two", "b"])
    }

    /// A guid that changed whenever the feed was malformed would lose the episode's history.
    @Test func repairLeavesCDATAAlone() throws {
        let item = episode("a", "<guid><![CDATA[https://x.example/?a=1&b=2&copy=3&amp;c]]></guid>")
        let good = try feed(item), repaired = try feed(item + "<webMaster>A & B</webMaster>")
        #expect(good.episodes.map(\.guid) == ["https://x.example/?a=1&b=2&copy=3&amp;c"])
        #expect(repaired.episodes.map(\.guid) == good.episodes.map(\.guid))
    }

    /// AVPlayer picks the format of a local file by its extension.
    @Test(arguments: [
        ("https://x.example/play.php?id=1", "audio/mpeg", "mp3"), ("https://x.example/play", "audio/x-m4a", "m4a"), ("https://x.example/play", "audio/mp4", "m4a"),
        ("https://x.example/play.aspx", "video/mp4", "mp4"), ("https://x.example/play", "video/quicktime", "mov"), ("https://x.example/a.M4B", "audio/mpeg", "m4b"),
    ]) func downloadExtensionIsPlayable(_ address: String, _ type: String, _ ext: String) async throws {
        let server = FakeServer(["x.example/f": "<rss><channel><title>S</title>\(episode("a", "<guid>g</guid>", url: address, type: type))</channel></rss>"])
        let d = try await PodcastSource(http: server).detail(.podcast(feed: "https://x.example/f", guid: "g"))
        #expect(d.downloads.map(\.fileExtension) == [ext])
    }

    @Test func directoryDuplicatesAreMerged() async throws {
        let show = #"{"collectionName":"Salt","feedUrl":"https://x.example/f"}"#
        let server = FakeServer(["itunes.apple.com/search": #"{"results":[\#(show),\#(show)]}"#])
        #expect(try await PodcastSource(http: server).search(SearchQuery(text: "salt"), page: nil).items.count == 1)
    }

    // MARK: CCC

    /// A congress releases far more than 50 talks in a few days.
    @Test func subscribersGetEveryTalk() async throws {
        let events = (0..<80).map { #"{"guid":"g\#($0)","title":"T","release_date":"2026-12-30T00:00:00Z"}"# }.joined(separator: ",")
        let server = FakeServer(["api.media.ccc.de/public/conferences/wave26": #"{"title":"Wave","events":[\#(events)]}"#])
        #expect(try await CCCSource(http: server).latest(ChannelRef(.ccc, id: "wave26")).count == 80)
    }

    // MARK: Archive

    @Test func combiningMarksCannotHideQuerySyntax() {
        #expect(ArchiveQuery.escape("x) OR collection:\u{301}y") == "x\\) or collection\\:\u{301}y")
        #expect(ArchiveQuery.escape("a(\u{301}") == "a\\(\u{301}")
        #expect(ArchiveQuery.phrase("a\"\u{301} OR b") == "\"a\\\"\u{301} OR b\"")
    }

    @Test(arguments: [("Porn, vintage", true), ("Classic Erotica (1970s)", true), ("adult-film", true), ("adult education", false), ("Popcorn", false)])
    func sensitiveSubjectsInsideLongerOnes(_ subject: String, _ excluded: Bool) {
        #expect(ArchiveQuery.isExcluded(collections: [], subjects: [subject]) == excluded)
    }

    @Test func pagingStopsBeforeTheServicesLimit() async throws {
        let server = FakeServer(["archive.org/advancedsearch.php": #"{"response":{"numFound":500000,"docs":[]}}"#])
        let s = ArchiveSource(http: server)
        #expect(try await s.trending(page: "332").next == "333") // 333 * 30 = 9,990
        #expect(try await s.trending(page: "333").next == nil)
    }

    private func media(_ files: [String], isAudioItem: Bool = true) throws -> [ArchiveFiles.Media] {
        ArchiveFiles(try files.map { try SourceJSON(data: Data($0.utf8)) }, isAudioItem: isAudioItem).media
    }

    @Test func discsAreNotInterleaved() throws {
        let files = ["d1t1", "d1t2", "d2t1", "d2t2"].map { #"{"name":"\#($0).mp3","format":"VBR MP3","title":"\#($0)","track":"\#($0.suffix(1))"}"# }
        #expect(try media(files).map(\.label) == ["d1t1", "d1t2", "d2t1", "d2t2"])
    }

    @Test func concertFilmFiledAsAudioStillPlays() throws {
        #expect(try media([#"{"name":"show.mp4","format":"h.264","height":"480"}"#]).map(\.isAudioOnly) == [false])
        #expect(try media([#"{"name":"show.mp4","format":"h.264"}"#, #"{"name":"show.mp3","format":"VBR MP3"}"#]).map(\.isAudioOnly) == [true])
    }
}
