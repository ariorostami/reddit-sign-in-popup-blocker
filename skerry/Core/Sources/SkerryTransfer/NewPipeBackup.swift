import Foundation
import SkerryModel

/// The full backup NewPipe and PipePipe write: a zip with `newpipe.db` inside. Their settings are not read.
public enum NewPipeBackup {
    public static func importArchive(_ data: Data) throws -> ImportedLibrary {
        let zip = try ZipReader(data: data)
        guard let entry = databaseEntry(in: zip) else { throw TransferError.notABackup }
        return try importDatabase(try zip.data(for: entry))
    }

    static func databaseEntry(in zip: ZipReader) -> ZipReader.Entry? {
        zip.entries.first { $0.name.split(separator: "/").last == "newpipe.db" }
    }

    /// Reads `newpipe.db` itself. The two apps reuse version numbers for different layouts,
    /// so this goes by the tables and columns that exist and never by the version.
    public static func importDatabase(_ data: Data) throws -> ImportedLibrary {
        let db = try SQLiteReader(data: data)
        guard db.has("subscriptions") || db.has("streams") else { throw TransferError.notABackup }

        var service = NewPipeService(), skips = SkipCounter(), library = ImportedLibrary(), links = UniqueList<URL>()
        try db.select(["service_id", "name"], from: "plugin_services") { row in
            if let id = row.int(0), let name = row.text(1) { service.pluginNames[id] = name }
        }

        // Subscriptions and groups
        var found = SubscriptionCollector(), channelsByID: [Int: ChannelRef] = [:]
        try db.select(["uid", "service_id", "url", "name", "avatar_url"], from: "subscriptions", orderBy: ["uid"]) { row in
            switch service.channel(service: row.int(1) ?? 0, url: row.text(2)) {
            case .found(let ref):
                found.add(ref, name: row.text(3), avatarURL: row.text(4).flatMap(webURL))
                if let uid = row.int(0) { channelsByID[uid] = ref }
            case .link(let url): links.append(url)
            case .skip(let reason): skips.add(reason)
            }
        }
        library.subscriptions = found.subscriptions

        var membersByGroup: [Int: [ChannelRef]] = [:]
        try db.select(["group_id", "subscription_id"], from: "feed_group_subscription_join", orderBy: ["group_id", "subscription_id"]) { row in
            // A member that is missing here was already counted as a skipped subscription.
            if let group = row.int(0), let member = row.int(1).flatMap({ channelsByID[$0] }) { membersByGroup[group, default: []].append(member) }
        }
        try db.select(["uid", "name"], from: "feed_group", orderBy: ["sort_order", "uid"]) { row in
            guard let uid = row.int(0) else { return }
            library.groups.append(ImportedGroup(name: row.text(1).nonBlank ?? "Untitled group", members: membersByGroup[uid] ?? []))
        }

        // Items. Most rows in `streams` are only cached feed entries, so unused ones are left alone.
        let uses = [("stream_history", "stream_id"), ("stream_state", "stream_id"), ("playlist_stream_join", "stream_id")]
            .filter { db.has($0.0) }.map { "SELECT \($0.1) FROM \($0.0)" }.joined(separator: " UNION ")
        var itemsByID: [Int: MediaItem] = [:], unusable: Set<Int> = []
        if !uses.isEmpty {
            let columns = ["uid", "service_id", "url", "title", "stream_type", "duration", "uploader", "uploader_url", "thumbnail_url", "view_count", "upload_date"]
            try db.select(columns, from: "streams", where: "uid IN (\(uses))", orderBy: ["uid"]) { row in
                guard let uid = row.int(0) else { return }
                switch service.item(service: row.int(1) ?? 0, url: row.text(2)) {
                case .found(let ref): itemsByID[uid] = item(ref, row: row, service: service)
                case .link(let url):
                    links.append(url)
                    unusable.insert(uid)
                case .skip(let reason):
                    skips.add(reason)
                    unusable.insert(uid)
                }
            }
        }
        func lookUp(_ uid: Int?) -> MediaItem? {
            guard let uid else { return nil }
            if let item = itemsByID[uid] { return item }
            if unusable.insert(uid).inserted { skips.add("Entries whose video is missing from the backup") }
            return nil
        }

        var itemsByPlaylist: [Int: [MediaItem]] = [:]
        try db.select(["playlist_id", "stream_id"], from: "playlist_stream_join", orderBy: ["playlist_id", "join_index"]) { row in
            if let playlist = row.int(0), let item = lookUp(row.int(1)) { itemsByPlaylist[playlist, default: []].append(item) }
        }
        try db.select(["uid", "name"], from: "playlists", orderBy: ["display_index", "uid"]) { row in
            guard let uid = row.int(0) else { return }
            library.playlists.append(ImportedPlaylist(name: row.text(1).nonBlank ?? "Untitled playlist", items: itemsByPlaylist[uid] ?? []))
        }
        try db.select(["stream_id", "access_date", "repeat_count"], from: "stream_history", orderBy: ["access_date", "stream_id"]) { row in
            guard let item = lookUp(row.int(0)) else { return }
            guard let date = row.int(1).flatMap(date) else { return skips.add("History entries without a date") }
            // Bounded, so that adding up the absurd counts of a damaged file can't overflow.
            library.history.append(ImportedHistoryEntry(item: item, date: date, count: min(max(1, row.int(2) ?? 1), 1_000_000)))
        }
        try db.select(["stream_id", "progress_time"], from: "stream_state", orderBy: ["stream_id"]) { row in
            guard let item = lookUp(row.int(0)), let milliseconds = row.int(1), milliseconds > 0 else { return }
            library.positions.append(ImportedPosition(ref: item.ref, seconds: Double(milliseconds) / 1000))
        }

        var seenSearches: Set<String> = []
        try db.select(["search", "creation_date"], from: "search_history", orderBy: ["creation_date DESC"]) { row in
            if let text = row.text(0).nonBlank, seenSearches.insert(text).inserted { library.searches.append(text) }
        }
        try db.select(["uid"], from: "remote_playlists") { _ in skips.add("Bookmarked online playlists can't be imported") }

        library.links = links.elements
        library.skipped = skips.skipped
        return library
    }

    /// Column order as selected above.
    private static func item(_ ref: MediaRef, row: SQLiteReader.Row, service: NewPipeService) -> MediaItem {
        var channel: ChannelSummary?
        if case .found(let owner) = service.channel(service: row.int(1) ?? 0, url: row.text(7)) {
            channel = ChannelSummary(ref: owner, name: row.text(6).nonBlank ?? owner.id)
        }
        let kind: MediaKind = switch row.text(4) {
        case "AUDIO_STREAM": .audio
        case "LIVE_STREAM", "AUDIO_LIVE_STREAM": .live
        default: .video
        }
        return MediaItem(ref: ref, title: row.text(3).nonBlank ?? "Untitled", channel: channel, thumbnailURL: row.text(8).flatMap(webURL),
                         webURL: row.text(2).flatMap(webURL), duration: row.int(5).flatMap { $0 > 0 ? Double($0) : nil },
                         publishedAt: row.int(10).flatMap(date), viewCount: row.int(9).flatMap { $0 >= 0 ? $0 : nil }, kind: kind)
    }

    private static func date(milliseconds: Int) -> Date? {
        milliseconds > 0 ? Date(timeIntervalSince1970: Double(milliseconds) / 1000) : nil
    }

    private static func webURL(_ string: String) -> URL? {
        guard let url = URL(string: string), ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }
}
