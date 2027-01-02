import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct SubscriptionTests {
    @Test func addListRemove() async throws {
        let store = try await makeStore()
        #expect(try await store.subscribe(to: tidepool, at: day(0)))
        #expect(try await !store.subscribe(to: tidepool, at: day(5)), "already subscribed")
        let sub = try #require(try await store.subscription(for: tidepool.ref))
        #expect(sub == ChannelSubscription(channel: tidepool, dateAdded: day(0)))
        #expect(sub.notify == false && sub.trimStart == 0 && sub.trimEnd == 0 && sub.playbackSpeed == nil)
        #expect(try await store.unsubscribe(from: tidepool.ref))
        #expect(try await !store.unsubscribe(from: tidepool.ref))
        #expect(try await store.subscriptions().isEmpty)
    }

    @Test func bulkSubscribeCountsNewOnes() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        #expect(try await store.subscribe(to: [tidepool, kettle, orbit, kettle], at: day(1)) == 2)
    }

    @Test func settingsPersist() async throws {
        let store = try await makeStore(subscribed: [kettle])
        try await store.setNotify(true, for: kettle.ref)
        try await store.setTrim(start: 12, end: 30.5, for: kettle.ref)
        try await store.setPlaybackSpeed(1.4, for: kettle.ref)
        var sub = try #require(try await store.subscription(for: kettle.ref))
        #expect(sub.notify && sub.trimStart == 12 && sub.trimEnd == 30.5 && sub.playbackSpeed == 1.4)
        try await store.setPlaybackSpeed(nil, for: kettle.ref)
        sub = try #require(try await store.subscription(for: kettle.ref))
        #expect(sub.playbackSpeed == nil)
        await #expect(throws: LibraryError.notFound) { try await store.setNotify(true, for: orbit.ref) }
        await #expect(throws: LibraryError.self) { try await store.setTrim(start: -1, end: 0, for: kettle.ref) }
        await #expect(throws: LibraryError.self) { try await store.setPlaybackSpeed(0, for: kettle.ref) }
    }

    @Test func refreshedChannelKeepsAvatarWhenMissing() async throws {
        let store = try await makeStore(subscribed: [tidepool])
        try await store.updateChannel(ChannelSummary(ref: tidepool.ref, name: "Harbour Notes II"))
        #expect(try await store.subscription(for: tidepool.ref)?.channel
            == ChannelSummary(ref: tidepool.ref, name: "Harbour Notes II", avatarURL: tidepool.avatarURL))
        try await store.updateChannel(orbit)
        #expect(try await store.subscription(for: orbit.ref) == nil, "updating never subscribes")
    }

    @Test func sorts() async throws {
        let store = try await makeStore(subscribed: [tidepool, orbit, kettle])
        try await store.saveFeed([video("o", in: orbit, published: day(9))], for: orbit.ref)
        try await store.saveFeed([video("t", published: day(3))], for: tidepool.ref)
        func names(_ s: SubscriptionSort) async throws -> [String] { try await store.subscriptions(sort: s).map(\.channel.name) }
        #expect(try await names(.name) == [kettle.name, tidepool.name, orbit.name])
        #expect(try await names(.dateAdded) == [kettle.name, orbit.name, tidepool.name], "newest first")
        #expect(try await names(.latestUpload) == [orbit.name, tidepool.name, kettle.name], "never uploaded goes last")
        #expect(try await store.subscription(for: orbit.ref)?.latestUpload == day(9))
    }

    @Test func groups() async throws {
        let store = try await makeStore(subscribed: [tidepool, orbit, kettle])
        let sea = try await store.createGroup(name: "Sea", symbol: "sailboat")
        let space = try await store.createGroup(name: "Space", symbol: "moon.stars")
        try await store.setMembers([tidepool.ref, orbit.ref], of: sea.id)
        try await store.addToGroup(space.id, channels: [orbit.ref])
        try await store.addToGroup(space.id, channels: [orbit.ref])
        #expect(try await store.groups().map(\.name) == ["Sea", "Space"])
        #expect(try await store.groups().map(\.memberCount) == [2, 1])
        #expect(try await Set(store.subscriptions(in: .group(sea.id)).map(\.channel.ref)) == [tidepool.ref, orbit.ref])
        #expect(try await store.subscriptions(in: .ungrouped).map(\.channel.ref) == [kettle.ref])
        #expect(try await store.groupIDs(containing: orbit.ref) == [sea.id, space.id])

        try await store.reorderGroups([space.id])
        #expect(try await store.groups().map(\.name) == ["Space", "Sea"])
        try await store.updateGroup(sea.id, name: "Coast", symbol: "water.waves")
        #expect(try await store.groups().last?.symbol == "water.waves")
        try await store.removeFromGroup(sea.id, channels: [orbit.ref])
        #expect(try await store.groups().last?.memberCount == 1)
        try await store.unsubscribe(from: orbit.ref)
        #expect(try await store.groups().first?.memberCount == 0)
        try await store.deleteGroup(sea.id)
        #expect(try await store.subscriptions(in: .ungrouped).count == 2)
        await #expect(throws: LibraryError.notFound) { try await store.deleteGroup(sea.id) }
        await #expect(throws: LibraryError.notFound) { try await store.addToGroup(space.id, channels: [orbit.ref]) }
    }
}
