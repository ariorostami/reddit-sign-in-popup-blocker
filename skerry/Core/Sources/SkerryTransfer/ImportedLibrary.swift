import Foundation
import SkerryModel

/// What a foreign file held, in Skerry's own terms. Nothing here has been saved yet.
public struct ImportedLibrary: Hashable, Sendable {
    public var subscriptions: [ChannelSummary]
    /// Members are always in `subscriptions` too. A channel can be in several groups.
    public var groups: [ImportedGroup]
    public var playlists: [ImportedPlaylist]
    /// Oldest first. One item can appear more than once, with different dates.
    public var history: [ImportedHistoryEntry]
    public var positions: [ImportedPosition]
    /// Newest first, without repeats.
    public var searches: [String]
    /// Addresses that only a `MediaSource` can turn into a channel or an item, such as YouTube handles and lists of links.
    public var links: [URL]
    /// What the file held that could not be imported, for telling the user.
    public var skipped: [Skipped]

    public init(subscriptions: [ChannelSummary] = [], groups: [ImportedGroup] = [], playlists: [ImportedPlaylist] = [],
                history: [ImportedHistoryEntry] = [], positions: [ImportedPosition] = [], searches: [String] = [],
                links: [URL] = [], skipped: [Skipped] = []) {
        self.subscriptions = subscriptions; self.groups = groups; self.playlists = playlists; self.history = history
        self.positions = positions; self.searches = searches; self.links = links; self.skipped = skipped
    }

    /// True when there is nothing to save. `skipped` may still have something to tell.
    public var isEmpty: Bool {
        subscriptions.isEmpty && groups.isEmpty && playlists.isEmpty && history.isEmpty && positions.isEmpty && searches.isEmpty && links.isEmpty
    }

    /// Removes everything from sources or PeerTube hosts the app doesn't offer, and counts it in `skipped` under `reason`.
    /// This module doesn't know the app's reviewed PeerTube list, so the app must call this before saving.
    public func keeping(otherwise reason: String, where isAllowed: (SourceID, _ host: String) -> Bool) -> ImportedLibrary {
        var removed: Set<String> = []
        func keep(_ ref: ChannelRef) -> Bool {
            if isAllowed(ref.source, ref.host) { return true }
            removed.insert("channel " + ref.key)
            return false
        }
        func keep(_ ref: MediaRef) -> Bool {
            if isAllowed(ref.source, ref.host) { return true }
            removed.insert("item " + ref.key)
            return false
        }
        var result = self
        result.subscriptions = subscriptions.filter { keep($0.ref) }
        result.groups = groups.map { ImportedGroup(name: $0.name, members: $0.members.filter(keep)) }
        result.playlists = playlists.map { ImportedPlaylist(name: $0.name, items: $0.items.filter { keep($0.ref) }) }
        result.history = history.filter { keep($0.item.ref) }
        result.positions = positions.filter { keep($0.ref) }
        if !removed.isEmpty { result.skipped.append(Skipped(reason: reason, count: removed.count)) }
        return result
    }
}

public struct ImportedGroup: Hashable, Sendable {
    public var name: String
    public var members: [ChannelRef]
    public init(name: String, members: [ChannelRef]) { self.name = name; self.members = members }
}

public struct ImportedPlaylist: Hashable, Sendable {
    public var name: String
    public var items: [MediaItem]
    public init(name: String, items: [MediaItem]) { self.name = name; self.items = items }
}

public struct ImportedHistoryEntry: Hashable, Sendable {
    public var item: MediaItem
    public var date: Date
    /// How often the item was played. At least 1.
    public var count: Int
    public init(item: MediaItem, date: Date, count: Int) { self.item = item; self.date = date; self.count = count }
}

public struct ImportedPosition: Hashable, Sendable {
    public var ref: MediaRef
    public var seconds: Double
    public init(ref: MediaRef, seconds: Double) { self.ref = ref; self.seconds = seconds }
}

public struct Skipped: Hashable, Sendable {
    /// A short English phrase to show beside the count, without a final full stop.
    public var reason: String
    public var count: Int
    public init(reason: String, count: Int) { self.reason = reason; self.count = count }
}

public struct ExportedFile: Hashable, Sendable {
    public var data: Data
    /// What the format has no place for.
    public var skipped: [Skipped]
    public init(data: Data, skipped: [Skipped] = []) { self.data = data; self.skipped = skipped }
}

/// Counts by reason, in order of first appearance.
struct SkipCounter {
    private(set) var skipped: [Skipped] = []
    private var indexByReason: [String: Int] = [:]
    mutating func add(_ reason: String, count: Int = 1) {
        if let i = indexByReason[reason] {
            skipped[i].count += count
        } else {
            indexByReason[reason] = skipped.count
            skipped.append(Skipped(reason: reason, count: count))
        }
    }
}

/// Collects subscriptions without repeats. The first name seen wins.
struct SubscriptionCollector {
    private(set) var subscriptions: [ChannelSummary] = []
    private var seen: Set<ChannelRef> = []
    mutating func add(_ ref: ChannelRef, name: String?, avatarURL: URL? = nil) {
        guard seen.insert(ref).inserted else { return }
        subscriptions.append(ChannelSummary(ref: ref, name: name.nonBlank ?? ref.id, avatarURL: avatarURL))
    }
}

/// Keeps order and drops repeats in constant time per element, because foreign lists can be any length.
struct UniqueList<Element: Hashable> {
    private(set) var elements: [Element] = []
    private var seen: Set<Element> = []
    mutating func append(_ element: Element) {
        if seen.insert(element).inserted { elements.append(element) }
    }
}

extension String? {
    /// Trimmed, or nil when nothing is left.
    var nonBlank: String? {
        guard let text = self?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
