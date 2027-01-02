import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore

/// Screens that are pushed onto a tab. Push one with `app.go(to:)` or `NavigationLink(value: Route…)`.
enum Route: Hashable {
    case channel(ChannelRef)
    case playlist(UUID)
    /// A playlist on a source, which is not saved in the library.
    case remotePlaylist(name: String, items: [MediaItem])
    /// Opens with `text` already searched for. Nil searches every enabled source.
    case search(text: String, source: SourceID?)
    case history, downloads, localFiles, subscriptions
    /// Nil makes a new group.
    case group(UUID?)
    case settings(SettingsPage)
}

enum SettingsPage: String, Hashable, CaseIterable, Identifiable {
    case appearance, playback, gestures, subtitles, bullets, skipping, sources, youTube, feed, filters, blocked, privacy, storage, backup, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .playback: "Playback"
        case .gestures: "Gestures"
        case .subtitles: "Subtitles"
        case .bullets: "Comments on video"
        case .skipping: "Skipping"
        case .sources: "Sources"
        case .youTube: "YouTube"
        case .feed: "Feed and notifications"
        case .filters: "Filters"
        case .blocked: "Blocked"
        case .privacy: "History and privacy"
        case .storage: "Downloads and storage"
        case .backup: "Import, export and backup"
        case .about: "About Skerry"
        }
    }

    var symbol: String {
        switch self {
        case .appearance: "circle.lefthalf.filled"
        case .playback: "play"
        case .gestures: "hand.draw"
        case .subtitles: "captions.bubble"
        case .bullets: "text.bubble"
        case .skipping: "forward.end"
        case .sources: "antenna.radiowaves.left.and.right"
        case .youTube: "play.rectangle"
        case .feed: "bell"
        case .filters: "line.3.horizontal.decrease"
        case .blocked: "hand.raised"
        case .privacy: "clock"
        case .storage: "arrow.down.circle"
        case .backup: "externaldrive"
        case .about: "info.circle"
        }
    }

    /// The pages of this build, in order.
    static var available: [SettingsPage] { allCases.filter { Config.hasYouTube || $0 != .youTube } }
}

/// Sheets that any screen can ask for with `app.sheet = …`. They also work on top of the full player.
enum Sheet: Identifiable {
    case addToPlaylist([MediaItem])
    case download(MediaItem)
    /// Speed, trims, notifications and groups of a subscribed channel.
    case channelOptions(ChannelRef)
    case report(ReportTarget)
    /// YouTube's terms. `onAccept` runs after the user agrees.
    case youTubeTerms(onAccept: @MainActor () -> Void)
    /// Several links arrived from the share extension at once.
    case inbox([URL])
    /// A backup or subscription list that another app handed over.
    case importFile(URL)

    var id: String {
        switch self {
        case .addToPlaylist(let items): "add " + items.map(\.id).joined(separator: ",")
        case .download(let item): "download " + item.id
        case .channelOptions(let ref): "channel " + ref.key
        case .report(let target): "report " + target.id
        case .youTubeTerms: "terms"
        case .inbox: "inbox"
        case .importFile(let url): "import " + url.path()
        }
    }
}

/// What a report is about (guideline 1.2).
enum ReportTarget: Hashable, Identifiable {
    case item(MediaItem)
    case channel(ChannelSummary, webURL: URL?)
    case comment(Comment, on: MediaItem)

    var id: String {
        switch self {
        case .item(let item): item.id
        case .channel(let channel, _): channel.ref.key
        case .comment(let comment, let item): item.id + comment.id
        }
    }
    var source: SourceID {
        switch self {
        case .item(let item), .comment(_, let item): item.ref.source
        case .channel(let channel, _): channel.ref.source
        }
    }
    /// The page with the source's own report button.
    var webURL: URL? {
        switch self {
        case .item(let item), .comment(_, let item): item.webURL
        case .channel(_, let url): url
        }
    }
    var title: String {
        switch self {
        case .item(let item): item.title
        case .channel(let channel, _): channel.name
        case .comment(let comment, _): "Comment by \(comment.authorName)"
        }
    }
}

/// A short message above the tab bar, with at most one action.
struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var symbol: String
    var actionTitle: String?
    var action: (@MainActor () -> Void)?
}
