#if DEBUG
import Foundation
import SkerryModel

/// Answers every question about `DemoContent` without a network.
struct DemoSource: MediaSource {
    let id: SourceID
    init(_ id: SourceID) { self.id = id }

    var capabilities: SourceCapabilities {
        switch id {
        case .peertube, .youtube: [.search, .channelSearch, .trending, .comments, .searchSort, .searchLength, .searchAge]
        case .ccc: [.search, .trending]
        case .podcast: [.search, .channelSearch]
        case .archive: [.search, .trending, .searchSort, .searchAge]
        case .local: []
        }
    }

    private var items: [MediaItem] { DemoContent.all.filter { $0.ref.source == id } }
    private var channels: [ChannelSummary] { DemoContent.channels.filter { $0.ref.source == id } }

    func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> {
        // Podcasts are searched by show.
        if query.scope == .channels || id == .podcast { return Page(items: try channels.map { .channel(try info($0.ref)) }) }
        let found = items.filter { $0.title.localizedCaseInsensitiveContains(query.text) }
        return Page(items: (found.isEmpty ? items : found).map(SearchResult.media))
    }

    func trending(page: String?) async throws -> Page<MediaItem> {
        guard capabilities.contains(.trending) else { throw SourceError.unsupported }
        return Page(items: items)
    }

    func detail(_ ref: MediaRef) async throws -> MediaDetail {
        guard let item = items.first(where: { $0.ref == ref }) else { throw SourceError.notFound }
        return DemoContent.detail(of: item)
    }

    func channel(_ ref: ChannelRef) async throws -> ChannelInfo { try info(ref) }

    private func info(_ ref: ChannelRef) throws -> ChannelInfo {
        guard let channel = channels.first(where: { $0.ref == ref }) else { throw SourceError.notFound }
        return ChannelInfo(summary: channel, bannerURL: DemoContent.art("banner" + ref.id.filter(\.isLetter)),
                           descriptionText: "New work most weeks, made slowly and close to the water.", subscriberCount: 12_400, webURL: URL(string: "https://skerry.example/channel"))
    }

    func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> { Page(items: items.filter { $0.channel?.ref == ref }) }
    func latest(_ ref: ChannelRef) async throws -> [MediaItem] { items.filter { $0.channel?.ref == ref } }

    func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> {
        guard capabilities.contains(.comments) else { throw SourceError.unsupported }
        return Page(items: DemoContent.comments)
    }
    func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> { Page(items: DemoContent.replies) }
    func resolve(_ url: URL) async throws -> ResolvedLink? { items.first { $0.webURL == url }.map { .media($0.ref, startAt: nil) } }
}

/// The few services that are not a `MediaSource`. Everything else is "offline".
struct DemoHTTP: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let path = request.url.path(), video = DemoContent.youTubeVideos[0].ref.id
        let body: String? = switch request.url.host() {
        case "video.skerry.example": "WEBVTT\n\n00:01.000 --> 00:08.000\nThe tide is a slow clock.\n\n00:09.000 --> 00:38.000\nNobody winds it."
        case "sponsor.ajay.app" where path.contains("skipSegments"): """
            [{"videoID":"\(video)","segments":[
            {"segment":[8,14],"UUID":"demo-1","category":"sponsor","actionType":"skip","locked":1,"votes":12,"videoDuration":40,"description":""},
            {"segment":[20,20],"UUID":"demo-2","category":"poi_highlight","actionType":"poi","locked":0,"votes":4,"videoDuration":40,"description":""}]}]
            """
        case "sponsor.ajay.app": #"{"\#(video)":{"titles":[{"title":"Salt marshes take back farmland","original":false,"votes":5,"locked":true}]}}"#
        case "returnyoutubedislikeapi.com": #"{"likes":9800,"dislikes":120}"#
        default: nil
        }
        guard let body else { throw SourceError.offline }
        return HTTPResponse(status: 200, data: Data(body.utf8), url: request.url)
    }
}

/// Stands in for YouTube's page and speaks the same messages, so the real engine and bridge are used. It says what it is rather than imitating YouTube.
enum DemoYouTubePage {
    static func html(videoID: String, startAt: Double) -> String {
        """
        <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;height:100%;background:#10181c;color:#cfd8da;font:15px -apple-system;display:grid;place-items:center;text-align:center}</style></head>
        <body><div aria-hidden="true">Demo: YouTube's official player appears here<br><span id="t">0</span> s</div><script>
        const post=(e,d)=>webkit.messageHandlers.skerry.postMessage(JSON.stringify({e,d}));
        let at=\(startAt),rate=1,on=false;
        const player={playVideo(){on=true;post('state',1)},pauseVideo(){if(on){on=false;post('state',2)}},seekTo(s){at=s},
        setPlaybackRate(r){rate=r;post('rate',r)},loadVideoById(v){at=v.startSeconds||0;on=true;post('state',1)},mute(){},unMute(){}};
        setInterval(()=>{if(!on)return;at+=0.5*rate;if(at>=40){at=40;on=false;post('time',[at,40]);post('state',0);return}
        document.getElementById('t').textContent=Math.floor(at);post('time',[at,40])},500);
        post('ready',[0.25,0.5,0.75,1,1.25,1.5,1.75,2]);
        </script></body></html>
        """
    }
}
#endif
