import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct OpeningTests {
    @Test func keepsDataAcrossReopening() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("library.sqlite").path
        do {
            let store = try LibraryStore(path: path)
            try await store.subscribe(to: tidepool)
        }
        let again = try LibraryStore(path: path)
        #expect(try await again.subscriptions().map(\.channel) == [tidepool])
    }

    @Test func usesWALAndForeignKeys() async throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try Database(path: folder.appendingPathComponent("l.sqlite").path)
        #expect(try db.query("PRAGMA journal_mode") { $0.string(0) } == ["wal"])
        #expect(try db.query("PRAGMA foreign_keys") { $0.int(0) } == [1])
    }

    @Test func missingFolderThrowsTypedError() {
        #expect { try LibraryStore(path: "/nonexistent-folder/x/library.sqlite") } throws: {
            if case LibraryError.cannotOpen = $0 { true } else { false }
        }
    }

    @Test func fileThatIsNotADatabaseThrowsTypedError() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("library.sqlite")
        try Data(repeating: 0x41, count: 8_192).write(to: file)
        #expect { try LibraryStore(path: file.path) } throws: {
            if case LibraryError.cannotOpen = $0 { true } else { false }
        }
    }

    @Test func databaseFromANewerVersionIsRefused() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("library.sqlite").path
        try Database(path: path).execute("PRAGMA user_version = 999")
        #expect(throws: LibraryError.newerDatabase(found: 999, supported: Schema.version)) { try LibraryStore(path: path) }
    }

    @Test func failedTransactionRollsBack() throws {
        let db = try Database(path: ":memory:")
        try db.execute("CREATE TABLE t(x INTEGER NOT NULL)")
        #expect(throws: LibraryError.self) {
            try db.transaction {
                try db.run("INSERT INTO t VALUES (?)", 1)
                try db.run("INSERT INTO t VALUES (?)", nil)
            }
        }
        #expect(try db.query("SELECT count(*) FROM t") { $0.int(0) } == [0])
        // The connection and the cached statement are usable again.
        try db.transaction { try db.run("INSERT INTO t VALUES (?)", 2) }
        #expect(try db.query("SELECT x FROM t") { $0.int(0) } == [2])
    }

    @Test func bindingRoundTripsAwkwardText() throws {
        let db = try Database(path: ":memory:")
        for s in ["", "it's; DROP TABLE", "a\u{0}b", "日本語 👩‍👩‍👧", "line\nline"] {
            #expect(try db.query("SELECT ?", s) { $0.string(0) } == [s])
        }
        #expect(throws: LibraryError.self) { try db.run("SELECT ?, ?", 1) }
        #expect(throws: LibraryError.self) { try db.run("NOT SQL") }
    }
}

@Suite struct MediaCacheTests {
    @Test func roundTripsEveryField() async throws {
        let store = try await makeStore()
        let item = MediaItem(ref: .podcast(feed: "https://feeds.example/kettle.xml", guid: "a|b"), title: "Ep | 1", channel: kettle,
                             thumbnailURL: URL(string: "https://img.example/1.jpg"), webURL: URL(string: "https://example.org/1?a=b%20c"),
                             duration: 61.5, publishedAt: day(2), viewCount: 12, kind: .audio, isSensitive: true, summary: "Tea.")
        try await store.save([item])
        #expect(try await store.media(for: item.ref) == item)
        #expect(try await store.media(for: MediaRef(.archive, id: "nope")) == nil)
    }

    @Test func upsertKeepsRicherFields() async throws {
        let store = try await makeStore()
        var rich = video("1", "Old title", duration: 300)
        rich.viewCount = 9; rich.summary = "About"; rich.thumbnailURL = URL(string: "https://img.example/1.jpg"); rich.kind = .short
        try await store.save([rich])
        var poor = MediaItem(ref: rich.ref, title: "New title", channel: ChannelSummary(ref: tidepool.ref, name: "Harbour Notes 2"))
        poor.viewCount = 20
        try await store.save([poor])
        let merged = try #require(try await store.media(for: rich.ref))
        #expect(merged.title == "New title")
        #expect(merged.viewCount == 20)
        #expect(merged.duration == 300)
        #expect(merged.summary == "About")
        #expect(merged.thumbnailURL == rich.thumbnailURL)
        #expect(merged.publishedAt == day(1))
        #expect(merged.channel == ChannelSummary(ref: tidepool.ref, name: "Harbour Notes 2", avatarURL: tidepool.avatarURL))
        #expect(merged.kind == .short, "a feed that cannot tell shorts apart must not undo what we know")
        try await store.save([MediaItem(ref: rich.ref, title: "")])
        #expect(try await store.media(for: rich.ref) == merged)
    }

    @Test func liveStateMovesOnAndSensitivitySticks() async throws {
        let store = try await makeStore()
        try await store.save([video("1", kind: .upcoming, sensitive: true)])
        try await store.save([video("1", kind: .live)])
        #expect(try await store.media(for: video("1").ref)?.kind == .live)
        try await store.save([video("1")])
        #expect(try await store.media(for: video("1").ref)?.kind == .video)
        #expect(try await store.media(for: video("1").ref)?.isSensitive == true)
    }

    @Test func unusableReferenceIsReported() async throws {
        let store = try await makeStore()
        await #expect(throws: LibraryError.invalidReference("archive||")) {
            try await store.save([MediaItem(ref: MediaRef(.archive, id: ""), title: "x")])
        }
    }

    @Test func nonFiniteDurationIsUnknown() async throws {
        let store = try await makeStore()
        try await store.save([video("1", duration: .infinity), video("2", duration: .nan)])
        #expect(try await store.media(for: video("1").ref)?.duration == nil)
        #expect(try await store.media(for: video("2").ref)?.duration == nil)
    }
}
