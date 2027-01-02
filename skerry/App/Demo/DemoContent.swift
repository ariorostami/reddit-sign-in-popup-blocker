#if DEBUG
import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore

/// Invented channels, items and people. Any likeness to real ones is chance.
@MainActor
enum DemoContent {
    nonisolated static let hosts: Set<String> = ["video.skerry.example", "harbour.example"]
    nonisolated static let clip = Bundle.main.url(forResource: "demo-clip", withExtension: "mp4") ?? URL(filePath: "/dev/null")
    nonisolated static let groupID = UUID(uuidString: "5A1C0000-0000-4000-8000-000000000001")!
    nonisolated static let playlistID = UUID(uuidString: "5A1C0000-0000-4000-8000-000000000002")!

    nonisolated static func art(_ seed: String, square: Bool = false) -> URL? { URL(string: "\(DemoArt.scheme)://\(seed)\(square ? "?square" : "")") }
    nonisolated private static func channel(_ source: SourceID, _ host: String = "", _ id: String, _ name: String) -> ChannelSummary {
        ChannelSummary(ref: ChannelRef(source, host: host, id: id), name: name, avatarURL: art(id.filter(\.isLetter), square: true))
    }
    nonisolated private static func ago(_ hours: Double) -> Date { Date(timeIntervalSinceNow: -hours * 3600) }

    nonisolated static let film = channel(.peertube, "video.skerry.example", "harbour_light", "Harbour Light Films")
    nonisolated static let workshop = channel(.peertube, "harbour.example", "slow_workshop", "The Slow Workshop")
    nonisolated static let congress = channel(.ccc, "", "driftconf", "Driftconf 26")
    nonisolated static let radio = channel(.podcast, "", "https://tidepool.example/feed.xml", "Tidepool Radio")
    nonisolated static let letters = channel(.podcast, "", "https://letters.example/feed.xml", "Letters from the Ferry")
    nonisolated static let archive = channel(.archive, "", "creator:Northern Reels", "Northern Reels")
    nonisolated static let tube = channel(.youtube, "", "UCskerrydemochannel00001", "Saltmarsh Science")
    nonisolated static let channels = [film, workshop, congress, radio, letters, archive, tube]

    nonisolated private static func item(_ channel: ChannelSummary, _ id: String, _ title: String, hours: Double, length: Double?, views: Int? = nil,
                                         kind: MediaKind = .video, summary: String? = nil) -> MediaItem {
        let source = channel.ref.source
        let ref = source == .podcast ? MediaRef.podcast(feed: channel.ref.id, guid: id) : MediaRef(source, host: channel.ref.host, id: id)
        let web = source == .youtube ? "https://www.youtube.com/watch?v=\(id)" : "https://skerry.example/\(id)"
        return MediaItem(ref: ref, title: title, channel: channel, thumbnailURL: art(id, square: kind == .audio), webURL: URL(string: web), duration: length,
                         publishedAt: ago(hours), viewCount: views, kind: kind, summary: summary)
    }

    nonisolated static let feature = item(film, "forty-seconds", "Forty seconds of sea", hours: 3, length: 40, views: 18_240,
                                          summary: "One island, one sun and a tide that never quite arrives.")
    nonisolated static let videos: [MediaItem] = [
        feature,
        item(workshop, "oak-boat", "Steaming oak for a boat nobody asked for", hours: 9, length: 1_284, views: 4_310, summary: "Six ribs, four breaks and a lot of tea."),
        item(film, "lighthouse-night", "The last night shift at a lighthouse", hours: 27, length: 2_652, views: 51_800, summary: "A keeper hands over to a machine."),
        item(congress, "tide-tables", "Tide tables as a distributed system", hours: 50, length: 3_015, views: 2_104, summary: "What 400 years of printed predictions teach about clocks."),
        item(workshop, "knife-handle", "A knife handle from driftwood", hours: 74, length: 912, views: 9_020),
        item(film, "fog-live", "Fog over the sound", hours: 0.5, length: nil, views: 312, kind: .live),
        item(archive, "harbour-1931", "Harbour traffic, 1931", hours: 400, length: 604, views: 870, summary: "Silent film, transferred from 16 mm."),
        item(congress, "low-power", "A weather station that runs on waves", hours: 98, length: 2_410, views: 1_733),
        item(film, "ferry-bells", "How ferry bells are tuned", hours: 170, length: 756, views: 22_900),
    ]
    nonisolated static let episodes: [MediaItem] = [
        item(radio, "ep-41", "What limpets know about staying put", hours: 6, length: 2_180, kind: .audio, summary: "A biologist, a hammer and a very patient mollusc."),
        item(letters, "ep-12", "Crossing twelve: the man with the piano", hours: 30, length: 1_460, kind: .audio, summary: "It was not his piano."),
        item(radio, "ep-40", "Counting seals from the kitchen window", hours: 174, length: 1_975, kind: .audio),
        item(letters, "ep-11", "Crossing eleven: no wind at all", hours: 198, length: 1_322, kind: .audio),
    ]
    nonisolated static let youTubeVideos: [MediaItem] = [
        item(tube, "skerryDemo1", "Why salt marshes swallow whole fields", hours: 12, length: 734, views: 204_000,
             summary: "0:00 The field\n0:10 The first flood\n0:25 What grows back\n\nA short walk over new ground."),
        item(tube, "skerryDemo2", "Eels, explained as far as we can", hours: 60, length: 1_105, views: 98_400),
        item(tube, "skerryDemo3", "The mud that remembers", hours: 110, length: 48, views: 31_000, kind: .short),
    ]
    nonisolated static let all = videos + episodes + youTubeVideos

