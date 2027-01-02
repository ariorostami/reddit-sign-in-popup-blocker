import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

/// Cases found in review: hostile or careless input, and rules that only held for the feed.
@Suite struct RegressionTests {
    // MARK: Opening

    @Test func negativeVersionThrowsInsteadOfCrashing() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("library.sqlite").path
        try Database(path: path).execute("PRAGMA user_version = -3")
        #expect { try LibraryStore(path: path) } throws: { if case LibraryError.cannotOpen = $0 { true } else { false } }
    }

    // MARK: Feed

    @Test(arguments: [(Int.max, 3), (2, 2), (0, 0), (-1, 0), (Int.min, 0)])
    func anyFeedLimitIsSafe(limit: Int, expected: Int) async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed((1...3).map { video("\($0)") }, for: tidepool.ref)
        #expect(try await store.feed(FeedQuery(limit: limit)).entries.count == expected)
    }

    @Test func anUndatedItemSeenAgainIsNotANewUpload() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([video("a", published: nil)], for: tidepool.ref, at: day(1))
        try await store.saveFeed([video("a", published: nil)], for: tidepool.ref, at: day(9))
        #expect(try await store.subscription(for: tidepool.ref)?.latestUpload == day(1))
    }

    @Test func aKnownDateIsUsedWhenTheFeedOmitsIt() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.save([video("a", published: day(1))])
        try await store.saveFeed([video("a", published: nil), video("b", published: day(2))], for: tidepool.ref, at: day(9))
        #expect(try await store.feed().entries.map(\.item.ref.id) == ["b", "a"])
        #expect(try await store.subscription(for: tidepool.ref)?.latestUpload == day(2))
    }

    @Test func aFutureDateDoesNotPinAnItemToTheTop() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([video("typo", published: day(9_000)), video("soon", published: day(5), kind: .upcoming)], for: tidepool.ref, at: day(3))
        try await store.saveFeed([video("typo", published: day(9_000)), video("new", published: day(4))], for: tidepool.ref, at: day(4))
        #expect(try await store.feed().entries.first?.item.ref.id == "new")
        #expect(try await store.subscription(for: tidepool.ref)?.latestUpload == day(4))
        // Once its date has come, the item takes its real place.
        try await store.saveFeed([video("soon", published: day(5))], for: tidepool.ref, at: day(6))
        #expect(try await store.feed().entries.map(\.item.ref.id) == ["soon", "new", "typo"])
        let target = try await makeStore()
        try await target.restore(try await store.snapshot(), mode: .replace)
        #expect(try await target.feed().entries.map(\.item.ref.id) == ["soon", "new", "typo"])
    }

    @Test func anItemKnownToBeSensitiveIsNeverAnnounced() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([], for: tidepool.ref, at: day(0))
        try await store.save([video("1", sensitive: true)])
        #expect(try await store.saveFeed([video("1")], for: tidepool.ref, at: day(2)) == [], "this feed does not carry the mark")
    }

    @Test(arguments: [(Double.nan, 900.0), (.infinity, 86_400), (-5, 0), (1e12, 86_400), (120, 120)])
    func retryAfterFromAServerIsBounded(asked: Double, expected: Double) async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.recordFeedFailure(for: tidepool.ref, at: day(1), retryAfter: asked)
        #expect(try await store.feedCheck(for: tidepool.ref)?.nextCheck == day(1).addingTimeInterval(expected))
    }

    @Test func aFailingFeedIsTriedSoonAndThenAtTheNormalPace() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        var waits: [Double] = []
        for _ in 0..<4 {
            try await store.recordFeedFailure(for: tidepool.ref, at: day(1))
            waits.append(try #require(try await store.feedCheck(for: tidepool.ref)?.nextCheck).timeIntervalSince(day(1)))
        }
        #expect(waits == [900, 3_600, 3_600, 3_600])
    }

    @Test func aClockSetBackDoesNotStopChecks() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([], for: tidepool.ref, at: day(5_000))
        #expect(try await store.dueChannels(at: day(1)).count == 1)
    }

    @Test func anEmptyNameDoesNotReplaceAKnownOne() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.updateChannel(ChannelSummary(ref: tidepool.ref, name: ""))
        #expect(try await store.subscription(for: tidepool.ref)?.channel.name == "Harbour Notes")
        try await store.save([video("1")])
        try await store.save([video("1", in: ChannelSummary(ref: tidepool.ref, name: ""))])
        #expect(try await store.media(for: video("1").ref)?.channel == tidepool)
        try await store.save([MediaItem(ref: video("1").ref, title: "x", channel: ChannelSummary(ref: orbit.ref, name: ""))])
        #expect(try await store.media(for: video("1").ref)?.channel?.name == "", "another channel's name is not its name")
    }

    // MARK: Durations

    @Test func zeroDurationMeansUnknown() async throws {
        let store = try await makeStore()
        let ref = video("1").ref
        try await store.save([video("1", duration: 600)])
        try await store.save([video("1", duration: 0)])
        #expect(try await store.media(for: ref)?.duration == 600)
        // YouTube's player reports 0 until it has loaded the video.
        try await store.savePosition(590, duration: 0, for: ref)
        #expect(try await store.position(for: ref)?.duration == 600)
        #expect(try await store.position(for: ref)?.isWatched == true)
    }

    // MARK: Sensitive items

    @Test func sensitiveItemsAreLeftOutOfEveryList() async throws {
        let store = try await makeStore()
        var hidden = video("bad", duration: 100, sensitive: true); hidden.thumbnailURL = URL(string: "https://img.example/bad.jpg")
        let items = [hidden, video("1", duration: 50), video("2", duration: 50), video("3", duration: 50)]
        let p = try await store.createPlaylist(name: "P")
        try await store.addToPlaylist(p.id, items: items)
        for item in items { try await store.recordWatch(item) }
        try await store.saveQueue(SavedQueue(items: items, currentIndex: 2))

        let entries = try await store.playlistEntries(p.id)
        #expect(entries.map(\.item.ref.id) == ["1", "2", "3"])
        let shown = try #require(try await store.playlist(p.id))
        #expect(shown.itemCount == 3 && shown.totalDuration == 150 && shown.thumbnailURL == nil)
        #expect(try await store.history().count == 3)
        let queue = try await store.loadQueue()
        #expect(queue.items.map(\.ref.id) == ["1", "2", "3"] && queue.currentIndex == 1)

        // Moving counts only the entries the user sees.
        try await store.movePlaylistEntry(entries[2].id, to: 0)
        #expect(try await store.playlistEntries(p.id).map(\.item.ref.id) == ["3", "1", "2"])
        try await store.movePlaylistEntry(entries[2].id, to: 1)
        #expect(try await store.playlistEntries(p.id).map(\.item.ref.id) == ["1", "3", "2"])
        try await store.movePlaylistEntry(entries[2].id, to: 2)
        #expect(try await store.playlistEntries(p.id).map(\.item.ref.id) == ["1", "2", "3"])

        // A backup carries the mark along.
        let target = try await makeStore()
        try await target.restore(try await store.snapshot(), mode: .merge)
        #expect(try await target.media(for: hidden.ref)?.isSensitive == true)
        #expect(try await target.playlistEntries(p.id).count == 3)
    }

    // MARK: Search

    @Test func searchIgnoresHowHangulIsComposed() async throws {
        let store = try await makeStore()
        // File names from a Mac arrive decomposed; keyboards type composed text.
        try await store.recordWatch(video("1", "부산 항구".decomposedStringWithCanonicalMapping))
        #expect(try await store.history(HistoryQuery(search: "항구")).count == 1)
    }

    // MARK: Downloads

    @Test func twoDownloadsCannotShareAFile() async throws {
        let store = try await makeStore()
        try await store.addDownload(video("1"), option: openOption, fileName: "1.mp4")
        await #expect(throws: LibraryError.invalidValue("file name 1.mp4 is in use")) {
            try await store.addDownload(video("2"), option: openOption, fileName: "1.mp4")
        }
        // The backup's record would otherwise, when removed, delete this device's file.
        let other = try await makeStore()
        try await other.addDownload(video("1"), option: openOption, fileName: "1.mp4")
        try await other.addDownload(video("2"), option: openOption, fileName: "2.mp4")
        try await store.restore(try await other.snapshot(), mode: .merge)
        #expect(try await Set(store.downloads().map(\.fileName)) == ["1.mp4", "2.mp4"])
        #expect(try await store.downloads().count == 2)
    }

    // MARK: Backups

    @Test(arguments: [RestoreMode.merge, .replace])
    func groupsThatShareANameStayApart(mode: RestoreMode) async throws {
        let source = try await makeStore(subscribed: [tidepool, orbit])
        for c in [tidepool, orbit] {
            let g = try await source.createGroup(name: "Sea", symbol: "drop")
            try await source.addToGroup(g.id, channels: [c.ref])
        }
        let target = try await makeStore()
        try await target.restore(try await source.snapshot(), mode: mode)
        #expect(try await target.groups() == source.groups())
    }

    @Test func aSnapshotHoldsOnlyItemsThatAreInUse() async throws {
        let store = try await makeStore()
        try await store.recordWatch(video("1"))
        try await store.saveQueue(SavedQueue(items: [video("1"), video("2")]))
        try await store.save([video("looked at")])
        try await store.saveQueue(SavedQueue())
        #expect(try await store.snapshot().media.map(\.ref.id) == ["1"])
    }

    @Test func restoredProgressUsesTheItemsDuration() async throws {
        let store = try await makeStore()
        var s = LibrarySnapshot(createdAt: day(1))
        s.media = [video("1", duration: 600)]
        s.playlists = [.init(name: "P", createdAt: day(1), entries: [.init(media: video("1").ref, addedAt: day(1))])]
        s.positions = [.init(media: video("1").ref, progress: WatchProgress(position: 590, duration: nil))]
        try await store.restore(s, mode: .merge)
        #expect(try await store.position(for: video("1").ref)?.isWatched == true)
        #expect(try await store.removeWatched(from: s.playlists[0].id) == 1)
    }

    @Test(arguments: [
        ChannelSubscription(channel: orbit, dateAdded: day(1), trimStart: -1),
        ChannelSubscription(channel: orbit, dateAdded: day(1), trimEnd: .infinity),
        ChannelSubscription(channel: orbit, dateAdded: day(1), playbackSpeed: 0),
    ])
    func aBackupCannotBringSettingsTheAppWouldRefuse(subscription: ChannelSubscription) async throws {
        let store = try await makeStore()
        var s = LibrarySnapshot(createdAt: day(1))
        s.subscriptions = [subscription]
        await #expect(throws: LibraryError.self) { try await store.restore(s, mode: .merge) }
    }

    @Test func oddValuesInABackupAreCorrected() async throws {
        let store = try await makeStore()
        var s = LibrarySnapshot(createdAt: day(1))
        s.media = [video("1")]
        s.history = [.init(media: video("1").ref, lastPlayed: day(1), playCount: -4)]
        s.positions = [.init(media: video("1").ref, progress: WatchProgress(position: -20, duration: 600))]
        s.searches = [.init(text: "  ", lastUsed: day(1)), .init(text: " ropes ", lastUsed: day(1))]
        try await store.restore(s, mode: .merge)
        #expect(try await store.history().map(\.playCount) == [1])
        #expect(try await store.position(for: video("1").ref)?.position == 0)
        #expect(try await store.searchSuggestions(prefix: "") == ["ropes"])
    }
}
