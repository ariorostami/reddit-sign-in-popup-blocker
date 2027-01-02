import Foundation
import SkerryModel

/// The page that hosts YouTube's official IFrame player. It adds a bridge for state and commands and nothing else:
/// YouTube's controls, ads and branding stay as YouTube draws them, and Skerry's own controls go below the player.
public enum YouTubePlayerPage {
    /// Register the `WKScriptMessageHandler` under this name. Each message body is a JSON string for `YouTubePlayerEvent(json:)`.
    public static let messageHandlerName = "skerry"

    /// Must be the `baseURL` the page is loaded with. YouTube identifies the app by it and shows error 153 without it.
    public static func origin(bundleID: String) throws -> URL {
        let allowed = bundleID.utf8.allSatisfy { c in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(c | 0x20) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(c)
                || c == UInt8(ascii: ".") || c == UInt8(ascii: "-")
        }
        guard allowed, bundleID.contains("."), let url = URL(string: "https://" + bundleID.lowercased()), url.host != nil else {
            throw SourceError.badData("not a bundle id: \(bundleID)")
        }
        return url
    }

    /// `captionLanguage` is a BCP 47 code such as "en" or "pt-BR". Setting it turns captions on.
    public static func html(videoID: String, bundleID: String, startAt: Double = 0, captionLanguage: String? = nil) throws -> String {
        struct Config: Encodable {
            struct Vars: Encodable {
                var playsinline = 1, controls = 1, rel = 0, fs = 1, enablejsapi = 1
                var start: Int
                var origin: String
                var cc_lang_pref: String?
                var cc_load_policy: Int?
            }
            var videoId: String
            var width = "100%"
            var height = "100%"
            var playerVars: Vars
        }
        guard YouTubeURL.isVideoID(videoID) else { throw SourceError.badData("not a video id") }
        guard let start = Int(exactly: try YTJavaScript.time(startAt).rounded(.down)) else { throw SourceError.badData("not a start time") }
        if let captionLanguage, captionLanguage.wholeMatch(of: /[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*/) == nil {
            throw SourceError.badData("not a language code: \(captionLanguage)")
        }
        let config = Config(videoId: videoID, playerVars: .init(
            start: start, origin: try origin(bundleID: bundleID).absoluteString,
            cc_lang_pref: captionLanguage, cc_load_policy: captionLanguage == nil ? nil : 1))
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html, body, #player { margin: 0; width: 100%; height: 100%; background: #000 }</style>
        </head><body><div id="player"></div>
        <script>
        const post = (e, d) => webkit.messageHandlers.\(messageHandlerName).postMessage(JSON.stringify({ e, d }));
        const config = \(try YTJavaScript.literal(config));
        config.events = {
          onReady: () => post('ready', player.getAvailablePlaybackRates()),
          onStateChange: event => post('state', event.data),
          onPlaybackRateChange: event => post('rate', event.data),
          onError: event => post('error', event.data),
          onAutoplayBlocked: () => post('autoplayBlocked')
        };
        var player, last = '';
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('player', config);
          setInterval(() => {
            // Missing until the player is ready, and again while it loads another video.
            const at = player.getCurrentTime && player.getCurrentTime();
            if (typeof at !== 'number') return;
            const now = [at, player.getDuration()];
            if (String(now) !== last) { last = String(now); post('time', now); }
          }, 500);
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="post('loadFailed')"></script>
        </body></html>
        """
    }
}

public enum YouTubePlayerState: Int, Hashable, Sendable {
    case unstarted = -1, ended = 0, playing = 1, paused = 2, buffering = 3, cued = 5
}

public enum YouTubePlayerFailure: Hashable, Sendable {
    case badParameter        // 2
    case html5               // 5
    case unavailable         // 100: removed or private
    case embeddingDisabled   // 101, 150
    case missingIdentity     // 153: the page was not loaded with `YouTubePlayerPage.origin`
    case other(Int)

    /// The video may still play on YouTube itself, so offer to open it there.
    public var suggestsOpeningYouTube: Bool { self == .embeddingDisabled || self == .unavailable }

    init(code: Int) {
        switch code {
        case 2: self = .badParameter
        case 5: self = .html5
        case 100: self = .unavailable
        case 101, 150: self = .embeddingDisabled
        case 153: self = .missingIdentity
        default: self = .other(code)
        }
    }
}

public enum YouTubePlayerEvent: Hashable, Sendable {
    /// Commands work from here on. Offer only these rates; hide the speed menu when there are none.
    case ready(playbackRates: [Double])
    case state(YouTubePlayerState)
    /// About twice a second while it changes. `duration` is nil until YouTube knows it.
    case time(position: Double, duration: Double?)
    case rate(Double)
    case failure(YouTubePlayerFailure)
    case autoplayBlocked
    /// YouTube's player script could not be fetched, usually because the device is offline.
    case loadFailed

    /// `json` is the UTF-8 of the string the page posts: `{"e": name, "d": value}`.
    public init(json: Data) throws {
        enum Value: Decodable {
            case number(Double), list([Double?])
            init(from decoder: any Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let n = try? c.decode(Double.self) { self = .number(n) } else { self = .list(try c.decode([Double?].self)) }
            }
        }
        struct Message: Decodable { var e: String; var d: Value? }
        let message = try YTRequest.decode(Message.self, json, "player message")
        switch (message.e, message.d) {
        case ("ready", nil): self = .ready(playbackRates: [])
        case ("ready", .list(let rates)): self = .ready(playbackRates: rates.compactMap { $0 })
        case ("state", .number(let n)):
            guard let state = Int(exactly: n).flatMap(YouTubePlayerState.init) else { throw SourceError.badData("unknown player state \(n)") }
            self = .state(state)
        case ("time", .list(let t)):
            guard t.count == 2, let position = t[0] else { throw SourceError.badData("player time without a position") }
            self = .time(position: position, duration: t[1].flatMap { $0 > 0 ? $0 : nil })
        case ("rate", .number(let n)): self = .rate(n)
        case ("error", .number(let n)): self = .failure(YouTubePlayerFailure(code: Int(exactly: n) ?? -1))
        case ("autoplayBlocked", _): self = .autoplayBlocked
        case ("loadFailed", _): self = .loadFailed
        default: throw SourceError.badData("unknown player message \(message.e)")
        }
    }
}

public enum YouTubePlayerCommand: Hashable, Sendable {
    case play
    case pause
    /// `isFinal` false while the user is still dragging, so the player does not fetch every position on the way.
    case seek(to: Double, isFinal: Bool)
    case setRate(Double)
    /// Replaces the video and starts playing it.
    case load(videoID: String, startAt: Double)
    case mute(Bool)

    /// For `evaluateJavaScript`. Ends in `true` because WebKit reports an error for results it cannot convert.
    /// Fails in WebKit when sent before `.ready`.
    public func javaScript() throws -> String {
        let call: String
        switch self {
        case .play: call = "playVideo()"
        case .pause: call = "pauseVideo()"
        case .seek(let seconds, let isFinal): call = "seekTo(\(try YTJavaScript.time(seconds)),\(isFinal))"
        case .setRate(let rate):
            guard rate.isFinite, rate > 0 else { throw SourceError.badData("not a playback rate") }
            call = "setPlaybackRate(\(rate))"
        case .load(let id, let startAt):
            struct Argument: Encodable { var videoId: String; var startSeconds: Double }
            guard YouTubeURL.isVideoID(id) else { throw SourceError.badData("not a video id") }
            call = "loadVideoById(\(try YTJavaScript.literal(Argument(videoId: id, startSeconds: try YTJavaScript.time(startAt)))))"
        case .mute(let on): call = on ? "mute()" : "unMute()"
        }
        return "player.\(call);true"
    }
}

private enum YTJavaScript {
    static func literal(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    static func time(_ seconds: Double) throws -> Double {
        guard seconds.isFinite else { throw SourceError.badData("not a time") }
        return max(0, seconds)
    }
}
