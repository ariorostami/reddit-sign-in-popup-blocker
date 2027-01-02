import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite(.serialized) struct PerformanceTests {
    /// Generous, because CI machines are slow and other suites run alongside.
    private let bound = Duration.milliseconds(400)

    private func bigStore() async throws -> (LibraryStore, UUID) {
        let store = try await makeStore()
        let small = try await store.createGroup(name: "Small", symbol: "leaf")
        for c in 0..<100 {
            let channel = ChannelSummary(ref: ChannelRef(.peertube, host: "video.tidepool.example", id: "c\(c)"), name: "Channel \(c)")
            try await store.subscribe(to: channel)
            let items = (0..<200).map {
                video("\(c)-\($0)", in: channel, published: day(Double($0) + Double(c) / 100), kind: $0 % 5 == 0 ? .short : .video)
            }
            try await store.saveFeed(items, for: channel.ref)
            if c == 50 { try await store.addToGroup(small.id, channels: [channel.ref]) }
            for item in items.suffix(150) { try await store.savePosition(600, duration: 600, for: item.ref) }
        }
        return (store, small.id)
    }

    @Test func feedOverTwentyThousandItems() async throws {
        let (store, group) = try await bigStore()
        let clock = ContinuousClock()
        let queries: [(String, FeedQuery)] = [
            ("plain", FeedQuery(limit: 50)),
            ("everything hidden", FeedQuery(hideWatched: true, hideShorts: true, hideUpcoming: true, limit: 50)),
            ("small group", FeedQuery(filter: .group(group), hideWatched: true, limit: 50)),
            ("ungrouped", FeedQuery(filter: .ungrouped, limit: 50)),
            ("sparse: scans all", FeedQuery(filter: .group(group), hideWatched: true, hideShorts: true, limit: 5_000)),
        ]
        for (name, query) in queries {
            var page: FeedPage?
            let time = try await clock.measure { page = try await store.feed(query) }
            print("feed, \(name): \(page?.entries.count ?? 0) entries in \(time)")
            #expect(time < bound, "\(name)")
        }
        let time = try await clock.measure { _ = try await store.subscriptions(sort: .latestUpload) }
        print("subscriptions: \(time)")
        #expect(time < bound)
        for c in 0..<100 {
            for i in 0..<50 {
                try await store.savePosition(600, duration: 600, for: MediaRef(.peertube, host: "video.tidepool.example", id: "\(c)-\(i)"))
            }
        }
        var nothing: FeedPage?
        let allWatched = try await clock.measure { nothing = try await store.feed(FeedQuery(hideWatched: true)) }
        #expect(nothing?.entries.isEmpty == true)
        print("feed, every item watched: \(allWatched)")
        #expect(allWatched < bound)
        let cleanUp = try await clock.measure { try await store.clearHistory() }
        print("clearing history and its leftovers: \(cleanUp)")
        #expect(cleanUp < bound)
        let json = try await clock.measure { _ = try await store.snapshot().jsonData() }
        print("snapshot to JSON: \(json)")
    }
}
