import Foundation
import SkerryModel

/// Reads identities out of addresses in foreign files. Never guesses: nil means the address needs a source to resolve it, or is not one.
enum SourceLinks {
    // MARK: YouTube

    static func youTubeVideo(_ string: String) -> MediaRef? {
        guard let link = Link(string), link.isYouTube else { return nil }
        let id: String?
        if link.host == "youtu.be" {
            id = link.path.first
        } else if link.path.first == "watch" {
            id = link.query("v")
        } else if let kind = link.path.first, ["shorts", "live", "embed", "v"].contains(kind), link.path.count > 1 {
            id = link.path[1]
        } else {
            id = nil
        }
        guard let id, isYouTubeID(id, length: 11) else { return nil }
        return MediaRef(.youtube, id: id)
    }

    static func youTubeChannel(_ string: String) -> ChannelRef? {
        guard let link = Link(string), link.isYouTube else { return nil }
        if link.path.first == "channel", link.path.count > 1 { return youTubeChannel(id: link.path[1]) }
        guard link.path == ["feeds", "videos.xml"] else { return nil }
        if let id = link.query("channel_id") { return youTubeChannel(id: id) }
        // Every channel has upload playlists whose IDs are its own with another prefix.
        guard let list = link.query("playlist_id"), let prefix = ["UULF", "UUSH", "UULV", "UULP", "UU"].first(where: {
            list.hasPrefix($0) && list.count == $0.count + 22
        }) else { return nil }
        return youTubeChannel(id: "UC" + list.dropFirst(prefix.count))
    }

    static func youTubeChannel(id: String) -> ChannelRef? {
        id.hasPrefix("UC") && isYouTubeID(id, length: 24) ? ChannelRef(.youtube, id: id) : nil
    }

    static func isYouTube(_ string: String) -> Bool { Link(string)?.isYouTube == true }

    /// A channel address with a name instead of an ID. Finding the ID takes a request, so the app resolves it later.
    static func youTubeNamedChannel(_ string: String) -> URL? {
        guard let link = Link(string), link.isYouTube, let first = link.path.first else { return nil }
        if first.hasPrefix("@"), first.count > 1 { return URL(string: "https://www.youtube.com/" + first) }
        if ["user", "c"].contains(first), link.path.count > 1 { return URL(string: "https://www.youtube.com/\(first)/\(link.path[1])") }
        if link.path == ["feeds", "videos.xml"], let user = link.query("user") { return URL(string: "https://www.youtube.com/user/" + user) }
        return nil
    }

    private static func isYouTubeID(_ id: String, length: Int) -> Bool {
        id.utf8.count == length && id.utf8.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
                 UInt8(ascii: "_"), UInt8(ascii: "-"): true
            default: false
            }
        }
    }

    // MARK: PeerTube

    static func peerTubeVideo(_ string: String) -> MediaRef? {
        guard let link = Link(string) else { return nil }
        let id: String? = switch link.path.first {
        case "w" where link.path.count == 2: link.path[1]
        case "videos" where link.path.count == 3 && ["watch", "embed"].contains(link.path[1]): link.path[2]
        default: nil
        }
        guard let id, let uuid = UUID(uuidString: id)?.uuidString.lowercased() ?? longUUID(fromShort: id) else { return nil }
        return MediaRef(.peertube, host: link.host, id: uuid)
    }

    /// `name@host` names a channel of another site, which is then where the channel lives.
    static func peerTubeChannel(_ string: String) -> ChannelRef? {
        guard let link = Link(string), link.path.count > 1, ["c", "video-channels"].contains(link.path[0]) else { return nil }
        let parts = link.path[1].split(separator: "@", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2, parts.allSatisfy({ !$0.isEmpty }) else { return nil }
        if parts.count == 2, !parts[1].allSatisfy({ $0.isLetter || $0.isNumber || ".-:".contains($0) }) { return nil }
        return ChannelRef(.peertube, host: parts.count == 2 ? parts[1] : link.host, id: parts[0])
    }

    static func isPeerTubeAccount(_ string: String) -> Bool {
        guard let link = Link(string), link.path.count > 1 else { return false }
        return ["a", "accounts"].contains(link.path[0])
    }

    /// PeerTube's `/w/` addresses write the video's UUID in base 58. The API uses the UUID, so the two must become one identity.
    private static func longUUID(fromShort short: String) -> String? {
        guard short.utf8.count == 22 else { return nil }
        let alphabet = Array("123456789abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ".utf8)
        var bytes = [UInt8](repeating: 0, count: 16)
        for character in short.utf8 {
            guard var carry = alphabet.firstIndex(of: character) else { return nil }
            for i in bytes.indices.reversed() {
                carry += Int(bytes[i]) * 58
                bytes[i] = UInt8(truncatingIfNeeded: carry)
                carry >>= 8
            }
            guard carry == 0 else { return nil }
        }
        return bytes.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)).uuidString.lowercased() }
    }

    // MARK: media.ccc.de

    static func cccEvent(_ string: String) -> MediaRef? {
        cccID(string, page: "v", api: "events").map { MediaRef(.ccc, id: $0) }
    }

    static func cccConference(_ string: String) -> ChannelRef? {
        cccID(string, page: "c", api: "conferences").map { ChannelRef(.ccc, id: $0) }
    }

    private static func cccID(_ string: String, page: String, api: String) -> String? {
        guard let link = Link(string) else { return nil }
        if link.host == "media.ccc.de", link.path.count == 2, link.path[0] == page { return link.path[1] }
        if ["media.ccc.de", "api.media.ccc.de"].contains(link.host), link.path.count == 3, link.path[0] == "public", link.path[1] == api {
            return link.path[2]
        }
        return nil
    }
}

private struct Link {
    var host: String
    var path: [String]
    private var items: [URLQueryItem]

    init?(_ string: String) {
        guard let parts = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              ["http", "https"].contains(parts.scheme?.lowercased()), let host = parts.host, !host.isEmpty else { return nil }
        self.host = host.lowercased() + (parts.port.map { ":\($0)" } ?? "")
        path = parts.path.split(separator: "/").map(String.init)
        items = parts.queryItems ?? []
    }

    func query(_ name: String) -> String? { items.first { $0.name == name }?.value }

    var isYouTube: Bool {
        ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "youtube-nocookie.com", "www.youtube-nocookie.com"].contains(host)
    }
}
