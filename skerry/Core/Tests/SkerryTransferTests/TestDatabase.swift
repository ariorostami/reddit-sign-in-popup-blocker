import CSQLite
import Foundation
import Testing

/// Builds SQLite files with the table layouts NewPipe and PipePipe document.
struct TestDatabase {
    static let common = """
    CREATE TABLE subscriptions(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, service_id INTEGER NOT NULL, url TEXT, name TEXT, avatar_url TEXT, subscriber_count INTEGER, description TEXT, notification_mode INTEGER NOT NULL);
    CREATE UNIQUE INDEX index_subscriptions_service_id_url ON subscriptions(service_id, url);
    CREATE TABLE stream_history(stream_id INTEGER NOT NULL, access_date INTEGER NOT NULL, repeat_count INTEGER NOT NULL, PRIMARY KEY(stream_id, access_date));
    CREATE TABLE stream_state(stream_id INTEGER PRIMARY KEY NOT NULL, progress_time INTEGER NOT NULL);
    CREATE TABLE search_history(creation_date INTEGER, service_id INTEGER NOT NULL, search TEXT, id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL);
    CREATE TABLE playlist_stream_join(playlist_id INTEGER NOT NULL, stream_id INTEGER NOT NULL, join_index INTEGER NOT NULL, PRIMARY KEY(playlist_id, join_index));
    CREATE TABLE remote_playlists(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, service_id INTEGER NOT NULL, name TEXT, url TEXT, thumbnail_url TEXT, uploader TEXT, display_index INTEGER NOT NULL, stream_count INTEGER);
    CREATE TABLE feed(stream_id INTEGER NOT NULL, subscription_id INTEGER NOT NULL, PRIMARY KEY(stream_id, subscription_id));
    CREATE TABLE feed_group(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, name TEXT NOT NULL, icon_id INTEGER NOT NULL, sort_order INTEGER NOT NULL);
    CREATE TABLE feed_group_subscription_join(group_id INTEGER NOT NULL, subscription_id INTEGER NOT NULL, PRIMARY KEY(group_id, subscription_id));
    CREATE TABLE feed_last_updated(subscription_id INTEGER PRIMARY KEY NOT NULL, last_updated INTEGER);
    """
    static func streams(extra: String = "") -> String {
        """
        CREATE TABLE streams(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, service_id INTEGER NOT NULL, url TEXT NOT NULL, title TEXT NOT NULL, stream_type TEXT NOT NULL, duration INTEGER NOT NULL, uploader TEXT NOT NULL, uploader_url TEXT, thumbnail_url TEXT, view_count INTEGER, textual_upload_date TEXT, upload_date INTEGER, is_upload_date_approximation INTEGER\(extra));
        CREATE UNIQUE INDEX index_streams_service_id_url ON streams(service_id, url);
        """
    }
    static let newPipe9 = common + streams() + """
    CREATE TABLE playlists(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, name TEXT, is_thumbnail_permanent INTEGER NOT NULL, thumbnail_stream_id INTEGER NOT NULL, display_index INTEGER NOT NULL);
    PRAGMA user_version=9;
    """
    static let pipePipe902 = common + streams(extra: ", is_paid INTEGER NOT NULL DEFAULT 0") + """
    CREATE TABLE playlists(uid INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, name TEXT, thumbnail_url TEXT, display_index INTEGER NOT NULL);
    CREATE TABLE plugin_services(service_id INTEGER PRIMARY KEY NOT NULL, plugin_id TEXT NOT NULL, name TEXT NOT NULL, repository_url TEXT NOT NULL);
    PRAGMA user_version=902;
    """

    static func make(_ sql: String) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("fixture-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        try #require(sqlite3_open(url.path, &db) == SQLITE_OK)
        var message: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(db, sql, nil, nil, &message)
        let text = message.map { String(cString: $0) } ?? ""
        sqlite3_free(message)
        sqlite3_close(db)
        try #require(result == SQLITE_OK, "\(text)")
        return try Data(contentsOf: url)
    }
}
