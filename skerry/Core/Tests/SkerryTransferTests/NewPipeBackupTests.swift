import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct NewPipeBackupTests {
    static let tide = ChannelRef(.youtube, id: "UCtidepool0123456789_-AB")
    static let harbour = ChannelRef(.peertube, host: "tube.example.org", id: "harbour_films")
    static let uuid = "23d6717f-0cce-4288-ac48-caf75dd47692"

    static let rows = """
    INSERT INTO subscriptions VALUES
     (3,0,'https://www.youtube.com/channel/UCtidepool0123456789_-AB','Tide Pool Diaries','https://img.example/tide.jpg',1200,'Shore life',0),
     (5,3,'https://tube.example.org/video-channels/harbour_films','Harbour Films',NULL,NULL,NULL,1),
     (8,4,'https://band.example','Band',NULL,NULL,NULL,0);
    INSERT INTO feed_group VALUES (1,'Second',0,1),(2,'First',1,0);
    INSERT INTO feed_group_subscription_join VALUES (1,3),(1,8),(2,5),(2,3);
    INSERT INTO streams(uid,service_id,url,title,stream_type,duration,uploader,uploader_url,thumbnail_url,view_count,textual_upload_date,upload_date,is_upload_date_approximation) VALUES
     (10,0,'https://www.youtube.com/watch?v=Ab3_xY-90zQ','Limpets at low tide','VIDEO_STREAM',612,'Tide Pool Diaries','https://www.youtube.com/channel/UCtidepool0123456789_-AB','https://img.example/limpet.jpg',345,'2 days ago',1790000000000,1),
     (11,3,'https://tube.example.org/videos/watch/23d6717f-0cce-4288-ac48-caf75dd47692','Fog horn repair','AUDIO_STREAM',90,'harbour','https://tube.example.org/accounts/harbour',NULL,-1,NULL,NULL,NULL),
     (12,0,'https://www.youtube.com/watch?v=LiveLiveLiv','Harbour camera','LIVE_STREAM',-1,'Tide Pool Diaries',NULL,NULL,NULL,NULL,NULL,NULL),
     (13,1,'https://soundcloud.com/x/y','A tune','AUDIO_STREAM',200,'x',NULL,NULL,NULL,NULL,NULL,NULL),
     (14,2,'https://media.ccc.de/v/demo2026-7-open_harbours','Open harbours','VIDEO_STREAM',1800,'Demo Congress','https://media.ccc.de/c/demo2026',NULL,10,NULL,NULL,NULL),
     (15,1,'https://soundcloud.com/only/in-feed','Never used','AUDIO_STREAM',200,'x',NULL,NULL,NULL,NULL,NULL,NULL);
    INSERT INTO stream_history VALUES (10,1790000100500,3),(11,1790000000000,1),(13,1790000000001,1),(99,1790000000002,1);
    INSERT INTO stream_state VALUES (10,61500),(11,0),(13,1000);
    INSERT INTO search_history(creation_date,service_id,search) VALUES (1000,0,'limpet'),(3000,0,'tide tables'),(2000,0,'limpet'),(2500,1,'  ');
    INSERT INTO playlist_stream_join VALUES (1,14,1),(1,10,0),(1,13,2),(2,12,0);
    INSERT INTO remote_playlists VALUES (1,0,'Saved mix','https://www.youtube.com/playlist?list=PLx',NULL,'x',0,12);
    """

    func check(_ library: ImportedLibrary) {
        #expect(library.subscriptions == [
            ChannelSummary(ref: Self.tide, name: "Tide Pool Diaries", avatarURL: URL(string: "https://img.example/tide.jpg")),
            ChannelSummary(ref: Self.harbour, name: "Harbour Films"),
        ])
        #expect(library.groups == [
            ImportedGroup(name: "First", members: [Self.tide, Self.harbour]),
            ImportedGroup(name: "Second", members: [Self.tide]),
        ])
        let limpets = MediaItem(ref: MediaRef(.youtube, id: "Ab3_xY-90zQ"), title: "Limpets at low tide",
                                channel: ChannelSummary(ref: Self.tide, name: "Tide Pool Diaries"), thumbnailURL: URL(string: "https://img.example/limpet.jpg"),
                                webURL: URL(string: "https://www.youtube.com/watch?v=Ab3_xY-90zQ"), duration: 612,
                                publishedAt: Date(timeIntervalSince1970: 1_790_000_000), viewCount: 345)
        let horn = MediaItem(ref: MediaRef(.peertube, host: "tube.example.org", id: Self.uuid), title: "Fog horn repair",
                             webURL: URL(string: "https://tube.example.org/videos/watch/\(Self.uuid)"), duration: 90, kind: .audio)
        #expect(library.playlists.map(\.name) == ["Later", "Cameras"])
        #expect(library.playlists.first?.items.map(\.ref.id) == ["Ab3_xY-90zQ", "demo2026-7-open_harbours"])
        #expect(library.playlists.first?.items.first == limpets)
        #expect(library.playlists.last?.items.first?.kind == .live)
        #expect(library.playlists.last?.items.first?.duration == nil)
        #expect(library.history == [
            ImportedHistoryEntry(item: horn, date: Date(timeIntervalSince1970: 1_790_000_000), count: 1),
            ImportedHistoryEntry(item: limpets, date: Date(timeIntervalSince1970: 1_790_000_100.5), count: 3),
        ])
        #expect(library.positions == [ImportedPosition(ref: limpets.ref, seconds: 61.5)])
        #expect(library.searches == ["tide tables", "limpet"])
        #expect(Set(library.skipped) == [
            Skipped(reason: "Bandcamp channels are not supported", count: 1),
            Skipped(reason: "SoundCloud items are not supported", count: 1),
            Skipped(reason: "Entries whose video is missing from the backup", count: 1),
            Skipped(reason: "Bookmarked online playlists can't be imported", count: 1),
        ])
    }

    @Test func newPipe9() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9 + Self.rows
            + "INSERT INTO playlists VALUES (1,'Later',0,-1,-1),(2,'Cameras',1,12,-1);")
        check(try NewPipeBackup.importDatabase(db))
    }

    @Test func pipePipe902InAZip() throws {
        let db = try TestDatabase.make(TestDatabase.pipePipe902 + Self.rows
            + "INSERT INTO playlists VALUES (1,'Later',NULL,0),(2,'Cameras','https://img.example/c.jpg',1);")
        let zip = try ZipWriter.archive([
            ZipFile(name: "preferences.json", data: Data("{}".utf8)), ZipFile(name: "newpipe.settings", data: Data([0xAC, 0xED])),
            ZipFile(name: "newpipe.db", data: db),
        ])
        check(try NewPipeBackup.importArchive(zip))
    }

    /// The apps keep their database in write-ahead mode, and that flag stays in the file they export.
    @Test func readsDatabaseLeftInWriteAheadMode() throws {
        let db = try TestDatabase.make("PRAGMA journal_mode=WAL;" + TestDatabase.newPipe9 + Self.rows
            + "INSERT INTO playlists VALUES (1,'Later',0,-1,-1),(2,'Cameras',1,12,-1);")
        #expect(db[18] == 2)
        check(try NewPipeBackup.importDatabase(db))
    }

    @Test func displayIndexDecidesPlaylistOrder() throws {
        let db = try TestDatabase.make(TestDatabase.pipePipe902 + "INSERT INTO playlists VALUES (1,'B',NULL,1),(2,'A',NULL,0);")
        #expect(try NewPipeBackup.importDatabase(db).playlists.map(\.name) == ["A", "B"])
    }

    @Test func namesPipePipePlugins() throws {
        let db = try TestDatabase.make(TestDatabase.pipePipe902 + """
        INSERT INTO plugin_services VALUES (1001,'org.example.reef','Reef Radio','https://repo.example');
        INSERT INTO subscriptions(service_id,url,name,notification_mode) VALUES (1001,'https://reef.example/1','One',0),(1002,'https://x.example/1','Two',0),(6,'https://www.nicovideo.jp/user/1','N',0);
        """)
        #expect(try NewPipeBackup.importDatabase(db).skipped == [
            Skipped(reason: "Reef Radio channels are not supported", count: 1),
            Skipped(reason: "Channels from service number 1002 are not supported", count: 1),
            Skipped(reason: "NicoNico channels are not supported", count: 1),
        ])
    }

    /// Databases from before feed groups, uploader URLs and playlist order existed.
    @Test func oldSchemaWithMissingTablesAndColumns() throws {
        let db = try TestDatabase.make("""
        CREATE TABLE subscriptions(uid INTEGER PRIMARY KEY, service_id INTEGER NOT NULL, url TEXT, name TEXT);
        CREATE TABLE streams(uid INTEGER PRIMARY KEY, service_id INTEGER NOT NULL, url TEXT, title TEXT, stream_type TEXT, duration INTEGER, uploader TEXT, thumbnail_url TEXT);
        CREATE TABLE stream_history(stream_id INTEGER NOT NULL, access_date INTEGER NOT NULL, repeat_count INTEGER NOT NULL);
        CREATE TABLE playlists(uid INTEGER PRIMARY KEY, name TEXT, thumbnail_url TEXT);
        CREATE TABLE playlist_stream_join(playlist_id INTEGER, stream_id INTEGER, join_index INTEGER);
        INSERT INTO subscriptions VALUES (1,0,'https://www.youtube.com/channel/UCtidepool0123456789_-AB','Tide');
        INSERT INTO streams VALUES (1,0,'https://www.youtube.com/watch?v=Ab3_xY-90zQ','Limpets','VIDEO_STREAM',5,'Tide',NULL),(2,0,NULL,'Broken',NULL,NULL,NULL,NULL);
        INSERT INTO stream_history VALUES (1,1000,0),(2,1000,1);
        INSERT INTO playlists VALUES (1,NULL,NULL);
        INSERT INTO playlist_stream_join VALUES (1,1,0),(1,2,1);
        """)
        let library = try NewPipeBackup.importDatabase(db)
        #expect(library.subscriptions.count == 1)
        #expect(library.history.map(\.count) == [1])
        #expect(library.playlists.map(\.name) == ["Untitled playlist"])
        #expect(library.playlists.first?.items.count == 1)
        #expect(library.skipped == [Skipped(reason: "YouTube items with an address that can't be read", count: 1)])
    }

    @Test func rejectsForeignAndDamagedDatabases() throws {
        #expect(throws: TransferError.notABackup) { try NewPipeBackup.importDatabase(try TestDatabase.make("CREATE TABLE recipes(a);")) }
        #expect(throws: TransferError.self) { try NewPipeBackup.importDatabase(Data("SQLite format 3\0nonsense".utf8)) }
        #expect(throws: TransferError.self) { try NewPipeBackup.importDatabase(Data("hello".utf8)) }
        #expect(throws: TransferError.notABackup) { try NewPipeBackup.importArchive(try ZipWriter.archive([ZipFile(name: "a.txt", data: Data())])) }
        // A view must not stand in for a table: its query could run forever.
        #expect(throws: TransferError.notABackup) {
            try NewPipeBackup.importDatabase(try TestDatabase.make("""
            CREATE VIEW subscriptions AS WITH RECURSIVE n(uid) AS (SELECT 1 UNION ALL SELECT uid+1 FROM n) SELECT uid, 0 AS service_id, '' AS url, '' AS name FROM n;
            """))
        }
    }

    /// A doctored file must not pass a view, whose query could run forever, off as a table.
    @Test(.timeLimit(.minutes(1))) func refusesViewDisguisedAsTable() throws {
        let db = try TestDatabase.make("""
        CREATE TABLE streams(uid INTEGER);
        CREATE VIEW subscriptions AS WITH RECURSIVE n(uid) AS (SELECT 1 UNION ALL SELECT uid+1 FROM n LIMIT 7) SELECT uid, 0 AS service_id, 'x' AS url, '' AS name FROM n;
        PRAGMA writable_schema=ON;
        UPDATE sqlite_master SET type='table' WHERE name='subscriptions';
        """)
        #expect(throws: TransferError.self) { try NewPipeBackup.importDatabase(db) }
    }

    @Test func countsHistoryWithoutDate() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9 + Self.rows + "DELETE FROM stream_history; INSERT INTO stream_history VALUES (10,0,1),(11,5000,9223372036854775807),(10,5000,9223372036854775807);")
        let library = try NewPipeBackup.importDatabase(db)
        #expect(library.skipped.contains(Skipped(reason: "History entries without a date", count: 1)))
        // Callers add counts up, so absurd ones from a damaged file must not overflow.
        #expect(library.history.count == 2)
        #expect(!library.history.reduce((0, false)) { sum, entry in let r = sum.0.addingReportingOverflow(entry.count); return (r.partialValue, sum.1 || r.overflow) }.1)
    }

    @Test func cleansUpAfterDamagedDatabase() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("reader-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = try TestDatabase.make(TestDatabase.newPipe9 + Self.rows)
        #expect(throws: TransferError.self) { try SQLiteReader(data: Data("SQLite format 3\0nonsense".utf8), folder: folder) }
        #expect(throws: TransferError.self) { try SQLiteReader(data: db.prefix(db.count / 2), folder: folder).select(["uid"], from: "streams") { _ in } }
        _ = try SQLiteReader(data: db, folder: folder)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func truncationAndNoiseNeverCrash() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9 + Self.rows)
        #expect(throws: TransferError.self) { try NewPipeBackup.importDatabase(db.prefix(db.count / 2)) }
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<150 {
            var noisy = db
            for _ in 0..<40 { noisy[Int.random(in: 100..<noisy.count, using: &generator)] = UInt8.random(in: 0...255, using: &generator) }
            do { _ = try NewPipeBackup.importDatabase(noisy) } catch { #expect(error is TransferError) }
        }
    }
}
