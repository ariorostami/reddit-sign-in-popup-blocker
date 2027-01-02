import Foundation
import SkerryModel
import SkerrySources
import Testing

@Suite(.enabled(if: Live.isOn, "Set SKERRY_LIVE=1 to ask the real services"), .timeLimit(.minutes(5)))
struct OpenSourcesLiveTests {
    private func streams(_ detail: MediaDetail) throws -> [StreamOption] {
        guard case .streams(let streams) = detail.playback else { throw SourceError.badData("not a stream") }
        try need(!streams.isEmpty, "nothing to play")
        return streams
    }

    private func media(_ page: Page<SearchResult>) -> [MediaItem] { page.items.compactMap { if case .media(let item) = $0 { item } else { nil } } }

    // MARK: media.ccc.de

    @Test func ccc() async {
        let service = "media.ccc.de"
        let recent = await Live.check(service, "recent and popular") { client in
            let first = try await CCCSource(http: client).trending(page: nil)
            try Live.expectComplete(first.items)
            let second = try await CCCSource(http: client).trending(page: first.next)
            // Early in January this year has no talks yet, but the one before always has.
            let third = try await CCCSource(http: client).trending(page: second.next)
            try Live.expectComplete(third.items)
            return (first.items, "\(first.items.count) recent, \(second.items.count) popular this year, \(third.items.count) last year")
        }
        guard let recent else { return }
        let found = await Live.check(service, "search") { client in
            let page = try await CCCSource(http: client).search(SearchQuery(text: "linux"), page: nil)
            try Live.expectComplete(media(page))
            try need(page.next != nil, "no further page for a common word")
            return (media(page), "\(page.items.count) talks")
        }
        for (name, item) in [("recent talk", recent.first), ("older talk", found?.last)] {
            guard let item else { continue }
            let detail = await Live.check(service, name) { client in
                let detail = try await CCCSource(http: client).detail(item.ref)
                try need(client.failures.isEmpty, "a related talk failed")
                try need(detail.downloads.isEmpty, "a download without a recorded licence")
                return (detail, "\(try streams(detail).count) streams, \(detail.captions.count) captions, \(detail.related.count) related")
            }
            if let detail { await Live.check(service, "\(name), file") { ((), try await Live.expectSeekable(try streams(detail)[0], $0)) } }
        }
        await Live.check(service, "conference") { client in
            let ref = try need(recent.lazy.compactMap(\.channel).first, "no talk names its conference").ref
            let info = try await CCCSource(http: client).channel(ref)
            let talks = try await CCCSource(http: client).latest(ref)
            try Live.expectComplete(talks)
            return ((), "\(info.summary.name), \(talks.count) talks")
        }
    }

    // MARK: Podcasts

    @Test func podcastDirectory() async {
        await Live.check("Apple directory", "search") { client in
            let page = try await PodcastSource(http: client).search(SearchQuery(text: "science", scope: .channels), page: nil)
            let shows = page.items.compactMap { if case .channel(let show) = $0 { show } else { nil } }
            try need(shows.count > 10, "only \(shows.count) shows for a common word")
            for show in shows {
                try need(!show.summary.name.isEmpty && URL(string: show.summary.ref.id)?.host() != nil, "no feed address: \(show.id)")
            }
            try need(shows.contains { $0.webURL?.host() == "podcasts.apple.com" }, "no store links")
            return ((), "\(shows.count) shows")
        }
    }

    /// One ordinary feed, and one that uses the newer podcast tags for chapters and transcripts.
    @Test(arguments: ["https://feeds.npr.org/510289/podcast.xml", "https://feeds.podcastindex.org/pc20.xml"])
    func podcastFeed(_ address: String) async {
        let service = URL(string: address)?.host() ?? address
        let ref = ChannelRef(.podcast, id: address)
        let detail = await Live.check(service, "feed") { client in
            let source = PodcastSource(http: client)
            let page = try await source.channelItems(ref, page: nil)
            try need(!page.items.isEmpty, "no episodes")
            try need(page.items.allSatisfy { !$0.title.isEmpty && $0.publishedAt != nil }, "an episode lacks its title or date")
            try need(page.items.contains { $0.duration != nil }, "no episode has a length")
            let show = try await source.channel(ref)
            try need(!show.summary.name.isEmpty && show.summary.avatarURL != nil && show.descriptionText != nil, "the show lacks its name, artwork or description")
            let detail = try await source.detail(page.items[0].ref)
            try need(client.failures.isEmpty, "the chapters failed")
            try need(detail.downloads.first?.permission == .feedEnclosure, "the episode can't be saved")
            return (detail, "“\(show.summary.name)”, \(page.items.count) episodes, newest has \(detail.chapters.count) chapters and \(detail.captions.count) transcripts")
        }
        if let detail { await Live.check(service, "episode file") { ((), try await Live.expectSeekable(try streams(detail)[0], $0)) } }
    }

    // MARK: Internet Archive

    @Test func archive() async {
        let service = "Internet Archive"
        await Live.check(service, "popular this week") { client in
            let page = try await ArchiveSource(http: client).trending(page: nil)
            // Few uploads state a length in the search index.
            try Live.expectComplete(page.items, needsLength: false)
            try need(page.next != nil, "no further page")
            return ((), "\(page.items.count) items")
        }
        let found = await Live.check(service, "search") { client in
            let page = try await ArchiveSource(http: client).search(SearchQuery(text: "big buck bunny", sort: .mostViewed), page: nil)
            try Live.expectComplete(media(page), needsLength: false)
            return (media(page), "\(page.items.count) items")
        }
        await Live.check(service, "item from search") { client in
            let item = try need(found?.first, "the search found nothing")
            let detail = try await ArchiveSource(http: client).detail(item.ref)
            try need(client.failures.isEmpty, "the related items failed")
            return ((), "\(item.ref.id): \(try streams(detail).count) files, \(detail.licenseName ?? "no open licence"), \(detail.downloads.count) downloads")
        }
        // An old public-domain film, so its licence must be recognised.
        let film = await Live.check(service, "known film") { client in
            let detail = try await ArchiveSource(http: client).detail(MediaRef(.archive, id: "AboutBan1935"))
            try need(detail.item.title == "About Bananas" && detail.item.kind == .video && detail.item.duration != nil, "its title, kind or length changed")
            try need(detail.licenseName != nil && !detail.downloads.isEmpty, "its open licence was not recognised")
            return (detail, "\(detail.licenseName ?? "")")
        }
        if let film { await Live.check(service, "film file") { ((), try await Live.expectSeekable(try streams(film)[0], $0)) } }
    }
}
