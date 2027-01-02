import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct ChangeTests {
    @Test func everyListenerHearsCommittedChanges() async throws {
        let store = try await makeStore()
        var a = store.changes.makeAsyncIterator(), b = store.changes.makeAsyncIterator()
        try await store.subscribe(to: tidepool)
        await #expect(throws: LibraryError.self) { try await store.renamePlaylist(UUID(), to: "x") }
        try await store.saveFeed([video("1")], for: tidepool.ref)
        try await store.saveFeed([video("1")], for: tidepool.ref)
        try await store.createPlaylist(name: "P")
        try await store.recordWatch(video("1"))
        try await store.savePosition(1, duration: 10, for: video("1").ref)
        let d = try await store.addDownload(video("1"), option: openOption, fileName: "1.mp4")
        try await store.setDownloadProgress(received: 1, byteSize: nil, for: d.id)
        try await store.block(orbit)
        let expected: [LibraryChange] = [.subscriptions, .feed, .playlists, .history, .positions, .downloads, .filters]
        for change in expected { #expect(await a.next() == change) }
        for change in expected { #expect(await b.next() == change) }
    }

    @Test func streamsEndWithTheStore() async throws {
        var store: LibraryStore? = try await makeStore()
        let stream = try #require(store?.changes)
        store = nil
        var count = 0
        for await _ in stream { count += 1 }
        #expect(count == 0)
    }

    @Test func restoreAnnouncesEverything() async throws {
        let store = try await makeStore()
        var it = store.changes.makeAsyncIterator()
        try await store.restore(LibrarySnapshot(createdAt: day(0)), mode: .merge)
        var heard: Set<LibraryChange> = []
        for _ in LibraryChange.allCases { if let c = await it.next() { heard.insert(c) } }
        #expect(heard == Set(LibraryChange.allCases))
    }
}
