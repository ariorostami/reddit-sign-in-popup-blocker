import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct SnapshotTests {
    private func filledStore() async throws -> LibraryStore {
        let store = try await makeStore(subscribed: [tidepool, kettle])
        try await store.setTrim(start: 10, end: 5, for: kettle.ref)
        let g = try await store.createGroup(name: "Sea", symbol: "sailboat")
        try await store.addToGroup(g.id, channels: [tidepool.ref])
        try await store.saveFeed([video("1", published: day(1)), video("2", published: day(2))], for: tidepool.ref, at: day(3))
        let p = try await store.createPlaylist(name: "Evening", at: day(1))
        try await store.addToPlaylist(p.id, items: [video("2", published: day(2)), video("9"), video("2", published: day(2))], at: day(2))
        try await store.recordWatch(video("9"), at: day(4))
        try await store.recordSearch("ropes", at: day(4))
        try await store.savePosition(50, duration: 600, for: video("9").ref, at: day(4))
        _ = try await store.addDownload(video("7"), option: openOption, fileName: "7.mp4", at: day(5))
        try await store.block(orbit, at: day(6))
        try await store.block(BlockedAuthor(source: .peertube, authorID: "gull", name: "Gull", blockedAt: day(6)))
        try await store.save(StoredFilterRule(pattern: "x", isRegex: false, field: .channel, scopes: [.related]))
        try await store.save(UserSegment(media: video("9").ref, start: 1, end: 2, label: "Jingle"))
        try await store.saveQueue(SavedQueue(items: [video("9"), video("2", published: day(2))], currentIndex: 1))
        return store
    }

    @Test func roundTripsThroughJSONIntoAnEmptyLibrary() async throws {
        let source = try await filledStore()
        let snapshot = try await source.snapshot(settings: ["theme": "slate"], at: day(10))
        #expect(snapshot.media.count == 4, "each item is stored once")
        let decoded = try LibrarySnapshot(jsonData: snapshot.jsonData())
        #expect(decoded == snapshot)
        #expect(decoded.settings == ["theme": "slate"])

        for mode in [RestoreMode.merge, .replace] {
            let target = try await makeStore()
            try await target.restore(decoded, mode: mode)
            var back = try await target.snapshot(settings: ["theme": "slate"], at: day(10))
            #expect(back.downloads.map(\.state) == [.paused], "the file did not travel with the backup")
            back.downloads = snapshot.downloads
            #expect(back == snapshot)
            #expect(try await target.saveFeed([video("new", published: day(9))], for: tidepool.ref) == [], "first check after a restore is quiet")
        }
    }

    @Test func mergingTwiceChangesNothing() async throws {
        let store = try await filledStore()
        let snapshot = try await store.snapshot(at: day(10))
        try await store.restore(snapshot, mode: .merge)
        #expect(try await store.snapshot(at: day(10)) == snapshot)
    }

    @Test func mergeCombines() async throws {
        let other = try await filledStore()
        var snapshot = try await other.snapshot()
        let store = try await makeStore(subscribed: [orbit, kettle])
        let sea = try await store.createGroup(name: "Sea", symbol: "drop")
        try await store.addToGroup(sea.id, channels: [orbit.ref])
        try await store.recordWatch(video("9", "Newer title"), at: day(8))
        try await store.savePosition(70, duration: 600, for: video("9").ref, at: day(8))
        try await store.saveQueue(SavedQueue(items: [video("q")], currentIndex: 0))
        snapshot.history[0].playCount = 3
        try await store.restore(snapshot, mode: .merge)
        #expect(try await store.subscriptions().count == 3)
        #expect(try await store.subscription(for: kettle.ref)?.trimStart == 0, "this device's own settings win")
        #expect(try await store.groups().map(\.memberCount) == [2], "same-named groups are joined")
        let h = try await store.history()
        #expect(h.count == 1 && h[0].lastPlayed == day(8) && h[0].playCount == 3 && h[0].item.title == "Newer title")
        #expect(h[0].progress?.position == 70)
        #expect(try await store.loadQueue().items.map(\.ref.id) == ["q"])
    }

    @Test func replaceDropsEverythingButDownloads() async throws {
        let store = try await filledStore()
        try await store.setDownloadState(.finished, for: store.downloads()[0].id)
        var snapshot = LibrarySnapshot(createdAt: day(1))
        snapshot.subscriptions = [ChannelSubscription(channel: orbit, dateAdded: day(1))]
        try await store.restore(snapshot, mode: .replace)
        #expect(try await store.subscriptions().map(\.channel) == [orbit])
        #expect(try await store.playlists().isEmpty)
        #expect(try await store.history().isEmpty)
        #expect(try await store.groups().isEmpty)
        #expect(try await store.feed(FeedQuery()).entries.isEmpty)
        #expect(try await store.blockedChannels().isEmpty)
        #expect(try await store.filterRules().isEmpty)
        #expect(try await store.loadQueue().items.isEmpty)
        #expect(try await store.downloads().map(\.state) == [.finished], "its file is still on this device")
    }

    @Test(arguments: [RestoreMode.merge, .replace])
    func aBadSnapshotChangesNothing(mode: RestoreMode) async throws {
        let store = try await filledStore()
        let before = try await store.snapshot(at: day(10))
        var bad = LibrarySnapshot(createdAt: day(1))
        bad.subscriptions = [ChannelSubscription(channel: orbit, dateAdded: day(1))]
        bad.history = [.init(media: MediaRef(.archive, id: "not-in-media"), lastPlayed: day(1), playCount: 1)]
        await #expect(throws: LibraryError.invalidSnapshot("archive||not-in-media is used but not described")) { try await store.restore(bad, mode: mode) }
        #expect(try await store.snapshot(at: day(10)) == before)

        var hostile = before
        hostile.downloads[0].id = UUID()
        hostile.downloads[0].fileName = "../../Library/other"
        await #expect(throws: LibraryError.self) { try await store.restore(hostile, mode: mode) }
        #expect(try await store.snapshot(at: day(10)) == before)
    }

    @Test func versionAndLenientDecoding() throws {
        let minimal = try LibrarySnapshot(jsonData: Data(#"{"version":1,"createdAt":1700000000}"#.utf8))
        #expect(minimal == LibrarySnapshot(createdAt: day(0)))
        #expect(throws: LibraryError.newerSnapshot(found: 2, supported: 1)) {
            try LibrarySnapshot(jsonData: Data(#"{"version":2,"createdAt":"later","media":7}"#.utf8))
        }
        #expect { try LibrarySnapshot(jsonData: Data("nonsense".utf8)) } throws: {
            if case LibraryError.invalidSnapshot = $0 { true } else { false }
        }
    }
}
