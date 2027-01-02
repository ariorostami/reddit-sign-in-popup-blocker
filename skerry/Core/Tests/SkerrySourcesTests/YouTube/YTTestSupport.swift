import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

let ytVideo = "Qx7_tideFrm"
let ytShort = "sh0rt-Gull1"
let ytChannel = "UCHarbourLightWorkshop01"

/// Answers from a closure, records every request, and fails the test when a request leaves the allow-list.
/// Every YouTube test goes through this, so nothing in the module can start calling a new endpoint unnoticed.
final class YTMockHTTP: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [HTTPRequest] = []
    private let answer: @Sendable (HTTPRequest) throws -> (Int, String)
    private let headers: [String: String]

    init(headers: [String: String] = [:], _ answer: @escaping @Sendable (HTTPRequest) throws -> (Int, String)) {
        self.answer = answer
        self.headers = headers
    }

    var requests: [HTTPRequest] { lock.withLock { log } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        #expect(Self.isAllowed(request), "request outside the allow-list: \(request.method) \(request.url)")
        lock.withLock { log.append(request) }
        let (status, body) = try answer(request)
        return HTTPResponse(status: status, headers: headers, data: Data(body.utf8), url: request.url)
    }

    static func isAllowed(_ request: HTTPRequest) -> Bool {
        guard request.url.scheme == "https", let host = request.url.host else { return false }
        let path = request.url.path
        switch (host, request.method) {
        case ("www.youtube.com", "GET"):
            return ["/feeds/videos.xml", "/oembed"].contains(path) || path.hasPrefix("/@") || path.hasPrefix("/c/")
        case ("www.googleapis.com", "GET"):
            return ["search", "videos", "channels", "playlists", "playlistItems", "commentThreads", "comments"]
                .contains { path == "/youtube/v3/" + $0 }
        case ("sponsor.ajay.app", "GET"):
            return path.hasPrefix("/api/skipSegments/") || path.hasPrefix("/api/branding/")
        case ("sponsor.ajay.app", "POST"):
            return path == "/api/skipSegments" || path == "/api/voteOnSponsorTime"
        case ("returnyoutubedislikeapi.com", "GET"):
            return path == "/votes"
        default:
            return false
        }
    }
}

extension HTTPRequest {
    func ytQuery(_ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }
}

func ytSource(_ http: YTMockHTTP, key: String? = nil) -> YouTubeSource {
    YouTubeSource(http: http, apiKey: { key }, bundleID: "org.example.Skerry", regionCode: "IE")
}

let ytFeedXML = """
<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
 <link rel="self" href="http://www.youtube.com/feeds/videos.xml?channel_id=\(ytChannel)"/>
 <id>yt:channel:HarbourLightWorkshop01</id>
 <yt:channelId>HarbourLightWorkshop01</yt:channelId>
 <title>Harbour Light Workshop</title>
 <link rel="alternate" href="https://www.youtube.com/channel/\(ytChannel)"/>
 <author><name>Harbour Light Workshop</name><uri>https://www.youtube.com/channel/\(ytChannel)</uri></author>
 <published>2014-03-02T09:00:00+00:00</published>
 <entry>
  <id>yt:video:\(ytVideo)</id>
  <yt:videoId>\(ytVideo)</yt:videoId>
  <yt:channelId>\(ytChannel)</yt:channelId>
  <title>Re-gluing a dinghy &amp; its oars</title>
  <link rel="alternate" href="https://www.youtube.com/watch?v=\(ytVideo)"/>
  <author><name>Harbour Light Workshop</name><uri>https://www.youtube.com/channel/\(ytChannel)</uri></author>
  <published>2026-11-04T18:30:00+00:00</published>
  <updated>2026-11-05T07:00:00+00:00</updated>
  <media:group>
   <media:title>Re-gluing a dinghy &amp; its oars</media:title>
   <media:content url="https://www.youtube.com/v/\(ytVideo)?version=3" type="application/x-shockwave-flash" width="640" height="390"/>
   <media:thumbnail url="https://i2.ytimg.com/vi/\(ytVideo)/hqdefault.jpg" width="480" height="360"/>
   <media:description>Epoxy, clamps
and patience.</media:description>
   <media:community>
    <media:starRating count="88" average="5.00" min="1" max="5"/>
    <media:statistics views="4210"/>
   </media:community>
  </media:group>
 </entry>
 <entry>
  <id>yt:video:\(ytShort)</id>
  <yt:videoId>\(ytShort)</yt:videoId>
  <yt:channelId>\(ytChannel)</yt:channelId>
  <title>Gull steals a chisel</title>
  <link rel="alternate" href="https://www.youtube.com/shorts/\(ytShort)"/>
  <author><name>Harbour Light Workshop</name><uri>https://www.youtube.com/channel/\(ytChannel)</uri></author>
  <published>2026-11-01T08:00:00+00:00</published>
  <media:group>
   <media:thumbnail url="https://i1.ytimg.com/vi/\(ytShort)/hqdefault.jpg" width="480" height="360"/>
   <media:description></media:description>
  </media:group>
 </entry>
</feed>
"""

func ytURL(_ text: String) throws -> URL { try #require(URL(string: text)) }
