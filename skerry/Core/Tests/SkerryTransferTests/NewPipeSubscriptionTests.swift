import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct NewPipeSubscriptionTests {
    static let json = """
    {"app_version":"0.28.0","app_version_int":1000,"subscriptions":[
     {"service_id":0,"url":"https://www.youtube.com/channel/UCtidepool0123456789_-AB","name":"Tide Pool Diaries"},
     {"url":"https://www.youtube.com/channel/UCgranite0123456789_-ABC","name":"Granite Workshop"},
     {"service_id":0,"url":"http://youtube.com/channel/UCtidepool0123456789_-AB","name":"Tide Pool again"},
     {"service_id":0,"url":"https://www.youtube.com/@lanternroom","name":"Lantern Room"},
     {"service_id":1,"url":"https://soundcloud.com/a","name":"A"},
     {"service_id":1,"url":"https://soundcloud.com/b","name":"B"},
     {"service_id":2,"url":"https://media.ccc.de/c/demo2026","name":"Demo Congress"},
     {"service_id":3,"url":"https://tube.example.org/video-channels/harbour_films","name":null},
     {"service_id":3,"url":"https://tube.example.org/accounts/harbour","name":"Harbour"},
     {"service_id":5,"url":"https://space.bilibili.com/1","name":"C"},
     {"service_id":1004,"url":"https://plug.example/x","name":"D"},
     {"service_id":0,"url":null,"name":"E"},
     {"service_id":"odd","url":7},
     42
    ]}
    """

    @Test func importsKnownServicesAndCountsTheRest() throws {
        let library = try NewPipeSubscriptions.importJSON(Data(Self.json.utf8))
        #expect(library.subscriptions == [
            ChannelSummary(ref: ChannelRef(.youtube, id: "UCtidepool0123456789_-AB"), name: "Tide Pool Diaries"),
            ChannelSummary(ref: ChannelRef(.youtube, id: "UCgranite0123456789_-ABC"), name: "Granite Workshop"),
            ChannelSummary(ref: ChannelRef(.ccc, id: "demo2026"), name: "Demo Congress"),
            ChannelSummary(ref: ChannelRef(.peertube, host: "tube.example.org", id: "harbour_films"), name: "harbour_films"),
        ])
        #expect(library.links == [URL(string: "https://www.youtube.com/@lanternroom")!])
        #expect(library.skipped == [
            Skipped(reason: "SoundCloud channels are not supported", count: 2),
            Skipped(reason: "PeerTube accounts can't be followed, only their channels", count: 1),
            Skipped(reason: "BiliBili channels are not supported", count: 1),
            Skipped(reason: "Channels from service number 1004 are not supported", count: 1),
            Skipped(reason: "YouTube channels with an address that can't be read", count: 2),
            Skipped(reason: "Subscriptions that can't be read", count: 1),
        ])
    }

    @Test func nullEntryCostsNothingElse() throws {
        let json = "{\"subscriptions\":[null,[],{\"url\":\"https://www.youtube.com/channel/UCtidepool0123456789_-AB\"}]}"
        let library = try NewPipeSubscriptions.importJSON(Data(json.utf8))
        #expect(library.subscriptions.count == 1)
        #expect(library.skipped.map(\.count) == [2])
    }

    /// Work must grow with the file, not with its square.
    @Test func largeListsAreQuick() throws {
        let entries = (0..<20_000).map { "{\"service_id\":0,\"url\":\"https://www.youtube.com/@name\($0)\"},{\"service_id\":\($0 + 2000),\"url\":\"x\"}" }
        let start = ContinuousClock.now
        let library = try NewPipeSubscriptions.importJSON(Data("{\"subscriptions\":[\(entries.joined(separator: ","))]}".utf8))
        #expect(library.links.count == 20_000)
        #expect(library.skipped.count == 20_000)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func rejectsOtherJSON() {
        #expect(throws: TransferError.self) { try NewPipeSubscriptions.importJSON(Data("{\"a\":1}".utf8)) }
        #expect(throws: TransferError.self) { try NewPipeSubscriptions.importJSON(Data("{".utf8)) }
    }

    @Test func exportRoundTrips() throws {
        let channels = [
            ChannelSummary(ref: ChannelRef(.youtube, id: "UCtidepool0123456789_-AB"), name: "Tide \"Pool\" / Ö"),
            ChannelSummary(ref: ChannelRef(.peertube, host: "tube.example.org", id: "harbour_films"), name: "Harbour Films"),
            ChannelSummary(ref: ChannelRef(.ccc, id: "demo2026"), name: "Demo Congress"),
        ]
        let podcast = ChannelSummary(ref: ChannelRef(.podcast, id: "https://feeds.example.org/fog.xml"), name: "Fog Signals")
        let file = try NewPipeSubscriptions.exportJSON(channels + [podcast])
        #expect(file.skipped == [Skipped(reason: "Podcasts & RSS channels can't be stored in this format", count: 1)])
        #expect(try NewPipeSubscriptions.importJSON(file.data).subscriptions == channels)

        let object = try #require(try JSONSerialization.jsonObject(with: file.data) as? [String: Any])
        let first = try #require((object["subscriptions"] as? [[String: Any]])?.first)
        #expect(first["service_id"] as? Int == 0)
        #expect(first["url"] as? String == "https://www.youtube.com/channel/UCtidepool0123456789_-AB")
        #expect(object["app_version_int"] is Int)
    }
}
