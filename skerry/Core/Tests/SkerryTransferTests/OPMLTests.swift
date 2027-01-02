import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct OPMLTests {
    static let opml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <opml version="2.0"><head><title>My shows</title></head><body>
     <outline text="feeds">
      <outline type="rss" text="Fog Signals" title="Fog &amp; Signals" xmlUrl="https://feeds.example.org/fog.xml?a=1&amp;b=2"/>
      <outline text="Sea">
       <outline type="rss" text="Harbour Hour" xmlURL="feed://feeds.example.org/hour"/>
       <outline text="Deep"><outline text="Trench Talk" xmlUrl="http://feeds.example.org/trench"/></outline>
      </outline>
      <outline text="Video">
       <outline text="Tide Pool" xmlUrl="https://www.youtube.com/feeds/videos.xml?channel_id=UCtidepool0123456789_-AB"/>
       <outline text="Old name" xmlUrl="https://www.youtube.com/feeds/videos.xml?user=lanternroom"/>
       <outline text="A list" xmlUrl="https://www.youtube.com/feeds/videos.xml?playlist_id=PLabcdef"/>
       <outline xmlUrl="https://feeds.example.org/fog.xml?a=1&amp;b=2"/>
      </outline>
      <outline text="Just a note"/>
      <outline text="Bad" xmlUrl="nonsense"/>
     </outline>
    </body></opml>
    """
    static let fog = ChannelRef(.podcast, id: "https://feeds.example.org/fog.xml?a=1&b=2")
    static let hour = ChannelRef(.podcast, id: "https://feeds.example.org/hour")
    static let trench = ChannelRef(.podcast, id: "http://feeds.example.org/trench")
    static let tide = ChannelRef(.youtube, id: "UCtidepool0123456789_-AB")

    @Test func importsNestedFoldersAndYouTubeFeeds() throws {
        let library = try OPML.importData(Data(Self.opml.utf8))
        #expect(library.subscriptions == [
            ChannelSummary(ref: Self.fog, name: "Fog Signals"), ChannelSummary(ref: Self.hour, name: "Harbour Hour"),
            ChannelSummary(ref: Self.trench, name: "Trench Talk"), ChannelSummary(ref: Self.tide, name: "Tide Pool"),
        ])
        #expect(library.groups == [
            ImportedGroup(name: "Sea", members: [Self.hour, Self.trench]),
            ImportedGroup(name: "Deep", members: [Self.trench]),
            ImportedGroup(name: "Video", members: [Self.tide, Self.fog]),
        ])
        #expect(library.links == [URL(string: "https://www.youtube.com/user/lanternroom")!])
        #expect(library.skipped == [
            Skipped(reason: "YouTube playlist feeds are not supported", count: 1),
            Skipped(reason: "Entries without a feed address", count: 1),
            Skipped(reason: "Entries with a feed address that can't be read", count: 1),
        ])
    }

    /// `MediaRef` separates a podcast's feed from the episode with a line break, so a feed address can't hold one.
    @Test func refusesLineBreakInFeedAddress() throws {
        let library = try OPML.importData(Data("<opml><body><outline text=\"A\" xmlUrl=\"https://feeds.example.org/a&#10;b\"/></body></opml>".utf8))
        #expect(library.subscriptions.isEmpty)
        #expect(library.skipped == [Skipped(reason: "Entries with a feed address that can't be read", count: 1)])
    }

    @Test func largeFoldersAreQuick() throws {
        let feeds = (0..<20_000).map { "<outline text=\"F\" xmlUrl=\"https://feeds.example.org/\($0)\"/><outline text=\"U\" xmlUrl=\"https://www.youtube.com/@u\($0)\"/>" }.joined()
        let start = ContinuousClock.now
        let library = try OPML.importData(Data("<opml><body><outline text=\"All\">\(feeds)</outline></body></opml>".utf8))
        #expect(library.groups.map(\.members.count) == [20_000])
        #expect(library.links.count == 20_000)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func rejectsDamagedAndForeignXML() {
        #expect(throws: TransferError.self) { try OPML.importData(Data(Self.opml.dropLast(40).utf8)) }
        #expect(throws: TransferError.self) { try OPML.importData(Data("<rss><channel/></rss>".utf8)) }
        #expect(throws: TransferError.self) { try OPML.importData(Data()) }
    }

    /// An entity must never pull in a local file.
    @Test func ignoresExternalEntities() throws {
        let hostile = """
        <!DOCTYPE opml [<!ENTITY x SYSTEM "file:///etc/hostname">]>
        <opml><body><outline text="A&x;B" xmlUrl="https://feeds.example.org/a"/></body></opml>
        """
        let names = (try? OPML.importData(Data(hostile.utf8)))?.subscriptions.map(\.name) ?? []
        #expect(names.allSatisfy { ["AB", "A&x;B"].contains($0) })
    }

    @Test func exportRoundTrips() throws {
        let subscriptions = [
            ChannelSummary(ref: Self.fog, name: "Fog <&> \"Signals\"\nlive"), ChannelSummary(ref: Self.hour, name: "Harbour\u{1} Hour"),
            ChannelSummary(ref: Self.tide, name: "Tide Pool"),
            ChannelSummary(ref: ChannelRef(.ccc, id: "demo2026"), name: "Demo"),
        ]
        let groups = [ImportedGroup(name: "Sea & sky", members: [Self.hour, Self.tide]), ImportedGroup(name: "Both", members: [Self.hour])]
        let file = OPML.export(subscriptions: subscriptions, groups: groups, title: "Skerry")
        #expect(file.skipped == [Skipped(reason: "media.ccc.de channels can't be stored in this format", count: 1)])
        let library = try OPML.importData(file.data)
        #expect(Set(library.subscriptions) == [
            ChannelSummary(ref: Self.fog, name: "Fog <&> \"Signals\"\nlive"), ChannelSummary(ref: Self.hour, name: "Harbour Hour"),
            ChannelSummary(ref: Self.tide, name: "Tide Pool"),
        ])
        #expect(library.groups == groups)
    }
}
