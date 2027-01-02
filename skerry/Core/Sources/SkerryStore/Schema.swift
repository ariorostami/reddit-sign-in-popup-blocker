import Foundation

enum Schema {
    static var version: Int { migrations.count }

    /// Runs the migrations the file has not had yet, all or nothing.
    static func migrate(_ db: Database) throws {
        let found = try db.first("PRAGMA user_version") { $0.int(0) } ?? 0
        guard found >= 0 else { throw LibraryError.cannotOpen("not a Skerry library") }
        guard found <= version else { throw LibraryError.newerDatabase(found: found, supported: version) }
        guard found < version else { return }
        try db.transaction {
            for sql in migrations[found...] { try db.execute(sql) }
            try db.execute("PRAGMA user_version = \(version)")
        }
    }

    /// `migrations[n]` takes a file from version n to n + 1. Released entries must never change.
    private static let migrations = [
        // Dates are seconds since 1970. `*_fold` columns hold text without case or accents, for searching and sorting.
        """
        CREATE TABLE media(
            id INTEGER PRIMARY KEY,
            key TEXT NOT NULL UNIQUE,
            title TEXT NOT NULL,
            title_fold TEXT NOT NULL,
            channel_key TEXT,
            channel_name TEXT,
            channel_fold TEXT,
            channel_avatar TEXT,
            thumbnail TEXT,
            web_url TEXT,
            duration REAL,
            published_at REAL,
            view_count INTEGER,
            kind TEXT NOT NULL,
            sensitive INTEGER NOT NULL,
            summary TEXT
        );

        CREATE TABLE subscription(
            channel_key TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            avatar TEXT,
            date_added REAL NOT NULL,
            notify INTEGER NOT NULL,
            trim_start REAL NOT NULL,
            trim_end REAL NOT NULL,
            speed REAL,
            latest_upload REAL,
            last_checked REAL,
            last_success REAL,
            failures INTEGER NOT NULL DEFAULT 0,
            next_check REAL
        ) WITHOUT ROWID;

        CREATE TABLE channel_group(
            id TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            symbol TEXT NOT NULL,
            sort_order INTEGER NOT NULL
        ) WITHOUT ROWID;
        CREATE TABLE group_member(
            group_id TEXT NOT NULL REFERENCES channel_group(id) ON DELETE CASCADE,
            channel_key TEXT NOT NULL REFERENCES subscription(channel_key) ON DELETE CASCADE,
            PRIMARY KEY(group_id, channel_key)
        ) WITHOUT ROWID;
        CREATE INDEX group_member_channel ON group_member(channel_key);

        CREATE TABLE feed_item(
            media_id INTEGER PRIMARY KEY REFERENCES media(id),
            sort_date REAL NOT NULL,
            first_seen REAL NOT NULL
        );
        CREATE INDEX feed_item_date ON feed_item(sort_date, media_id);
        -- An item can belong to several channels, such as Internet Archive collections.
        CREATE TABLE feed_source(
            channel_key TEXT NOT NULL REFERENCES subscription(channel_key) ON DELETE CASCADE,
            media_id INTEGER NOT NULL REFERENCES feed_item(media_id) ON DELETE CASCADE,
            PRIMARY KEY(channel_key, media_id)
        ) WITHOUT ROWID;
        CREATE INDEX feed_source_media ON feed_source(media_id);

        CREATE TABLE playlist(
            id TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            created_at REAL NOT NULL,
            sort_order INTEGER NOT NULL
        ) WITHOUT ROWID;
        CREATE TABLE playlist_entry(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            playlist_id TEXT NOT NULL REFERENCES playlist(id) ON DELETE CASCADE,
            media_id INTEGER NOT NULL REFERENCES media(id),
            sort_order INTEGER NOT NULL,
            added_at REAL NOT NULL
        );
        CREATE INDEX playlist_entry_order ON playlist_entry(playlist_id, sort_order);
        CREATE INDEX playlist_entry_media ON playlist_entry(media_id);

        CREATE TABLE history(
            media_id INTEGER PRIMARY KEY REFERENCES media(id),
            last_played REAL NOT NULL,
            play_count INTEGER NOT NULL
        );
        CREATE INDEX history_date ON history(last_played);
        CREATE TABLE search_history(
            fold TEXT PRIMARY KEY NOT NULL,
            text TEXT NOT NULL,
            last_used REAL NOT NULL
        ) WITHOUT ROWID;

        -- Keyed by reference, so that progress survives when the cached item goes.
        CREATE TABLE position(
            media_key TEXT PRIMARY KEY NOT NULL,
            position REAL NOT NULL,
            duration REAL,
            finished INTEGER NOT NULL,
            watched INTEGER NOT NULL,
            updated_at REAL NOT NULL
        ) WITHOUT ROWID;

        CREATE TABLE download(
            id TEXT PRIMARY KEY NOT NULL,
            media_id INTEGER NOT NULL REFERENCES media(id),
            option TEXT NOT NULL,
            file_name TEXT NOT NULL,
            byte_size INTEGER,
            received INTEGER NOT NULL,
            state TEXT NOT NULL,
            failure TEXT,
            created_at REAL NOT NULL
        ) WITHOUT ROWID;
        CREATE INDEX download_media ON download(media_id);

        CREATE TABLE blocked_channel(
            channel_key TEXT PRIMARY KEY NOT NULL,
            name TEXT NOT NULL,
            avatar TEXT,
            blocked_at REAL NOT NULL
        ) WITHOUT ROWID;
        CREATE TABLE blocked_author(
            source TEXT NOT NULL,
            author_id TEXT NOT NULL,
            name TEXT NOT NULL,
            blocked_at REAL NOT NULL,
            PRIMARY KEY(source, author_id)
        ) WITHOUT ROWID;
        CREATE TABLE filter_rule(
            rowid INTEGER PRIMARY KEY,
            id TEXT NOT NULL UNIQUE,
            pattern TEXT NOT NULL,
            is_regex INTEGER NOT NULL,
            field TEXT NOT NULL,
            scopes TEXT NOT NULL,
            enabled INTEGER NOT NULL
        );

        CREATE TABLE user_segment(
            id TEXT PRIMARY KEY NOT NULL,
            media_key TEXT NOT NULL,
            start REAL NOT NULL,
            end REAL NOT NULL,
            label TEXT NOT NULL
        ) WITHOUT ROWID;
        CREATE INDEX user_segment_media ON user_segment(media_key, start);

        CREATE TABLE queue_item(
            sort_order INTEGER PRIMARY KEY,
            media_id INTEGER NOT NULL REFERENCES media(id),
            is_current INTEGER NOT NULL
        );
        CREATE INDEX queue_item_media ON queue_item(media_id);
        """,
    ]
}
