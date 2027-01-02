import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct PlaylistTests {
    private func ids(_ store: LibraryStore, _ id: UUID, sort: PlaylistSort = .manual, ascending: Bool = true, search: String = "") async throws -> [String] {
        try await store.playlistEntries(id, sort: sort, ascending: ascending, search: search).map(\.item.ref.id)
    }

    @Test func createRenameReorderDelete() async throws {
        let store = try await makeStore()
        let a = try await store.createPlaylist(name: "Evening", at: day(1))
        let b = try await store.createPlaylist(name: "Cooking", at: day(2))
        let c = try await store.createPlaylist(name: "Trains", at: day(3))
        #expect(a == Playlist(id: a.id, name: "Evening", createdAt: day(1)))
        try await store.renamePlaylist(b.id, to: "Baking")
        try await store.reorderPlaylists([c.id, a.id])
        #expect(try await store.playlists().map(\.name) == ["Trains", "Evening", "Baking"])
        try await store.deletePlaylist(a.id)
        #expect(try await store.playlists().map(\.name) == ["Trains", "Baking"])
        #expect(try await store.playlist(a.id) == nil)
        await #expect(throws: LibraryError.notFound) { try await store.renamePlaylist(a.id, to: "x") }
        await #expect(throws: LibraryError.notFound) { try await store.addToPlaylist(a.id, items: [video("1")]) }
    }

    @Test func duplicatesAreAllowedAndReported() async throws {
        let store = try await makeStore()
        let p = try await store.createPlaylist(name: "P")
        #expect(try await store.addToPlaylist(p.id, items: [video("1"), video("2")]) == PlaylistAddResult(added: 2, duplicates: []))
        let again = try await store.addToPlaylist(p.id, items: [video("1"), video("3"), video("3")])
        #expect(again.added == 3 && again.duplicates.map(\.ref.id) == ["1", "3"])
        let skipped = try await store.addToPlaylist(p.id, items: [video("1"), video("4")], skippingDuplicates: true)
        #expect(skipped.added == 1 && skipped.duplicates.map(\.ref.id) == ["1"])
        #expect(try await ids(store, p.id) == ["1", "2", "1", "3", "3", "4"])
        #expect(try await store.playlistIDs(containing: video("1").ref) == [p.id])
        #expect(try await store.removeDuplicates(from: p.id) == 2)
        #expect(try await ids(store, p.id) == ["1", "2", "3", "4"])
    }

    @Test func moveAndRemoveEntries() async throws {
        let store = try await makeStore()
        let p = try await store.createPlaylist(name: "P")
        try await store.addToPlaylist(p.id, items: ["1", "2", "3", "4"].map { video($0) })
        let e = try await store.playlistEntries(p.id)
        try await store.movePlaylistEntry(e[0].id, to: 2)
        #expect(try await ids(store, p.id) == ["2", "3", "1", "4"])
        try await store.movePlaylistEntry(e[3].id, to: -5)
        #expect(try await ids(store, p.id) == ["4", "2", "3", "1"])
        try await store.movePlaylistEntry(e[3].id, to: 99)
        #expect(try await ids(store, p.id) == ["2", "3", "1", "4"])
        #expect(try await store.removePlaylistEntries([e[1].id, e[2].id]) == 2)
        try await store.addToPlaylist(p.id, items: [video("5")])
        #expect(try await ids(store, p.id) == ["1", "4", "5"])
        await #expect(throws: LibraryError.notFound) { try await store.movePlaylistEntry(e[1].id, to: 0) }
    }

    @Test func removeWatched() async throws {
        let store = try await makeStore()
        let p = try await store.createPlaylist(name: "P")
        try await store.addToPlaylist(p.id, items: [video("1"), video("2")])
        try await store.savePosition(0, duration: nil, finished: true, for: video("1").ref)
        #expect(try await store.playlistEntries(p.id).map { $0.progress?.isWatched } == [true, nil])
        #expect(try await store.removeWatched(from: p.id) == 1)
        #expect(try await ids(store, p.id) == ["2"])
    }

    @Test func merge() async throws {
        let store = try await makeStore()
        let a = try await store.createPlaylist(name: "A"), b = try await store.createPlaylist(name: "B")
        try await store.addToPlaylist(a.id, items: [video("1"), video("2")])
        try await store.addToPlaylist(b.id, items: [video("2"), video("3")])
        let r = try await store.mergePlaylist(b.id, into: a.id)
        #expect(r.added == 1 && r.duplicates.map(\.ref.id) == ["2"])
        #expect(try await ids(store, a.id) == ["1", "2", "3"])
        #expect(try await ids(store, b.id) == ["2", "3"])
        try await store.mergePlaylist(b.id, into: a.id, skippingDuplicates: false, deletingSource: true)
        #expect(try await ids(store, a.id) == ["1", "2", "3", "2", "3"])
        #expect(try await store.playlists().map(\.name) == ["A"])
        await #expect(throws: LibraryError.self) { try await store.mergePlaylist(a.id, into: a.id, deletingSource: true) }
        #expect(try await store.playlists().count == 1)
    }

    @Test func sortAndSearch() async throws {
        let store = try await makeStore()
        let p = try await store.createPlaylist(name: "P")
        try await store.addToPlaylist(p.id, items: [
            video("1", "beacon", duration: 50, published: day(3)),
            video("2", "Ärmel", in: kettle, duration: nil, published: day(1)),
            video("3", "Zinc 100%", in: orbit, duration: 20, published: nil),
        ])
        #expect(try await ids(store, p.id, ascending: false) == ["3", "2", "1"])
        #expect(try await ids(store, p.id, sort: .title) == ["2", "1", "3"])
        #expect(try await ids(store, p.id, sort: .title, ascending: false) == ["3", "1", "2"])
        #expect(try await ids(store, p.id, sort: .duration) == ["3", "1", "2"])
        #expect(try await ids(store, p.id, sort: .duration, ascending: false) == ["1", "3", "2"], "unknown stays last")
        #expect(try await ids(store, p.id, sort: .published) == ["2", "1", "3"])
        #expect(try await ids(store, p.id, sort: .channel) == ["2", "1", "3"])
        #expect(try await ids(store, p.id, search: "ARMEL") == ["2"])
        #expect(try await ids(store, p.id, search: "Eclair") == ["2"])
        #expect(try await ids(store, p.id, search: "0%") == ["3"])
        #expect(try await ids(store, p.id, search: "harbour beac") == ["1"], "every word, in either field")
        #expect(try await ids(store, p.id, search: "_") == [])
    }

    @Test func totals() async throws {
        let store = try await makeStore()
        let p = try await store.createPlaylist(name: "P")
        var first = video("1", duration: 100); first.thumbnailURL = URL(string: "https://img.example/1.jpg")
        try await store.addToPlaylist(p.id, items: [first, video("2", duration: 50), video("3", duration: nil)])
        let s = try #require(try await store.playlist(p.id))
        #expect(s.itemCount == 3 && s.totalDuration == 150 && s.unknownDurationCount == 1 && s.thumbnailURL == first.thumbnailURL)
        #expect(try await store.playlists() == [s])
    }
}
