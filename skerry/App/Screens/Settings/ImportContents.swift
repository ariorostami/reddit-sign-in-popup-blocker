import Foundation
import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import SkerryTransfer

/// What a picked file holds, in rows the user can read before anything is saved.
struct ImportContents: Equatable {
    struct Count: Identifiable, Equatable {
        var name: String
        var count: Int
        var id: String { name }
    }

    var title: String
    var message: String
    /// Without the kinds the file has none of.
    var counts: [Count] = []
    var skipped: [Skipped] = []
    /// Addresses that have to be looked up online, one by one.
    var links = 0
    /// Looking them up asks YouTube, which needs its terms.
    var hasYouTubeLinks = false
    /// Skerry checks these only after the user has agreed to YouTube's terms.
    var hasYouTubeChannels = false
    /// Names of settings a file had that this version doesn't take.
    var ignoredSettings: [String] = []
    var isSkerryBackup = false
    var holdsSettings = false

    var isEmpty: Bool { counts.isEmpty && links == 0 && !holdsSettings }

    init(_ library: ImportedLibrary) {
        title = "From another app"
        message = "This is added to your library. What you already have stays as it is."
        counts = Self.rows([
            ("Subscriptions", library.subscriptions.count), ("Groups", library.groups.count { !$0.members.isEmpty }),
            ("Playlists", library.playlists.count { !$0.items.isEmpty }),
            ("Items in playlists", library.playlists.reduce(0) { $0 + $1.items.count }),
            ("Watched items", Set(library.history.map(\.item.ref)).count), ("Playback positions", library.positions.count), ("Searches", library.searches.count),
        ])
        skipped = library.skipped
        links = library.links.count
        hasYouTubeChannels = library.subscriptions.contains { $0.ref.source == .youtube }
        hasYouTubeLinks = library.links.contains(where: YouTubeURL.isYouTube)
    }

    init(_ snapshot: LibrarySnapshot) {
        title = "Skerry backup"
        message = "Made \(snapshot.createdAt.formatted(date: .long, time: .shortened)). Media files are not in a backup; downloads appear paused and can be fetched again."
        isSkerryBackup = true
        holdsSettings = !snapshot.settings.isEmpty
        hasYouTubeChannels = snapshot.subscriptions.contains { $0.channel.ref.source == .youtube }
        counts = Self.rows([
            ("Subscriptions", snapshot.subscriptions.count), ("Groups", snapshot.groups.count), ("Playlists", snapshot.playlists.count),
            ("Watched items", snapshot.history.count), ("Playback positions", snapshot.positions.count), ("Searches", snapshot.searches.count),
            ("Filters", snapshot.filterRules.count), ("Blocked channels and people", snapshot.blockedChannels.count + snapshot.blockedAuthors.count),
            ("Your own segments", snapshot.segments.count), ("Downloads", snapshot.downloads.count),
        ])
    }

    init(_ settings: AppSettings.ImportResult) {
        title = "Skerry settings"
        message = "These replace your current settings. Your library stays as it is. Choices that need your consent, such as SponsorBlock, are left alone."
        holdsSettings = true
        ignoredSettings = settings.ignoredKeys
    }

    private static func rows(_ all: [(String, Int)]) -> [Count] { all.filter { $0.1 > 0 }.map { Count(name: $0.0, count: $0.1) } }
}