    nonisolated static let comments: [Comment] = [
        Comment(id: "c1", authorName: "marit_k", authorID: "a1", text: "0:12 is where I stopped pretending to work.", publishedAt: ago(2), likeCount: 48, replyCount: 2),
        Comment(id: "c2", authorName: "Oleander", authorID: "a2", text: "We had that same bell on the school boat. Thank you for recording it.", publishedAt: ago(5), likeCount: 21),
        Comment(id: "c3", authorName: "tidewatcher", authorID: "a3", text: "The light at 0:21 and again at 0:30, lovely. More about the lens: https://skerry.example/lens", publishedAt: ago(20), likeCount: 9),
        Comment(id: "c4", authorName: "Bo", authorID: "a4", text: "0:05 wait for it", publishedAt: ago(26), likeCount: 3),
    ]
    nonisolated static let replies: [Comment] = [
        Comment(id: "r1", authorName: "Harbour Light Films", authorID: "a9", text: "Our editor says the same.", publishedAt: ago(1.5), likeCount: 12),
        Comment(id: "r2", authorName: "Bo", authorID: "a4", text: "Same.", publishedAt: ago(1), likeCount: 1),
    ]

    nonisolated static func detail(of item: MediaItem) -> MediaDetail {
        let isAudio = item.kind == .audio
        let playback: Playback = item.ref.source == .youtube ? .youtubeEmbed(videoID: item.ref.id) : .streams(
            isAudio ? [StreamOption(url: clip, label: "Audio", isAudioOnly: true)] : [
                StreamOption(url: clip, label: "1080p", height: 1080), StreamOption(url: clip.appending(queryItems: [URLQueryItem(name: "q", value: "480")]), label: "480p", height: 480),
            ])
        var detail = MediaDetail(
            item: item,
            descriptionText: """
            \(item.summary ?? "Filmed over one autumn.")

            0:00 Before the sun
            0:12 The island
            0:28 Evening

            Recorded on the west side, with thanks to everyone who kept the kettle on. Notes and plans: https://skerry.example/notes
            """,
            playback: playback)
        detail.chapters = item.ref.source == .youtube ? [] : [Chapter(start: 0, title: "Before the sun"), Chapter(start: 12, title: "The island"), Chapter(start: 28, title: "Evening")]
        if item.ref.source == .peertube, let captions = URL(string: "https://video.skerry.example/captions.vtt") {
            detail.captions = [CaptionTrack(url: captions, languageCode: "en", label: "English")]
        }
        detail.tags = ["sea", "slow", "craft"]
        detail.likeCount = 1_204
        detail.hasComments = item.ref.source == .peertube || item.ref.source == .youtube
        if item.ref.source != .youtube {
            detail.licenseName = "CC BY 4.0"
            detail.licenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")
            detail.downloads = [
                DownloadOption(url: clip, label: isAudio ? "Audio" : "1080p video", fileExtension: "mp4", byteSize: 446_032, isAudioOnly: isAudio,
                               permission: item.ref.source == .podcast ? .feedEnclosure : .publisherEnabled),
            ]
        }
        detail.related = Array(all.filter { $0.ref != item.ref && $0.ref.source == item.ref.source }.prefix(6))
        return detail
    }

