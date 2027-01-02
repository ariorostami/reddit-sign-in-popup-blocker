import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct HistoryTests {
    private func ids(_ store: LibraryStore, _ q: HistoryQuery) async throws -> [String] { try await store.history(q).map(\.item.ref.id) }

    @Test func oneRowPerItem() async throws {
        let store = try await makeStore()
        try await store.recordWatch(video("1"), at: day(1))
        try await store.recordWatch(video("2"), at: day(2))
        try await store.recordWatch(video("1"), at: day(3))
        let all = try await store.history()
        #expect(all.map(\.item.ref.id) == ["1", "2"])
        #expect(all[0].lastPlayed == day(3) && all[0].playCount == 2 && all[1].playCount == 1)
    }

    @Test func searchSortRangeAndPaging() async throws {
        let store = try await makeStore()
        for (i, t) in ["Cedar", "alder", "Birch"].enumerated() { try await store.recordWatch(video("\(i)", t), at: day(Double(i))) }
        try await store.recordWatch(video("0", "Cedar"), at: day(0))
        #expect(try await ids(store, HistoryQuery(sort: .title, ascending: true)) == ["1", "2", "0"])
        #expect(try await ids(store, HistoryQuery(sort: .playCount)) == ["0", "2", "1"])
        #expect(try await ids(store, HistoryQuery(search: "ald")) == ["1"])
        #expect(try await ids(store, HistoryQuery(from: day(1), to: day(2))) == ["1"], "the end is exclusive")
        #expect(try await ids(store, HistoryQuery(limit: 1, offset: 1)) == ["1"])
    }

    @Test func deleting() async throws {
        let store = try await makeStore()
        for i in 1...4 { try await store.recordWatch(video("\(i)"), at: day(Double(i))) }
        #expect(try await store.deleteHistory(for: video("4").ref))
        #expect(try await store.deleteHistory(olderThan: day(2)) == 1)
        #expect(try await ids(store, HistoryQuery()) == ["3", "2"])
        #expect(try await store.media(for: video("1").ref) == nil, "a deleted visit leaves no title behind")
        try await store.clearHistory()
        #expect(try await store.history().isEmpty)
    }

    @Test func searches() async throws {
        let store = try await makeStore()
        try await store.recordSearch("  Lighthouse ", at: day(1))
        try await store.recordSearch("light rail", at: day(2))
        try await store.recordSearch("boats", at: day(3))
        try await store.recordSearch("LIGHTHOUSE", at: day(4))
        try await store.recordSearch("   ", at: day(5))
        #expect(try await store.searchSuggestions(prefix: "") == ["LIGHTHOUSE", "boats", "light rail"])
        #expect(try await store.searchSuggestions(prefix: "Lig") == ["LIGHTHOUSE", "light rail"])
        #expect(try await store.searchSuggestions(prefix: "%") == [])
        #expect(try await store.searchSuggestions(prefix: "", limit: 1).count == 1)
        try await store.deleteSearch("lighthouse")
        #expect(try await store.searchSuggestions(prefix: "l") == ["light rail"])
        try await store.clearSearches()
        #expect(try await store.searchSuggestions(prefix: "") == [])
    }
}

@Suite struct PositionTests {
    @Test(arguments: [
        (949.0, 1000.0, false), (950, 1000, true),
        (1969, 2000, true), (3571, 3600, true), (3569, 3600, true), (3419, 3600, false),
        (91, 120, false), (114, 120, true), (91.5, 121, true), (90, 121, false), (0, 0, false),
    ] as [(Double, Double, Bool)])
    func watchedRule(position: Double, duration: Double, expected: Bool) {
        #expect(WatchProgress(position: position, duration: duration).isWatched == expected)
    }

    @Test func saveLoadClear() async throws {
        let store = try await makeStore()
        let a = video("1").ref, b = video("2").ref
        try await store.savePosition(42, duration: 600, for: a, at: day(1))
        #expect(try await store.position(for: a) == WatchProgress(position: 42, duration: 600, updatedAt: day(1)))
        try await store.savePosition(43, duration: nil, for: a, at: day(2))
        #expect(try await store.position(for: a)?.duration == 600, "a player that lost the duration keeps the known one")
        try await store.savePosition(5, duration: .nan, for: b)
        #expect(try await store.position(for: b)?.duration == nil)
        #expect(try await store.positions(for: [a, b, video("3").ref]).count == 2)
        await #expect(throws: LibraryError.self) { try await store.savePosition(.nan, duration: 1, for: a) }
        try await store.clearPosition(for: a)
        #expect(try await store.position(for: a) == nil)
        try await store.clearPositions()
        #expect(try await store.position(for: b) == nil)
    }

    @Test func finishedCountsAsWatchedAndUsesCachedDuration() async throws {
        let store = try await makeStore()
        try await store.save([video("1", duration: 600)])
        try await store.savePosition(590, duration: nil, for: video("1").ref)
        #expect(try await store.position(for: video("1").ref)?.isWatched == true)
        #expect(WatchProgress(position: 3, duration: nil, isFinished: true).isWatched)
        #expect(WatchProgress(position: 30, duration: 60).fraction == 0.5)
        #expect(WatchProgress(position: 30, duration: nil).fraction == nil)
    }
}
