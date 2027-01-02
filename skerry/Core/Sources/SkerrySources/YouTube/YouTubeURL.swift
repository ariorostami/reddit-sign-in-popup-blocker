import Foundation

/// Reads and builds youtube.com links. Never touches the network.
public enum YouTubeURL {
    public enum LegacyKind: String, Hashable, Sendable {
        case user    // youtube.com/user/NAME
        case custom  // youtube.com/c/NAME
    }

    public enum Target: Hashable, Sendable {
        /// `playlistID` is set when the video was opened from inside a playlist.
        case video(id: String, startAt: Double?, playlistID: String?)
        case playlist(id: String)
        case channel(id: String)
        /// Without the leading "@".
        case handle(String)
        case legacyName(String, LegacyKind)
    }

    /// Nil when the link is not YouTube's, or is a YouTube page Skerry has no screen for. Links without a scheme are read as https.
    public static func parse(_ url: URL) -> Target? { parse(url, unwrapping: true) }

    public static func isYouTube(_ url: URL) -> Bool { components(of: url) != nil }

    public static func isVideoID(_ id: String) -> Bool { id.utf8.count == 11 && isToken(id) }
    public static func isChannelID(_ id: String) -> Bool { id.utf8.count == 24 && id.hasPrefix("UC") && isToken(id) }
    public static func isPlaylistID(_ id: String) -> Bool { (2...64).contains(id.utf8.count) && isToken(id) }

    public static func watch(videoID: String, startAt: Double? = nil) -> URL? {
        guard isVideoID(videoID) else { return nil }
        var text = "https://www.youtube.com/watch?v=" + videoID
        if let startAt, let seconds = Int(exactly: startAt.rounded(.down)), seconds > 0 { text += "&t=\(seconds)" }
        return URL(string: text)
    }

    public static func channel(id: String) -> URL? {
        isChannelID(id) ? URL(string: "https://www.youtube.com/channel/" + id) : nil
    }

    public static func playlist(id: String) -> URL? {
        isPlaylistID(id) ? URL(string: "https://www.youtube.com/playlist?list=" + id) : nil
    }

    // MARK: -

    static func isHandle(_ name: String) -> Bool {
        // Needs a letter or digit: "." and ".." are path segments that lead to another page.
        (1...60).contains(name.count) && name.unicodeScalars.contains(where: CharacterSet.alphanumerics.contains)
            && name.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "._-·".unicodeScalars.contains($0) }
    }

    private static func isToken(_ s: String) -> Bool {
        s.utf8.allSatisfy { c in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(c) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(c)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(c) || c == UInt8(ascii: "-") || c == UInt8(ascii: "_")
        }
    }

    private static let hosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com",
        "youtu.be", "www.youtu.be", "youtube-nocookie.com", "www.youtube-nocookie.com",
    ]

    private static func components(of url: URL) -> URLComponents? {
        let text = url.scheme == nil ? "https://" + url.absoluteString : url.absoluteString
        guard let c = URLComponents(string: text), ["http", "https"].contains(c.scheme?.lowercased()),
              let host = c.host?.lowercased(), hosts.contains(host) else { return nil }
        return c
    }

    private static func parse(_ url: URL, unwrapping: Bool) -> Target? {
        guard let c = components(of: url) else { return nil }
        // Split before decoding, so an encoded slash cannot pass for a path separator.
        let path = c.percentEncodedPath.split(separator: "/").map { String($0).removingPercentEncoding ?? "" }
        let query = { (name: String) in c.queryItems?.first { $0.name == name }?.value }
        let playlist = query("list").flatMap { isPlaylistID($0) ? $0 : nil }

        func video(_ id: String?) -> Target? {
            guard let id, isVideoID(id) else { return nil }
            let fragment = c.fragment.flatMap { $0.hasPrefix("t=") ? String($0.dropFirst(2)) : nil }
            let start = (query("t") ?? query("start") ?? fragment).flatMap(seconds)
            return .video(id: id, startAt: start, playlistID: playlist)
        }

        if c.host?.lowercased().hasSuffix("youtu.be") == true { return video(path.first) }
        guard let first = path.first else { return nil }
        if first.hasPrefix("@") {
            let name = String(first.dropFirst())
            return isHandle(name) ? .handle(name) : nil
        }
        let second = path.count > 1 ? path[1] : nil
        switch first {
        case "watch": return video(query("v"))
        case "embed" where second == "videoseries", "playlist": return playlist.map { .playlist(id: $0) }
        case "shorts", "live", "embed", "v": return video(second)
        case "channel": return second.flatMap { isChannelID($0) ? .channel(id: $0) : nil }
        case "c": return second.flatMap { isHandle($0) ? .legacyName($0, .custom) : nil }
        case "user": return second.flatMap { isHandle($0) ? .legacyName($0, .user) : nil }
        case "attribution_link" where unwrapping:
            guard let inner = query("u"), let url = URL(string: inner, relativeTo: URL(string: "https://www.youtube.com")) else { return nil }
            return parse(url.absoluteURL, unwrapping: false)
        default: return nil
        }
    }

    /// "90", "90s" or "1h2m3s". Nil for zero and for anything malformed.
    private static func seconds(_ text: String) -> Double? {
        if let plain = Int(text) { return plain > 0 ? Double(plain) : nil }
        var total = 0.0, digits = "", units = Substring("hms")
        for ch in text {
            if ch.isASCII, ch.isNumber { digits.append(ch); continue }
            guard let n = Int(digits), let unit = units.firstIndex(of: ch) else { return nil }
            total += Double(n) * (ch == "h" ? 3600 : ch == "m" ? 60 : 1)
            units = units[units.index(after: unit)...]
            digits = ""
        }
        return digits.isEmpty && total > 0 ? total : nil
    }
}
