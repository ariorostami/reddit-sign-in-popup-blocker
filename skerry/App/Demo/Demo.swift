#if DEBUG
import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Skerry with invented content and no network, for UI tests and screenshots. Not part of release builds.
///
///     -SkerryDemo                         turns it on
///     -SkerryScreen player                opens a screen; see `Demo.Screen`
///     -SkerryAppearance light|dark|black  overrides the appearance
///     -SkerryLayout list|grid|cards       overrides the list layout
///     -SkerryEmpty                        starts with an empty library
@MainActor
enum Demo {
    enum Screen: String, CaseIterable {
        case home, explore, library, settings
        case search, channel, remotePlaylist, playlist, history, downloads, localFiles, subscriptions, group
        /// Native video, podcast and the YouTube screen.
        case player, audio, youTube
        case mini
        case addToPlaylist, download, channelOptions, report, importFile
        case onboarding, youTubeTerms
    }

    static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("-SkerryDemo") }
    private static func argument(_ name: String) -> String? { UserDefaults.standard.string(forKey: name) }

    static func makeApp() throws -> AppModel {
        let folder = URL.temporaryDirectory.appending(path: "SkerryDemo-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let suite = "SkerryDemo"
        guard let defaults = UserDefaults(suiteName: suite) else { throw SourceError.badData("no demo defaults") }
        defaults.removePersistentDomain(forName: suite)

        let http = DemoHTTP()
        var engine: any PlaybackEngine = NativeEngine()
        #if !SKERRY_NO_YOUTUBE
        engine = YouTubeEngine(page: { id, start, _ in DemoYouTubePage.html(videoID: id, startAt: start) })
        #endif
        let app = AppModel(AppServices(
            store: try LibraryStore(path: ":memory:"), http: http,
            sources: SourceID.allCases.filter { $0 != .local && (Config.hasYouTube || $0 != .youtube) }.map(DemoSource.init),
            live: LiveConfig(), defaults: defaults, secrets: MemorySecrets(), folder: folder,
            nativeEngine: NativeEngine(), youTubeEngine: engine, downloads: IdleTransport(),
            imageGenerators: [DemoArt.scheme: { url, pixels in DemoArt.draw(url, pixels: pixels) }],
            reviewedHosts: DemoContent.hosts, usesSystem: false))

        let screen = argument("SkerryScreen").flatMap { name in Screen.allCases.first { $0.rawValue.lowercased() == name.lowercased() } }
        app.hasOnboarded = screen != .onboarding
        app.settings.youTubeTermsAccepted = screen != .youTubeTerms
        app.settings.sponsorBlockEnabled = true
        app.settings.dislikesEnabled = true
        app.settings.deArrowEnabled = true
        app.settings.refreshInterval = .manual
        if let value = argument("SkerryAppearance").flatMap(Appearance.init) { app.settings.appearance = value }
        if let value = argument("SkerryLayout").flatMap(ListLayout.init) { app.settings.listLayout = value }

        let isEmpty = ProcessInfo.processInfo.arguments.contains("-SkerryEmpty")
        let settingsPage = argument("SkerryScreen").flatMap { name in
            SettingsPage.allCases.first { "settings.\($0.rawValue)".lowercased() == name.lowercased() }
        }
        Task {
            do { if !isEmpty { try await DemoContent.fill(app) } } catch { app.show(error) }
            app.start()
            if let settingsPage { app.go(to: .settings(settingsPage), in: .settings) }
            if let screen { open(screen, in: app) }
        }
        return app
    }

    private static func open(_ screen: Screen, in app: AppModel) {
        let c = DemoContent.self
        switch screen {
        case .home, .onboarding: app.tab = .home
        case .explore: app.tab = .explore
        case .library: app.tab = .library
        case .settings: app.tab = .settings
        case .search: app.go(to: .search(text: "tide", source: nil), in: .explore)
        case .channel: app.go(to: .channel(c.film.ref), in: .explore)
        case .remotePlaylist: app.go(to: .remotePlaylist(name: "A week of harbours", items: Array(c.videos.prefix(4))), in: .explore)
        case .playlist: app.go(to: .playlist(c.playlistID), in: .library)
        case .history: app.go(to: .history, in: .library)
        case .downloads: app.go(to: .downloads, in: .library)
        case .localFiles: app.go(to: .localFiles, in: .library)
        case .subscriptions: app.go(to: .subscriptions, in: .library)
        case .group: app.go(to: .group(c.groupID), in: .library)
        case .player: app.open(c.feature, in: c.videos)
        case .audio: app.open(c.episodes[0], in: c.episodes)
        case .youTube: app.open(c.youTubeVideos[0], in: c.youTubeVideos)
        case .mini:
            app.open(c.feature, in: c.videos)
            app.player.minimize()
        case .addToPlaylist: app.sheet = .addToPlaylist([c.feature])
        case .download: app.sheet = .download(c.feature)
        case .channelOptions: app.sheet = .channelOptions(c.film.ref)
        case .report: app.report(.item(c.feature))
        case .importFile:
            let url = URL.temporaryDirectory.appending(path: "subscriptions.json")
            try? Data(c.importFile.utf8).write(to: url)
            app.sheet = .importFile(url)
        case .youTubeTerms: app.open(c.youTubeVideos[0])
        }
    }
}
#endif