    /// A subscription list as NewPipe writes it: two channels, and one from a site Skerry doesn't have.
    nonisolated static let importFile = """
        {"app_version":"0.27.7","app_version_int":1003,"subscriptions":[
        {"service_id":0,"url":"https://www.youtube.com/channel/UCskerrydemochannel00002","name":"Kelp Forest Diaries"},
        {"service_id":3,"url":"https://harbour.example/video-channels/net_menders","name":"Net Menders"},
        {"service_id":1,"url":"https://soundcloud.com/demo","name":"Demo Sounds"}]}
        """

    // MARK: Library

    static func fill(_ app: AppModel) async throws {
        let store = app.store
        var s = LibrarySnapshot()
        s.media = all
        s.subscriptions = channels.enumerated().map { ChannelSubscription(channel: $1, dateAdded: ago(Double($0) * 300), notify: $0 == 0, latestUpload: ago(Double($0) * 9)) }
        s.subscriptions[3].trimStart = 12
        s.groups = [.init(id: groupID, name: "Sea", symbol: "sailboat", members: [film.ref, radio.ref, tube.ref]),
                    .init(name: "Making", symbol: "hammer", members: [workshop.ref, congress.ref])]
        s.feed = all.compactMap { item in item.channel.map { .init(channel: $0.ref, media: item.ref, firstSeen: item.publishedAt ?? .now) } }
        s.playlists = [
            .init(id: playlistID, name: "For the long crossing", createdAt: ago(700), entries: (videos[1...4] + episodes[0...1]).map { .init(media: $0.ref, addedAt: ago(90)) }),
            .init(name: "Boats", createdAt: ago(900), entries: [videos[1], videos[6]].map { .init(media: $0.ref, addedAt: ago(200)) }),
        ]
        s.history = [videos[2], episodes[1], youTubeVideos[1], videos[4], videos[8]].enumerated().map {
            .init(media: $1.ref, lastPlayed: ago(4 + Double($0) * 21), playCount: $0 == 1 ? 3 : 1)
        }
        s.searches = [.init(text: "tide", lastUsed: ago(1)), .init(text: "wooden boats", lastUsed: ago(30))]
        func progress(_ item: MediaItem, _ part: Double) -> LibrarySnapshot.Position {
            .init(media: item.ref, progress: WatchProgress(position: (item.duration ?? 0) * part, duration: item.duration, updatedAt: ago(4)))
        }
        s.positions = [progress(videos[2], 0.62), progress(episodes[1], 0.35), progress(youTubeVideos[1], 0.18), progress(videos[4], 1), progress(videos[8], 0.9)]
        s.blockedChannels = [BlockedChannel(channel: channel(.peertube, "harbour.example", "loud_drills", "Loud Drills Daily"), blockedAt: ago(50))]
        s.blockedAuthors = [BlockedAuthor(source: .peertube, authorID: "a99", name: "first_first", blockedAt: ago(60))]
        s.filterRules = [StoredFilterRule(pattern: "giveaway", isRegex: false, field: .title, scopes: [.search, .trending, .feed])]
        s.segments = [UserSegment(media: feature.ref, start: 30, end: 34, label: "The quiet part")]
        try await store.restore(s, mode: .replace)

        // One finished download with a real file, one paused and one that failed.
        let done = try await store.addDownload(videos[1], option: detail(of: videos[1]).downloads[0], fileName: "demo-finished.mp4", at: ago(20))
        try FileManager.default.copyItem(at: clip, to: app.downloads.folder.appending(path: "demo-finished.mp4"))
        try await store.setDownloadState(.finished, for: done.id)
        try await store.setDownloadProgress(received: 446_032, byteSize: 446_032, for: done.id)
        let failed = try await store.addDownload(episodes[2], option: detail(of: episodes[2]).downloads[0], fileName: "demo-failed.mp4", at: ago(40))
        try await store.setDownloadState(.failed("The server answered with an error (503)."), for: failed.id)
        let paused = try await store.addDownload(videos[3], option: detail(of: videos[3]).downloads[0], fileName: "demo-paused.mp4", at: ago(1))
        try await store.setDownloadState(.paused, for: paused.id)
        try await store.setDownloadProgress(received: 180_000, byteSize: 446_032, for: paused.id)

        let id = UUID()
        try FileManager.default.copyItem(at: clip, to: app.localFiles.folder.appending(path: "\(id.uuidString).mp4"))
        app.localFiles.seed([LocalFile(id: id, item: MediaItem(ref: MediaRef(.local, id: id.uuidString), title: "Summer at the boathouse", thumbnailURL: art("boathouse"), duration: 40),
                                       fileName: "\(id.uuidString).mp4", byteSize: 446_032, addedAt: ago(100))])
    }
}
#endif
