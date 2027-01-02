import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore
import UIKit
@testable import Skerry

/// Records what the player asks for, and lets a test report what happened.
@MainActor
final class FakeEngine: PlaybackEngine {
    let surface = UIView()
    var onEvent: ((PlaybackEvent) -> Void)?
    private(set) var requests: [PlaybackRequest] = []
    private(set) var seeks: [Double] = []
    private(set) var calls: [String] = []
    private(set) var isMuted = false
    private(set) var rate = 1.0

    func load(_ request: PlaybackRequest) { requests.append(request) }
    func play() { calls.append("play"); onEvent?(.playing) }
    func pause() { calls.append("pause"); onEvent?(.paused) }
    func seek(to seconds: Double, isFinal: Bool) { seeks.append(seconds) }
    func setRate(_ rate: Double) { self.rate = rate }
    func setVolume(_ volume: Double) {}
    func setMuted(_ muted: Bool) { isMuted = muted }
    func stop() { calls.append("stop") }
    func surfaceDisappeared() {}
    func appBecameActive() {}
    func appEnteredBackground() { calls.append("background") }
}

struct FakeSource: MediaSource {
    let id: SourceID
    var details: [MediaRef: MediaDetail] = [:]
    var capabilities: SourceCapabilities { [.search] }
    func search(_ query: SearchQuery, page: String?) async throws -> Page<SearchResult> { Page(items: []) }
    func detail(_ ref: MediaRef) async throws -> MediaDetail {
        guard let detail = details[ref] else { throw SourceError.notFound }
        return detail
    }
    func trending(page: String?) async throws -> Page<MediaItem> { throw SourceError.unsupported }
    func channel(_ ref: ChannelRef) async throws -> ChannelInfo { throw SourceError.notFound }
    func channelItems(_ ref: ChannelRef, page: String?) async throws -> Page<MediaItem> { throw SourceError.notFound }
    func latest(_ ref: ChannelRef) async throws -> [MediaItem] { [] }
    func comments(_ ref: MediaRef, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }
    func replies(_ ref: MediaRef, commentID: String, page: String?) async throws -> Page<Comment> { throw SourceError.unsupported }
    func resolve(_ url: URL) async throws -> ResolvedLink? { nil }
}

struct NoNetwork: HTTPClient {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse { throw SourceError.offline }
}

/// An app on an empty library in memory, with engines that only take notes.
@MainActor
struct TestApp {
    let app: AppModel
    let native = FakeEngine()
    let youTube = FakeEngine()
    let defaults: UserDefaults
    let transport: IdleTransport
    var player: PlayerModel { app.player }

    init(details: [MediaDetail] = [], settings: AppSettings = AppSettings(), downloading: Set<UUID> = []) throws {
        let name = "SkerryTests-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { throw SourceError.badData("no defaults") }
        self.defaults = defaults
        defaults.set(try JSONEncoder().encode(settings), forKey: "settings")
        transport = IdleTransport(active: downloading)
        let byRef = Dictionary(details.map { ($0.item.ref, $0) }, uniquingKeysWith: { first, _ in first })
        app = AppModel(AppServices(
            store: try LibraryStore(path: ":memory:"), http: NoNetwork(),
            sources: [.peertube, .ccc, .podcast, .archive, .youtube].map { id in FakeSource(id: id, details: byRef.filter { $0.key.source == id }) },
            live: LiveConfig(), defaults: defaults, secrets: MemorySecrets(),
            folder: URL.temporaryDirectory.appending(path: name, directoryHint: .isDirectory),
            nativeEngine: native, youTubeEngine: youTube, downloads: transport, reviewedHosts: ["good.example"], usesSystem: false))
        app.start()
    }
}

/// Waits for something that happens in a task. Returns false after three seconds.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<300 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

func video(_ id: String, source: SourceID = .ccc, host: String = "", duration: Double? = 100, channel: ChannelSummary? = nil) -> MediaItem {
    MediaItem(ref: MediaRef(source, host: host, id: id), title: "Title \(id)", channel: channel, webURL: URL(string: "https://example.com/watch?v=\(id)"), duration: duration)
}

func detail(_ item: MediaItem, streams: [StreamOption]? = nil) -> MediaDetail {
    let url = URL(string: "https://example.com/\(item.ref.id).mp4")!
    return MediaDetail(item: item, descriptionText: "", playback: item.ref.source == .youtube ? .youtubeEmbed(videoID: item.ref.id)
                       : .streams(streams ?? [StreamOption(url: url, label: "720p", height: 720)]))
}
