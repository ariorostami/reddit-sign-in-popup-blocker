import Foundation
import SkerryModel
import SkerrySources
import Testing

/// Every server on the reviewed list, so that a dead or changed one shows up before a release.
@Suite(.enabled(if: Live.isOn, "Set SKERRY_LIVE=1 to ask the real services"), .timeLimit(.minutes(5)))
struct PeerTubeLiveTests {
    static let hosts = PeerTubeInstances.all.map(\.host)

    private func source(_ host: String, _ client: LiveClient) -> PeerTubeSource { PeerTubeSource(http: client, enabledHosts: { [host] }) }

    @Test(arguments: hosts) func isNotAnAdultServer(_ host: String) async {
        struct Config: Decodable {
            struct Instance: Decodable { var name: String; var shortDescription: String; var isNSFW: Bool; var defaultNSFWPolicy: String }
            var instance: Instance
            var serverVersion: String
        }
        await Live.check(host, "server config") { client in
            let url = try need(URL(string: "https://\(host)/api/v1/config"), "odd host")
            let config = try JSONDecoder().decode(Config.self, from: try await client.get(url).data)
            try need(!config.instance.isNSFW, "the server calls itself NSFW")
            return ((), "PeerTube \(config.serverVersion), sensitive videos: \(config.instance.defaultNSFWPolicy), “\(config.instance.name)”: \(config.instance.shortDescription)")
        }
    }

    @Test(arguments: hosts) func listsSearchesAndPlays(_ host: String) async {
        let items = await Live.check(host, "trending") { client in
            let page = try await source(host, client).trending(page: nil)
            try Live.expectComplete(page.items)
            for item in page.items {
                try need(item.ref.host == host && UUID(uuidString: item.ref.id) != nil, "odd reference: \(item.id)")
                try need(PeerTubeInstances.isReviewed(item.channel?.ref.host ?? ""), "a channel on another server: \(item.id)")
            }
            return (page.items, "\(page.items.count) videos\(page.next == nil ? "" : ", more to come")")
        }
        guard let items else { return }

        await Live.check(host, "search") { client in
            // A word from a title on that server must find something, whatever its language.
            let words = items.flatMap { $0.title.split { !$0.isLetter } }
            let word = String(try need(words.max { $0.count < $1.count }, "no words in the titles"))
            let found = try await source(host, client).search(SearchQuery(text: word), page: nil)
            let media = found.items.compactMap { if case .media(let item) = $0 { item } else { nil } }
            try Live.expectComplete(media)
            return ((), "\(media.count) videos for “\(word)”")
        }

        await Live.check(host, "comments") { client in
            // Not every video has any. A handful is enough to see one on a lively server; an empty answer must still decode.
            for item in items.prefix(8) {
                let comments = try await source(host, client).comments(item.ref, page: nil).items
                guard let first = comments.first(where: { $0.replyCount > 0 }) ?? comments.first else { continue }
                try need(!first.text.isEmpty && first.publishedAt != nil && first.authorID.contains("@"), "incomplete comment \(first.id)")
                guard first.replyCount > 0 else { return ((), "\(comments.count) comments") }
                let replies = try await source(host, client).replies(item.ref, commentID: first.id, page: nil).items
                return ((), "\(comments.count) comments, \(replies.count) replies to one")
            }
            return ((), "none on the first 8 videos")
        }

        let detail = await Live.check(host, "video") { client in
            let item = try need(items.first { $0.kind == .video } ?? items.first, "no videos")
            let detail = try await source(host, client).detail(item.ref)
            try need(client.failures.isEmpty, "captions, chapters or related videos failed")
            try need(detail.item.ref == item.ref && detail.likeCount != nil, "the answer is for another video or lacks its likes")
            guard case .streams(let streams) = detail.playback else { throw SourceError.badData("not a stream") }
            try need(!streams.isEmpty, "nothing to play")
            return (detail, "\(streams.count) streams, \(detail.captions.count) captions, \(detail.chapters.count) chapters, \(detail.related.count) related, \(detail.downloads.count) downloads")
        }
        guard let detail else { return }

        // HLS and plain files come from different places, so one of each.
        if case .streams(let streams) = detail.playback {
            for stream in [streams.first(where: \.isHLS), streams.first { !$0.isHLS }].compactMap({ $0 }) {
                await Live.check(host, stream.isHLS ? "stream" : "file") { ((), try await Live.expectSeekable(stream, $0)) }
            }
        }

        await Live.check(host, "channel") { client in
            let channel = try need(detail.item.channel, "no channel")
            let info = try await source(host, client).channel(channel.ref)
            try need(info.summary.ref == channel.ref && info.subscriberCount != nil, "the answer is for another channel or lacks its followers")
            try Live.expectComplete(try await source(host, client).latest(channel.ref))
            return ((), info.summary.name)
        }
    }
}
