import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore
import SkerryTransfer
import Testing
@testable import Skerry

struct LibraryTransferTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func convertsAnotherAppsLibrary() throws {
        let channel = ChannelSummary(ref: ChannelRef(.ccc, id: "conf"), name: "Conf"), stranger = ChannelRef(.ccc, id: "other")
        let item = video("1"), day = now.addingTimeInterval(-86_400)
        let library = ImportedLibrary(
            subscriptions: [channel], groups: [.init(name: "Talks", members: [channel.ref, stranger]), .init(name: "Empty", members: [stranger])],
            playlists: [.init(name: "Mine", items: [item, item]), .init(name: "Nothing", items: [])],
            history: [.init(item: item, date: day, count: 2), .init(item: item, date: now, count: 3)],
            positions: [.init(ref: item.ref, seconds: 40)], searches: ["new", "old"])
        let snapshot = LibraryTransfer.snapshot(from: library, at: now)
        #expect(snapshot.subscriptions.map(\.channel) == [channel])
        #expect(snapshot.groups.map(\.members) == [[channel.ref]])
        #expect(snapshot.playlists.map(\.name) == ["Mine"])
        #expect(snapshot.playlists.first?.entries.count == 2)
        #expect(snapshot.history.map(\.playCount) == [5])
        #expect(snapshot.history.first?.lastPlayed == now)
        #expect(snapshot.positions.first?.progress.position == 40)
        #expect(snapshot.media == [item])
        let searches = snapshot.searches.sorted { $0.lastUsed > $1.lastUsed }
        #expect(searches.map(\.text) == ["new", "old"])
        // Importing the same file again must find the same lists.
        #expect(LibraryTransfer.snapshot(from: library, at: now).playlists.map(\.id) == snapshot.playlists.map(\.id))
    }

    @MainActor
    @Test func importingTwiceAddsNothingNew() async throws {
        let test = try TestApp(), item = video("1")
        let library = ImportedLibrary(playlists: [.init(name: "Mine", items: [item])])
        for _ in 0..<2 { try await test.app.store.restore(LibraryTransfer.snapshot(from: library, at: now), mode: .merge) }
        #expect(try await test.app.store.playlists().count == 1)
    }

    @MainActor
    @Test func backupsComeBack() async throws {
        let test = try TestApp()
        try await test.app.store.subscribe(to: ChannelSummary(ref: ChannelRef(.ccc, id: "conf"), name: "Conf"))
        let export = try await test.app.transfer.export(.backup)
        let other = try TestApp()
        let preview = try await other.app.transfer.read(export.url)
        _ = try await other.app.transfer.apply(preview, mode: .replace)
        #expect(try await other.app.store.subscriptions().map(\.channel.name) == ["Conf"])
    }

    @MainActor
    @Test func onlyReplacingTakesTheSettings() async throws {
        let test = try TestApp()
        test.app.settings.appearance = .black
        let export = try await test.app.transfer.export(.backup)
        let other = try TestApp()
        let preview = try await other.app.transfer.read(export.url)
        _ = try await other.app.transfer.apply(preview, mode: .merge)
        #expect(other.app.settings.appearance == .system)
        _ = try await other.app.transfer.apply(preview, mode: .replace)
        #expect(other.app.settings.appearance == .black)
    }
}

struct DownloadManagerTests {
    private func record(_ name: String, _ state: DownloadState) -> DownloadRecord {
        DownloadRecord(id: UUID(), item: video(name), option: option, fileName: name, state: state, createdAt: .now)
    }
    private var option: DownloadOption {
        DownloadOption(url: URL(string: "https://example.com/a.mp4")!, label: "720p", fileExtension: "mp4", byteSize: 10, permission: .publisherEnabled)
    }

    @Test func reconcilesRecordsWithFiles() {
        let done = record("done", .finished), gone = record("gone", .finished), running = record("running", .downloading),
            arrived = record("arrived", .downloading), cut = record("cut", .queued), paused = record("paused", .paused)
        let result = DownloadManager.reconcile([done, gone, running, arrived, cut, paused], active: [running.id], files: ["done", "arrived", "stray"])
        #expect(result == .init(finished: [arrived.id], interrupted: [cut.id], missing: [gone.id], orphans: ["stray"]))
    }

    @Test func refusesWhenTheDiskIsFull() {
        #expect(throws: DownloadProblem.self) { try DownloadManager.checkSpace(for: 1_000_000_000, free: 1_000) }
        #expect(throws: Never.self) { try DownloadManager.checkSpace(for: 1_000, free: 100_000_000_000) }
    }

    @MainActor
    @Test func followsATransfer() async throws {
        let test = try TestApp(), downloads = test.app.downloads
        try await downloads.add(video("1"), option: option)
        #expect(await eventually { downloads.records.count == 1 })
        #expect(test.transport.calls == ["start"])
        let id = try #require(downloads.records.first?.id)
        try await downloads.pause(id)
        #expect(await eventually { downloads.records.first?.state == .paused })
        try await downloads.remove(id)
        #expect(await eventually { downloads.records.isEmpty })
    }
}

struct LinkInboxTests {
    @Test func findsALinkInText() {
        #expect(LinkInbox.firstLink(in: "Look at this https://example.com/a?b=c now")?.absoluteString == "https://example.com/a?b=c")
        #expect(LinkInbox.firstLink(in: "nothing here") == nil)
    }
}
