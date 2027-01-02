import Foundation
import SkerryModel

/// Keeps parsed feeds in memory and revalidates them with ETag and Last-Modified, so refreshing many shows stays cheap.
actor FeedCache {
    private struct Entry {
        var feed: PodcastFeed
        var validators: [String: String]
        var checkedAt: Date
        var usedAt: Date
    }

    private let http: any HTTPClient
    private let maxEpisodes: Int
    private var entries: [URL: Entry] = [:]

    init(http: any HTTPClient, maxEpisodes: Int = 20_000) {
        self.http = http; self.maxEpisodes = maxEpisodes
    }

    /// Returns the cached copy without a request when it was checked less than `maxAge` seconds ago.
    func feed(_ url: URL, maxAge: TimeInterval) async throws -> PodcastFeed {
        let known = entries[url]
        if let known, Date().timeIntervalSince(known.checkedAt) < maxAge {
            entries[url]?.usedAt = Date()
            return known.feed
        }
        var feed: PodcastFeed, validators: [String: String]
        do {
            let r = try await http.get(url, headers: known?.validators ?? [:])
            feed = try FeedParser.parse(r.data)
            validators = [:]
            validators["If-None-Match"] = r.headers["etag"]
            validators["If-Modified-Since"] = r.headers["last-modified"]
        } catch SourceError.http(304) {
            guard let known else { throw SourceError.http(304) }
            (feed, validators) = (known.feed, known.validators)
        }
        entries[url] = Entry(feed: feed, validators: validators, checkedAt: Date(), usedAt: Date())
        evict(keeping: url)
        return feed
    }

    private func evict(keeping url: URL) {
        var total = entries.values.reduce(0) { $0 + $1.feed.episodes.count }
        for (key, e) in entries.sorted(by: { $0.value.usedAt < $1.value.usedAt }) where total > maxEpisodes && key != url {
            entries[key] = nil
            total -= e.feed.episodes.count
        }
    }
}
