#if !SKERRY_NO_YOUTUBE
import SkerryLogic
import SkerryModel
import SkerrySources
import UIKit
import WebKit

/// Hosts YouTube's official embedded player. Skerry only sends it the public player commands and listens to its events:
/// controls and branding are YouTube's own, nothing is drawn over it, and it never plays while it is out of sight.
/// The one change to the player itself is the ad blocker in YouTubeAdBlock.swift, which the user can switch off.
@MainActor
final class YouTubeEngine: NSObject, PlaybackEngine {
    typealias Page = @MainActor (_ videoID: String, _ startAt: Double, _ captionLanguage: String?) throws -> String

    var surface: UIView { webView }
    var onEvent: ((PlaybackEvent) -> Void)?

    private let webView: WKWebView
    private let page: Page
    private var isReady = false
    private var wantsToPlay = false
    private var rate = 1.0
    private var deadline: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private let blocksAds: @MainActor () -> Bool
    /// What the current page was loaded with; nil before the first page.
    private var isBlockingAds: Bool?
    private var captionLanguage: String?

    /// `page` is replaced in the demo, which has to work offline.
    init(blocksAds: @escaping @MainActor () -> Bool = { true }, page: @escaping Page = { try YouTubePlayerPage.html(videoID: $0, bundleID: Config.bundleID, startAt: $1, captionLanguage: $2) }) {
        self.page = page
        self.blocksAds = blocksAds
        let c = WKWebViewConfiguration()
        c.allowsInlineMediaPlayback = true
        c.allowsPictureInPictureMediaPlayback = false
        c.allowsAirPlayForMediaPlayback = false
        c.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 200), configuration: c)
        super.init()
        c.userContentController.add(MessageProxy(self), name: YouTubePlayerPage.messageHandlerName)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.allowsLinkPreview = false
    }

    // MARK: PlaybackEngine

    func load(_ request: PlaybackRequest) {
        guard case .youTube(let videoID) = request.media else { return }
        rate = request.rate
        wantsToPlay = request.autoplay
        onEvent?(.buffering(true))
        // The player can take a new video without a new page, but it then always starts playing.
        opening?.cancel()
        let blocking = blocksAds()
        if isReady, request.autoplay, canPlay, isBlockingAds == blocking, captionLanguage == request.captionLanguage {
            send(.load(videoID: videoID, startAt: request.startAt))
            return
        }
        isReady = false
        captionLanguage = request.captionLanguage
        deadline?.cancel()
        let html: String, origin: URL
        do {
            html = try page(videoID, request.startAt, request.captionLanguage)
            origin = try YouTubePlayerPage.origin(bundleID: Config.bundleID)
        } catch {
            fail(ErrorText(error))
            return
        }
        opening = Task {
            await prepare(blocking: blocking)
            if !Task.isCancelled { webView.loadHTMLString(html, baseURL: origin) }
        }
        deadline = Task {
            try? await Task.sleep(for: .seconds(15))
            if !Task.isCancelled, !isReady { fail(ErrorText(SourceError.offline)) }
        }
    }

    private func prepare(blocking: Bool) async {
        #if !SKERRY_NO_AD_BLOCK
        guard !Task.isCancelled, isBlockingAds != blocking else { return }
        isBlockingAds = nil // a cancelled change is redone by the next load
        let controller = webView.configuration.userContentController
        if blocking { await YouTubeAdBlock.install(in: controller) } else { YouTubeAdBlock.remove(from: controller) }
        #endif
        if !Task.isCancelled { isBlockingAds = blocking }
    }

    func play() {
        wantsToPlay = true
        if isReady { if canPlay { send(.play) } else { startWhenVisible() } }
    }

    func pause() {
        wantsToPlay = false
        if isReady { send(.pause) }
        onEvent?(.paused)
    }

    func seek(to seconds: Double, isFinal: Bool) { if isReady { send(.seek(to: seconds, isFinal: isFinal)) } }
    func setRate(_ rate: Double) {
        self.rate = rate
        if isReady { send(.setRate(rate)) }
    }
    func setVolume(_ volume: Double) {}
    func setMuted(_ muted: Bool) { if isReady { send(.mute(muted)) } }

    func stop() {
        deadline?.cancel()
        opening?.cancel()
        wantsToPlay = false
        isReady = false
        webView.stopLoading()
        webView.loadHTMLString("<body style='background:#000'></body>", baseURL: nil)
    }

    /// YouTube's terms allow no background play. Suspending is WebKit's own switch, so nothing in the page can undo it.
    func appEnteredBackground() {
        pause()
        webView.setAllMediaPlaybackSuspended(true)
    }

    func appBecameActive() { webView.setAllMediaPlaybackSuspended(false) }

    // MARK: Only here

    /// Forgets YouTube's cookies and caches. For Settings.
    static func clearWebsiteData() async {
        await WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    /// Called when the player leaves the window, for example when the player screen shrinks.
    func surfaceDisappeared() { if wantsToPlay { pause() } }

    /// More than half of the player must be on screen, and the app in front.
    private var canPlay: Bool {
        guard let window = webView.window, UIApplication.shared.applicationState != .background else { return false }
        let frame = webView.convert(webView.bounds, to: window)
        let visible = frame.intersection(window.bounds)
        return !visible.isNull && visible.width * visible.height > frame.width * frame.height / 2
    }

    private func send(_ command: YouTubePlayerCommand) {
        guard let script = try? command.javaScript() else { return }
        webView.evaluateJavaScript(script)
    }

    private func fail(_ text: ErrorText, offersYouTube: Bool = false) {
        deadline?.cancel()
        wantsToPlay = false
        onEvent?(.buffering(false))
        onEvent?(.failed(PlaybackFailure(text: text, offersYouTube: offersYouTube)))
    }

    fileprivate func received(_ body: String) {
        guard let event = try? YouTubePlayerEvent(json: Data(body.utf8)) else { return }
        switch event {
        case .ready(let rates):
            deadline?.cancel()
            isReady = true
            onEvent?(.rates(rates))
            onEvent?(.buffering(false))
            if rate != 1 { send(.setRate(rate)) }
            startWhenVisible()
        case .state(let state): stateChanged(state)
        case .time(let position, let duration): onEvent?(.time(position, duration: duration))
        case .rate(let new):
            rate = new
            onEvent?(.rate(new))
        case .autoplayBlocked:
            wantsToPlay = false
            onEvent?(.needsTap)
        case .loadFailed: fail(ErrorText(SourceError.offline))
        case .failure(let failure): fail(Self.text(for: failure), offersYouTube: failure.suggestsOpeningYouTube)
        }
    }

    /// The page can be ready before the screen has finished sliding in.
    private func startWhenVisible() {
        guard wantsToPlay else { return }
        Task {
            for _ in 0..<20 where wantsToPlay && isReady {
                if canPlay { send(.play); return }
                try? await Task.sleep(for: .milliseconds(150))
            }
            if wantsToPlay { onEvent?(.needsTap) }
        }
    }

    private func stateChanged(_ state: YouTubePlayerState) {
        switch state {
        case .playing:
            // The user can also start the video with YouTube's own button.
            wantsToPlay = true
            guard canPlay else { pause(); return }
            onEvent?(.buffering(false))
            onEvent?(.playing)
        case .paused:
            wantsToPlay = false
            onEvent?(.buffering(false))
            onEvent?(.paused)
        case .ended:
            wantsToPlay = false
            onEvent?(.ended)
        case .buffering: onEvent?(.buffering(true))
        case .unstarted, .cued: onEvent?(.buffering(false))
        }
    }

    static func text(for failure: YouTubePlayerFailure) -> ErrorText {
        switch failure {
        case .unavailable: ErrorText(title: "This video isn't available", message: "It was removed or made private.", symbol: "questionmark.circle", fix: .none)
        // YouTube sends the same code when it suspects a bot and asks for a sign-in, and shows which of the two it is in its own player.
        case .embeddingDisabled: ErrorText(title: "YouTube won't play this here", message: "The owner may not allow it in other apps, or YouTube wants you to sign in first. It can still play on YouTube.", symbol: "play.slash", fix: .none)
        case .missingIdentity: ErrorText(title: "YouTube refused the player", message: "YouTube didn't accept this app's player page (error 153).")
        case .badParameter, .html5: ErrorText(title: "YouTube couldn't play this", message: "Try again, or open it on YouTube.")
        case .other(let code): ErrorText(title: "YouTube couldn't play this", message: "YouTube reported error \(code).")
        }
    }
}

extension YouTubeEngine: WKNavigationDelegate, WKUIDelegate {
    /// The page stays where it is. Links in the player, such as the YouTube logo, open outside.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        if action.targetFrame?.isMainFrame ?? true, action.navigationType == .linkActivated || action.targetFrame == nil, let url = action.request.url {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { UIApplication.shared.open(url) }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        isReady = false
        fail(ErrorText(title: "The player stopped", message: "iOS closed it to free memory. Try again to go on."))
    }
}

/// The content controller keeps its handler alive, so it must not hold the engine.
private final class MessageProxy: NSObject, WKScriptMessageHandler {
    private weak var engine: YouTubeEngine?
    init(_ engine: YouTubeEngine) { self.engine = engine }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? String { engine?.received(body) }
    }
}
#endif
