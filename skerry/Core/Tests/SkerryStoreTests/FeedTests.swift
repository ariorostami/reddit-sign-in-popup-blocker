import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct FeedTests {
    private func titles(_ store: LibraryStore, _ q: FeedQuery) async throws -> [String] { try await store.feed(q).entries.map(\.item.title) }

    @Test func firstCheckYieldsNothingNewThenOnlyNewItems() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        #expect(try await store.saveFeed([video("1", published: day(1)), video("2", published: day(2))], for: tidepool.ref, at: day(3)) == [])
        let fresh = video("3", published: day(4))
        #expect(try await store.saveFeed([fresh, video("2", published: day(2))], for: tidepool.ref, at: day(5)) == [fresh])
        #expect(try await store.saveFeed([fresh], for: tidepool.ref, at: day(6)) == [])
        #expect(try await titles(store, FeedQuery()) == ["Video 3", "Video 2", "Video 1"])
    }

    @Test func emptyFirstCheckCounts() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([], for: tidepool.ref, at: day(0))
        #expect(try await store.saveFeed([video("1")], for: tidepool.ref, at: day(1)).count == 1)
    }

    @Test func olderItemsSurfacingLaterAreNotNews() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([video("5", published: day(5)), video("6", published: day(6))], for: tidepool.ref, at: day(7))
        // The source dropped item 6, so its fixed-length feed now reaches further back.
        #expect(try await store.saveFeed([video("4", published: day(4)), video("5", published: day(5))], for: tidepool.ref, at: day(8)) == [])
        #expect(try await titles(store, FeedQuery()).count == 3)
    }

    @Test func sensitiveItemsNeverAppear() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([], for: tidepool.ref)
        #expect(try await store.saveFeed([video("1", sensitive: true)], for: tidepool.ref) == [])
        #expect(try await titles(store, FeedQuery()).isEmpty)
    }

    @Test func itemInTwoChannelsAppearsOnce() async throws {
        let a = ChannelSummary(ref: ChannelRef(.archive, id: "prelinger-ish"), name: "Films")
        let b = ChannelSummary(ref: ChannelRef(.archive, id: "shorts-ish"), name: "More films")
        let store = try await makeStore(subscribed: [a, b])
        let shared = video("reel", in: a)
        try await store.saveFeed([shared], for: a.ref)
        try await store.saveFeed([], for: b.ref)
        #expect(try await store.saveFeed([shared], for: b.ref) == [], "already seen through the other channel")
        #expect(try await titles(store, FeedQuery()).count == 1)
        try await store.unsubscribe(from: a.ref)
        #expect(try await titles(store, FeedQuery()).count == 1)
        try await store.unsubscribe(from: b.ref)
        #expect(try await titles(store, FeedQuery()).isEmpty)
        #expect(try await store.media(for: shared.ref) == nil, "nothing refers to it any more")
    }

    @Test func filters() async throws {
        let store = try await makeStore(subscribed: [tidepool, orbit])
        let g = try await store.createGroup(name: "Space", symbol: "moon")
        try await store.addToGroup(g.id, channels: [orbit.ref])
        try await store.saveFeed([video("a", published: day(1)), video("b", published: day(2), kind: .short)], for: tidepool.ref)
        try await store.saveFeed([video("c", in: orbit, published: day(3), kind: .upcoming), video("d", in: orbit, published: day(4))], for: orbit.ref)
        try await store.savePosition(590, duration: 600, for: video("d", in: orbit).ref)
        try await store.savePosition(60, duration: 600, for: video("a").ref)
        #expect(try await titles(store, FeedQuery()) == ["Video d", "Video c", "Video b", "Video a"])
        #expect(try await titles(store, FeedQuery(hideWatched: true)) == ["Video c", "Video b", "Video a"])
        #expect(try await titles(store, FeedQuery(hideShorts: true)) == ["Video d", "Video c", "Video a"])
        #expect(try await titles(store, FeedQuery(hideUpcoming: true)) == ["Video d", "Video b", "Video a"])
        #expect(try await titles(store, FeedQuery(filter: .group(g.id))) == ["Video d", "Video c"])
        #expect(try await titles(store, FeedQuery(filter: .ungrouped)) == ["Video b", "Video a"])
        #expect(try await titles(store, FeedQuery(filter: .group(g.id), hideWatched: true, hideShorts: true, hideUpcoming: true)).isEmpty)
        let last = try #require(try await store.feed(FeedQuery()).entries.last)
        #expect(last.progress?.position == 60 && last.progress?.isWatched == false)
    }

    @Test func pagesAreStableWhenNewItemsArrive() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        // Same date on purpose: the cursor must break ties.
        try await store.saveFeed((0..<25).map { video("\($0)", published: day(1)) }, for: tidepool.ref)
        var seen: [String] = [], cursor: FeedCursor?
        repeat {
            let page = try await store.feed(FeedQuery(limit: 10, after: cursor))
            seen += page.entries.map(\.id)
            cursor = page.next
            try await store.saveFeed([video("new\(seen.count)", published: day(2))], for: tidepool.ref)
        } while cursor != nil
        #expect(seen.count == 25 && Set(seen).count == 25)
    }

    @Test func undatedItemsUseFirstSeen() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.saveFeed([video("old", published: nil), video("dated", published: day(1))], for: tidepool.ref, at: day(2))
        try await store.saveFeed([video("new", published: nil), video("old", published: nil)], for: tidepool.ref, at: day(9))
        #expect(try await titles(store, FeedQuery()) == ["Video new", "Video old", "Video dated"])
        #expect(try await store.feed(FeedQuery()).entries[1].firstSeen == day(2))
    }

    @Test func checkStateAndDueOrder() async throws {
        let store = try await makeStore(subscribed: [tidepool, orbit, kettle])
        try await store.saveFeed([], for: tidepool.ref, at: day(2), nextCheckIn: 3_600)
        try await store.saveFeed([], for: orbit.ref, at: day(1), nextCheckIn: 3_600)
        func due(_ d: Date, limit: Int? = nil) async throws -> [ChannelRef] { try await store.dueChannels(at: d, limit: limit).map(\.channel.ref) }
        #expect(try await due(day(2)) == [kettle.ref, orbit.ref], "never checked first, then oldest")
        #expect(try await due(day(3)) == [kettle.ref, orbit.ref, tidepool.ref])
        #expect(try await due(day(3), limit: 1) == [kettle.ref])

        try await store.recordFeedFailure(for: orbit.ref, at: day(3))
        try await store.recordFeedFailure(for: orbit.ref, at: day(3).addingTimeInterval(60))
        var state = try #require(try await store.feedCheck(for: orbit.ref))
        #expect(state == FeedCheck(lastChecked: day(3).addingTimeInterval(60), lastSuccess: day(1), failures: 2,
                                   nextCheck: day(3).addingTimeInterval(60 + 3_600)))
        try await store.recordFeedFailure(for: orbit.ref, at: day(4), retryAfter: 7)
        state = try #require(try await store.feedCheck(for: orbit.ref))
        #expect(state.nextCheck == day(4).addingTimeInterval(7))
        try await store.saveFeed([], for: orbit.ref, at: day(6))
        state = try #require(try await store.feedCheck(for: orbit.ref))
        #expect(state.failures == 0 && state.lastSuccess == day(6))
    }

    @Test func savingForAnUnknownChannelIsReported() async throws {
        let store = try await makeStore()
        await #expect(throws: LibraryError.notFound) { try await store.saveFeed([video("1")], for: tidepool.ref) }
        #expect(try await store.media(for: video("1").ref) == nil)
    }
}
