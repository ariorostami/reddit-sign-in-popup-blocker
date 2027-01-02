import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct YTPlayerTests {
    func page(_ id: String = ytVideo, bundle: String = "org.example.Skerry", start: Double = 0, captions: String? = nil) throws -> String {
        try YouTubePlayerPage.html(videoID: id, bundleID: bundle, startAt: start, captionLanguage: captions)
    }

    /// The JSON literal handed to YT.Player.
    func config(_ html: String) throws -> [String: Any] {
        let start = try #require(html.range(of: "const config = "))
        let end = try #require(html.range(of: ";\n", range: start.upperBound..<html.endIndex))
        let object = try JSONSerialization.jsonObject(with: Data(html[start.upperBound..<end.lowerBound].utf8))
        return try #require(object as? [String: Any])
    }

    @Test func officialPlayerWithIdentityAndControls() throws {
        let html = try page(start: 90.7, captions: "pt-BR")
        #expect(html.contains("src=\"https://www.youtube.com/iframe_api\""))
        #expect(html.contains("<meta name=\"referrer\" content=\"strict-origin-when-cross-origin\">"))
        #expect(html.contains("webkit.messageHandlers.\(YouTubePlayerPage.messageHandlerName)"))
        #expect(YouTubePlayerPage.messageHandlerName == "skerry")
        let c = try config(html)
        #expect(c["videoId"] as? String == ytVideo)
        let vars = try #require(c["playerVars"] as? [String: Any])
        #expect(vars["playsinline"] as? Int == 1)
        #expect(vars["controls"] as? Int == 1)
        #expect(vars["rel"] as? Int == 0)
        #expect(vars["start"] as? Int == 90)
        #expect(vars["origin"] as? String == "https://org.example.skerry")
        #expect(vars["cc_lang_pref"] as? String == "pt-BR")
        #expect(vars["cc_load_policy"] as? Int == 1)
        #expect(try YouTubePlayerPage.origin(bundleID: "org.example.Skerry").absoluteString == "https://org.example.skerry")
    }

    @Test func captionsAreLeftAloneWithoutAPreference() throws {
        let c = try config(page())
        let vars = try #require(c["playerVars"] as? [String: Any])
        #expect(vars["cc_lang_pref"] == nil && vars["cc_load_policy"] == nil)
    }

    @Test func nothingTouchesYouTubesPlayer() throws {
        let html = try page(captions: "en").lowercased()
        for banned in ["z-index", "opacity", "display:none", "visibility", "pointer-events", "position", "transform", "contentdocument",
                       "contentwindow", "queryselector", "addeventlistener", "document.hidden", "googlevideo", "youtubei/", "get_video_info"] {
            #expect(!html.contains(banned), "\(banned)")
        }
    }

    @Test func rejectsAnythingThatCouldBreakOut() {
        #expect(throws: SourceError.self) { try page("\"};alert(1)") }
        #expect(throws: SourceError.self) { try page("</script>xx") }
        #expect(throws: SourceError.self) { try page(bundle: "org.example.\"x") }
        #expect(throws: SourceError.self) { try page(bundle: "nodots") }
        #expect(throws: SourceError.self) { try page(captions: "en'") }
        #expect(throws: SourceError.self) { try page(captions: "") }
        #expect(throws: SourceError.self) { try page(start: .nan) }
        #expect(throws: SourceError.self) { try page(start: 1e300) }
    }

    @Test func events() throws {
        let cases: [(String, YouTubePlayerEvent)] = [
            ("{\"e\":\"ready\",\"d\":[0.25,1,2]}", .ready(playbackRates: [0.25, 1, 2])),
            ("{\"e\":\"ready\"}", .ready(playbackRates: [])), // the player has no rates to report yet
            ("{\"e\":\"state\",\"d\":1}", .state(.playing)),
            ("{\"e\":\"state\",\"d\":-1}", .state(.unstarted)),
            ("{\"e\":\"state\",\"d\":5}", .state(.cued)),
            ("{\"e\":\"time\",\"d\":[12.5,300]}", .time(position: 12.5, duration: 300)),
            ("{\"e\":\"time\",\"d\":[12.5,0]}", .time(position: 12.5, duration: nil)),
            ("{\"e\":\"time\",\"d\":[12.5,null]}", .time(position: 12.5, duration: nil)),
            ("{\"e\":\"rate\",\"d\":1.5}", .rate(1.5)),
            ("{\"e\":\"error\",\"d\":150}", .failure(.embeddingDisabled)),
            ("{\"e\":\"error\",\"d\":101}", .failure(.embeddingDisabled)),
            ("{\"e\":\"error\",\"d\":100}", .failure(.unavailable)),
            ("{\"e\":\"error\",\"d\":153}", .failure(.missingIdentity)),
            ("{\"e\":\"error\",\"d\":777}", .failure(.other(777))),
            ("{\"e\":\"autoplayBlocked\"}", .autoplayBlocked),
            ("{\"e\":\"loadFailed\"}", .loadFailed),
        ]
        for (json, event) in cases { #expect(try YouTubePlayerEvent(json: Data(json.utf8)) == event, "\(json)") }
    }

    @Test(arguments: ["", "[]", "{\"d\":1}", "{\"e\":\"state\"}", "{\"e\":\"state\",\"d\":9}", "{\"e\":\"time\",\"d\":[]}", "{\"e\":\"time\",\"d\":\"x\"}", "{\"e\":\"other\"}"])
    func badEvents(_ json: String) {
        #expect(throws: SourceError.self) { try YouTubePlayerEvent(json: Data(json.utf8)) }
    }

    @Test func everyEventThePagePostsIsUnderstood() throws {
        let html = try page()
        let names = html.components(separatedBy: "post('").dropFirst().compactMap { $0.components(separatedBy: "'").first }
        #expect(Set(names) == ["ready", "state", "error", "rate", "time", "autoplayBlocked", "loadFailed"])
    }

    /// YouTube's script forgets the position while `loadVideoById` runs; posting it then would be a malformed message.
    @Test func timeIsPostedOnlyWhenThePlayerKnowsIt() throws {
        let html = try page()
        let guardLine = try #require(html.range(of: "if (typeof at !== 'number') return;"))
        let post = try #require(html.range(of: "post('time'"))
        #expect(guardLine.upperBound < post.lowerBound)
    }

    @Test func commands() throws {
        #expect(try YouTubePlayerCommand.play.javaScript() == "player.playVideo();true")
        #expect(try YouTubePlayerCommand.pause.javaScript() == "player.pauseVideo();true")
        #expect(try YouTubePlayerCommand.seek(to: 12.5, isFinal: true).javaScript() == "player.seekTo(12.5,true);true")
        #expect(try YouTubePlayerCommand.seek(to: -3, isFinal: false).javaScript() == "player.seekTo(0.0,false);true")
        #expect(try YouTubePlayerCommand.setRate(1.25).javaScript() == "player.setPlaybackRate(1.25);true")
        #expect(try YouTubePlayerCommand.mute(true).javaScript() == "player.mute();true")
        #expect(try YouTubePlayerCommand.mute(false).javaScript() == "player.unMute();true")
        #expect(try YouTubePlayerCommand.load(videoID: ytVideo, startAt: 5).javaScript()
            == "player.loadVideoById({\"startSeconds\":5,\"videoId\":\"\(ytVideo)\"});true")
        #expect(throws: SourceError.self) { try YouTubePlayerCommand.seek(to: .nan, isFinal: true).javaScript() }
        #expect(throws: SourceError.self) { try YouTubePlayerCommand.setRate(0).javaScript() }
        #expect(throws: SourceError.self) { try YouTubePlayerCommand.load(videoID: "x\"})", startAt: 0).javaScript() }
    }
}
