import Foundation
import SkerryModel
import SkerrySources
import SkerryStore
import Synchronization

/// The few settings that sources read while they work, kept where any thread can reach them. `AppModel` is the only writer.
final class LiveConfig: Sendable {
    private struct Values { var hosts: [String] = []; var apiKey: String?; var blocksAds = true }
    private let values = Mutex(Values())
    var peerTubeHosts: [String] { values.withLock { $0.hosts } }
    var apiKey: String? { values.withLock { $0.apiKey } }
    var blocksAds: Bool { values.withLock { $0.blocksAds } }
    func set(blocksAds: Bool) { values.withLock { $0.blocksAds = blocksAds } }
    func set(hosts: [String]) { values.withLock { $0.hosts = hosts } }
    func set(apiKey: String?) { values.withLock { $0.apiKey = apiKey } }
}

/// What `AppModel` is built from. The app, the demo and the tests each make their own.
@MainActor
struct AppServices {
    var store: LibraryStore
    var http: any HTTPClient
    var sources: [any MediaSource]
    var live: LiveConfig
    var defaults: UserDefaults
    var secrets: any SecretStore
    /// Holds Media, Local and Backups.
    var folder: URL
    var nativeEngine: any PlaybackEngine
    var youTubeEngine: any PlaybackEngine
    var downloads: any DownloadTransport
    var imageGenerators: [String: ImageLoader.Generator] = [:]
    var reviewedHosts = Set(PeerTubeInstances.all.map(\.host))
    /// Off in tests and the demo: no notifications, background tasks, lock screen controls or network monitoring.
    var usesSystem = true
}

/// Saved with the library, for showing what went wrong when it cannot be opened.
struct LibraryOpenFailure: Error {
    var message: String
    /// The files that hold the library, for saving a copy.
    var files: [URL]
}

extension AppServices {
    static let libraryFolder = URL.applicationSupportDirectory.appending(path: "Skerry", directoryHint: .isDirectory)
    private static let libraryName = "Library.sqlite"

    /// The real thing. Throws `LibraryOpenFailure` when the library cannot be opened; nothing is deleted or replaced.
    static func live() throws -> AppServices {
        let folder = libraryFolder
        let store: LibraryStore
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            store = try LibraryStore(path: folder.appending(path: libraryName).path(percentEncoded: false))
        } catch {
            throw LibraryOpenFailure(message: ErrorText(error).message, files: libraryFiles)
        }
        let live = LiveConfig()
        let http = HTTPSFirstClient(URLSessionHTTPClient(appVersion: Config.version))
        var sources: [any MediaSource] = [
            PeerTubeSource(http: http, enabledHosts: { live.peerTubeHosts }),
            CCCSource(http: http),
            PodcastSource(http: http, country: Locale.current.region?.identifier ?? "US"),
            ArchiveSource(http: http),
        ]
        #if !SKERRY_NO_YOUTUBE
        sources.append(YouTubeSource(http: http, apiKey: { live.apiKey }, bundleID: Config.bundleID))
        let youTubeEngine: any PlaybackEngine = YouTubeEngine(blocksAds: { live.blocksAds })
        #else
        let youTubeEngine: any PlaybackEngine = NativeEngine()
        #endif
        return AppServices(
            store: store, http: http, sources: sources, live: live, defaults: .standard, secrets: Keychain(), folder: folder,
            nativeEngine: NativeEngine(), youTubeEngine: youTubeEngine,
            downloads: BackgroundTransport(folder: folder.appending(path: "Media", directoryHint: .isDirectory)))
    }

    static var libraryFiles: [URL] {
        ["", "-wal", "-shm"].map { libraryFolder.appending(path: libraryName + $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }

    /// Moves a library that cannot be opened out of the way, so that a new one can be made. The old files are kept.
    static func setLibraryAside() throws {
        let stamp = Int(Date.now.timeIntervalSince1970)
        for file in libraryFiles {
            try FileManager.default.moveItem(at: file, to: libraryFolder.appending(path: "Unopened-\(stamp)-\(file.lastPathComponent)"))
        }
    }
}
