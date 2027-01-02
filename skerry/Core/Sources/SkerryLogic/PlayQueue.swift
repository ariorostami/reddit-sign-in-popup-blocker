import Foundation
import SkerryModel

/// The list being played. `entries` is the order things play in, so the UI can show it as is.
public struct PlayQueue: Hashable, Codable, Sendable {
    /// One place in the queue. The same item may be queued twice, so the id belongs to the place, not to the item.
    public struct Entry: Identifiable, Hashable, Codable, Sendable {
        public let id: UUID
        public var item: MediaItem
        public init(id: UUID = UUID(), item: MediaItem) { self.id = id; self.item = item }
    }
    public enum Repeat: String, Codable, Sendable, CaseIterable { case off, one, all }

    public private(set) var entries: [Entry]
    public private(set) var currentID: Entry.ID?
    public var repeatMode: Repeat
    /// The order to return to. Nil when shuffle is off.
    private var originalOrder: [Entry.ID]?

    public init(_ items: [MediaItem] = [], startingAt index: Int = 0, repeatMode: Repeat = .off) {
        entries = items.map { Entry(item: $0) }
        currentID = entries.isEmpty ? nil : entries[min(max(index, 0), entries.count - 1)].id
        self.repeatMode = repeatMode
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var seen: Set<UUID> = []
        entries = try c.decode([Entry].self, forKey: .entries).filter { seen.insert($0.id).inserted }
        currentID = try c.decodeIfPresent(UUID.self, forKey: .currentID)
        repeatMode = try c.decode(Repeat.self, forKey: .repeatMode)
        originalOrder = try c.decodeIfPresent([UUID].self, forKey: .originalOrder)
        // A saved file may have been edited or cut short; never point at entries that are not there.
        let ids = entries.map(\.id)
        if let id = currentID, !ids.contains(id) { currentID = nil }
        if let order = originalOrder, order.count != ids.count || Set(order) != Set(ids) { originalOrder = nil }
    }

    // MARK: Reading

    public var isShuffled: Bool { originalOrder != nil }
    public var currentIndex: Int? { currentID.flatMap(index(of:)) }
    public var current: Entry? { currentIndex.map { entries[$0] } }
    /// Entries before the current one.
    public var history: [Entry] { currentIndex.map { Array(entries[..<$0]) } ?? [] }
    /// Entries after the current one; all of them when nothing is current.
    public var upcoming: [Entry] { Array(entries[upcomingStart...]) }
    /// What plays when the current entry finishes, for preloading. With repeat one this is the current entry.
    public var upNext: Entry? { repeatMode == .one ? (current ?? entries.first) : neighbour(1) }

    // MARK: Moving through the queue

    /// The current entry played to its end. Returns what to play now, or nil to stop.
    @discardableResult public mutating func advanceAfterFinish() -> Entry? { go(to: upNext) }
    /// The user pressed next. Leaves a repeat-one entry. Nil at the end of the queue, and the current entry stays.
    @discardableResult public mutating func skipToNext() -> Entry? { go(to: neighbour(1)) }
    /// Nil at the start of the queue, and the current entry stays.
    @discardableResult public mutating func skipToPrevious() -> Entry? { go(to: neighbour(-1)) }
    @discardableResult public mutating func jump(to id: Entry.ID) -> Entry? { go(to: entries.first { $0.id == id }) }

    // MARK: Editing

    /// Adds right after the current entry, in the given order.
    public mutating func insertNext(_ items: [MediaItem]) {
        let new = items.map { Entry(item: $0) }
        if var order = originalOrder {
            let at = currentID.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            order.insert(contentsOf: new.map(\.id), at: at)
            originalOrder = order
        }
        entries.insert(contentsOf: new, at: upcomingStart)
    }

    public mutating func append(_ items: [MediaItem]) {
        let new = items.map { Entry(item: $0) }
        entries += new
        originalOrder? += new.map(\.id)
    }

    /// Removing the current entry makes the following one current. When there is none, nothing is current and playback should stop.
    public mutating func remove(_ id: Entry.ID) {
        guard let at = index(of: id) else { return }
        entries.remove(at: at)
        originalOrder?.removeAll { $0 == id }
        guard id == currentID else { return }
        if at < entries.count { currentID = entries[at].id } else { currentID = repeatMode == .all ? entries.first?.id : nil }
    }

    /// Same meaning as SwiftUI's `onMove`, over `entries`. While shuffled, only the shuffled order changes.
    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.filter(entries.indices.contains)
        let target = min(max(destination, 0), entries.count) - moving.count { $0 < destination }
        let moved = moving.map { entries[$0] }
        for i in moving.reversed() { entries.remove(at: i) }
        entries.insert(contentsOf: moved, at: target)
    }

    /// Same meaning as SwiftUI's `onMove`, over `upcoming`.
    public mutating func moveUpcoming(fromOffsets source: IndexSet, toOffset destination: Int) {
        let start = upcomingStart
        move(fromOffsets: IndexSet(source.map { $0 + start }), toOffset: destination + start)
    }

    public mutating func clearUpcoming() {
        entries.removeSubrange(upcomingStart...)
        let kept = Set(entries.map(\.id))
        originalOrder?.removeAll { !kept.contains($0) }
    }

    public mutating func setShuffled(_ on: Bool) {
        var rng = SystemRandomNumberGenerator()
        setShuffled(on, using: &rng)
    }

    /// Turning shuffle on puts the current entry first and everything else after it in random order.
    /// Turning it off restores the original order. The current entry never changes.
    public mutating func setShuffled(_ on: Bool, using rng: inout some RandomNumberGenerator) {
        guard on != isShuffled else { return }
        if let order = originalOrder {
            let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
            entries.sort { rank[$0.id, default: .max] < rank[$1.id, default: .max] }
            originalOrder = nil
        } else {
            originalOrder = entries.map(\.id)
            entries.shuffle(using: &rng)
            if let at = currentIndex { entries.insert(entries.remove(at: at), at: 0) }
        }
    }

    /// Adds one related item when the queue is about to run out, and returns it.
    /// Skips items already queued, recently played, sensitive, not yet out, or longer than `maxDuration`.
    /// With a limit, items of unknown length (live streams among them) are skipped too.
    @discardableResult
    public mutating func enqueueRelated(from related: [MediaItem], maxDuration: Double?, recentlyPlayed: Set<MediaRef>) -> Entry? {
        guard repeatMode == .off, upNext == nil else { return nil }
        let queued = Set(entries.map(\.item.ref))
        let pick = related.first { item in
            !item.isSensitive && item.kind != .upcoming && !queued.contains(item.ref) && !recentlyPlayed.contains(item.ref)
                && maxDuration.map { (item.duration ?? .infinity) <= $0 } ?? true
        }
        guard let pick else { return nil }
        append([pick])
        return entries.last
    }

    // MARK: Helpers

    private var upcomingStart: Int { currentIndex.map { $0 + 1 } ?? 0 }
    private func index(of id: Entry.ID) -> Int? { entries.firstIndex { $0.id == id } }

    private func neighbour(_ step: Int) -> Entry? {
        guard !entries.isEmpty else { return nil }
        guard let at = currentIndex else { return step > 0 ? entries.first : entries.last }
        let next = at + step
        if entries.indices.contains(next) { return entries[next] }
        return repeatMode == .all ? entries[(next + entries.count) % entries.count] : nil
    }

    private mutating func go(to entry: Entry?) -> Entry? {
        if let entry { currentID = entry.id }
        return entry
    }
}
