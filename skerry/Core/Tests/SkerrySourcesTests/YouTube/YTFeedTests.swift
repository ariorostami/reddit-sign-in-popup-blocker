import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct YTFeedTests {
    @Test func channelFeed() throws {
        let feed = try YouTubeFeedParser.parse(Data(ytFeedXML.utf8))
        #expect(feed.channelID == ytChannel)
        #expect(feed.title == "Harbour Light Workshop")
        #expect(feed.authorName == "Harbour Light Workshop")
        #expect(feed.items.count == 2)
        let first = try #require(feed.items.first)
        #expect(first.ref == MediaRef(.youtube, id: ytVideo))
        #expect(first.title == "Re-gluing a dinghy & its oars")
        #expect(first.channel == ChannelSummary(ref: ChannelRef(.youtube, id: ytChannel), name: "Harbour Light Workshop"))
        #expect(first.viewCount == 4210)
        #expect(first.kind == .video)
        #expect(first.publishedAt == Date(timeIntervalSince1970: 1_793_817_000))
        #expect(first.thumbnailURL?.host == "i2.ytimg.com")
        #expect(first.summary == "Epoxy, clamps\nand patience.")
        #expect(first.duration == nil)
        #expect(feed.items[1].kind == .short)
        #expect(feed.items[1].viewCount == nil)
        #expect(feed.items[1].summary == nil)
        #expect(feed.items[1].webURL?.path == "/shorts/\(ytShort)")
    }

    @Test func playlistFeedKeepsEachEntrysOwnChannel() throws {
        let other = "UCanotherChannelEntirely"
        let xml = """
        <feed xmlns:yt="y" xmlns:media="m" xmlns="http://www.w3.org/2005/Atom"><yt:playlistId>PLx</yt:playlistId><title>Knots</title>
        <author><name>Curator</name></author><entry><yt:videoId>\(ytVideo)</yt:videoId><yt:channelId>\(other)</yt:channelId>
        <title>Bowline</title><author><name>Rope Person</name></author></entry></feed>
        """
        let feed = try YouTubeFeedParser.parse(Data(xml.utf8))
        #expect(feed.title == "Knots")
        #expect(feed.channelID == nil)
        #expect(feed.items.first?.channel?.ref.id == other)
        #expect(feed.items.first?.channel?.name == "Rope Person")
        #expect(feed.items.first?.webURL?.absoluteString == "https://www.youtube.com/watch?v=\(ytVideo)")
    }

    @Test func emptyFeedIsNotAnError() throws {
        let feed = try YouTubeFeedParser.parse(Data("<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>New</title></feed>".utf8))
        #expect(feed.items.isEmpty)
    }

    @Test(arguments: ["<html><body>Error 404</body></html>", "", "<feed><entry>", "<feed><entry><title>No id</title></entry></feed>"])
    func rejects(_ text: String) {
        #expect(throws: SourceError.self) { try YouTubeFeedParser.parse(Data(text.utf8)) }
    }
}

@Suite struct YTFeedHealthTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let hour = 3600.0

    @Test func successUsesTheNormalIntervalAndClearsFailures() {
        let s = YouTubeFeedHealth(failures: 4).recording(.success, now: now, interval: 2 * hour)
        #expect(s == YouTubeFeedHealth(failures: 0, nextCheck: now + 2 * hour))
    }

    @Test(arguments: [YouTubeFeedHealth.Outcome.notFound, .serverError])
    func oneQuickRetryThenTheNormalInterval(_ outcome: YouTubeFeedHealth.Outcome) {
        var s = YouTubeFeedHealth()
        s = s.recording(outcome, now: now, interval: 2 * hour)
        #expect(s == YouTubeFeedHealth(failures: 1, nextCheck: now + 900))
        s = s.recording(outcome, now: now, interval: 2 * hour)
        #expect(s == YouTubeFeedHealth(failures: 2, nextCheck: now + 2 * hour))
        // However long a 404 lasts, the feed stays scheduled and never backs off further.
        for _ in 0..<50 { s = s.recording(outcome, now: now, interval: 2 * hour) }
        #expect(s.nextCheck == now + 2 * hour)
    }

    @Test func retryAfterIsHonoured() {
        let fresh = YouTubeFeedHealth()
        #expect(fresh.recording(.busy(retryAfter: 60), now: now, interval: hour).nextCheck == now + 900)
        #expect(fresh.recording(.busy(retryAfter: 7200), now: now, interval: hour).nextCheck == now + 7200)
        #expect(fresh.recording(.busy(retryAfter: nil), now: now, interval: hour).nextCheck == now + 900)
        #expect(fresh.recording(.busy(retryAfter: 1e12), now: now, interval: hour).nextCheck == now + 86400)
        #expect(fresh.recording(.busy(retryAfter: .nan), now: now, interval: hour).nextCheck == now + 900)
    }

    @Test func outcomesFromErrors() {
        #expect(YouTubeFeedHealth.Outcome(error: SourceError.notFound) == .notFound)
        #expect(YouTubeFeedHealth.Outcome(error: SourceError.http(500)) == .serverError)
        #expect(YouTubeFeedHealth.Outcome(error: SourceError.badData("x")) == .serverError)
        #expect(YouTubeFeedHealth.Outcome(error: SourceError.rateLimited(retryAfter: 5)) == .busy(retryAfter: 5))
        // Says nothing about the feed.
        #expect(YouTubeFeedHealth.Outcome(error: SourceError.offline) == nil)
        #expect(YouTubeFeedHealth.Outcome(error: CancellationError()) == nil)
    }
}
