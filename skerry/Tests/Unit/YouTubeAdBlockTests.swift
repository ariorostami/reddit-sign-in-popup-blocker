#if !SKERRY_NO_YOUTUBE && !SKERRY_NO_AD_BLOCK
import Foundation
import Testing
import WebKit
@testable import Skerry

/// Runs the ad blocker in real WebKit against a page of our own shaped like YouTube's player.
@MainActor
struct YouTubeAdBlockTests {
    private static let html = """
    <div class="html5-video-player"><video></video><button class="ytp-skip-ad-button"></button></div><script>
    window.clicks = 0; document.querySelector("button").onclick = () => clicks++;
    const video = document.querySelector("video"); let now = 0;
    Object.defineProperty(video, "duration", { get: () => 30 });
    Object.defineProperty(video, "currentTime", { get: () => now, set: v => { now = v; } });
    window.ytInitialPlayerResponse = { title: "a", adPlacements: [1], playerAds: [1] };
    window.parsed = JSON.parse('[{"playerResponse":{"adSlots":[1],"streamingData":1}}]');
    </script>
    """

    private func page(host: String, blocking: Bool) async throws -> WKWebView {
        let configuration = WKWebViewConfiguration()
        if blocking { #expect(await YouTubeAdBlock.install(in: configuration.userContentController), "WebKit refused the content rules") }
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 200), configuration: configuration)
        let address = try #require(URL(string: "https://" + host + "/embed/x"))
        view.loadHTMLString(Self.html, baseURL: address)
        for _ in 0..<100 {
            if try await view.evaluateJavaScript("typeof window.parsed === 'object'") as? Bool == true { return view }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("The page did not load")
        return view
    }

    private func value(_ script: String, in view: WKWebView) async throws -> String? {
        try await view.evaluateJavaScript("JSON.stringify(\(script))") as? String
    }

    @Test func removesTheAdSchedule() async throws {
        let view = try await page(host: "www.youtube.com", blocking: true)
        #expect(try await value("ytInitialPlayerResponse", in: view) == #"{"title":"a"}"#)
        #expect(try await value("parsed", in: view) == #"[{"playerResponse":{"streamingData":1}}]"#)
    }

    @Test func skipsAnAdThatStartsAnyway() async throws {
        let view = try await page(host: "www.youtube.com", blocking: true)
        #expect(try await value("[now, video.muted, clicks]", in: view) == "[0,false,0]")
        _ = try await view.evaluateJavaScript("document.querySelector('.html5-video-player').classList.add('ad-showing'); 0")
        try await Task.sleep(for: .seconds(1))
        #expect(try await value("[now, video.muted, clicks > 0]", in: view) == "[30,true,true]")
        _ = try await view.evaluateJavaScript("document.querySelector('.html5-video-player').classList.remove('ad-showing'); 0")
        try await Task.sleep(for: .seconds(1))
        #expect(try await value("video.muted", in: view) == "false")
    }

    @Test func leavesOtherSitesAndTheSwitchedOffPlayerAlone() async throws {
        let other = try await page(host: "example.com", blocking: true)
        #expect(try await value("parsed", in: other)?.contains("adSlots") == true)
        let off = try await page(host: "www.youtube.com", blocking: false)
        #expect(try await value("parsed", in: off)?.contains("adSlots") == true)
    }
}
#endif
