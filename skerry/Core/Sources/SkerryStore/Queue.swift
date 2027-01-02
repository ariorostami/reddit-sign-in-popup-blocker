import Foundation
import SkerryModel

public struct SavedQueue: Hashable, Sendable {
    public var items: [MediaItem]
    public var currentIndex: Int?
    public init(items: [MediaItem] = [], currentIndex: Int? = nil) { self.items = items; self.currentIndex = currentIndex }
}

extension LibraryStore {
    /// Replaces the saved queue. Sends no change: the player owns the queue, and this copy is for the next launch.
    public func saveQueue(_ queue: SavedQueue) throws {
        try write { try put(queue) }
    }

    func put(_ queue: SavedQueue) throws {
        try db.run("DELETE FROM queue_item")
        for (i, item) in queue.items.enumerated() {
            try db.run("INSERT INTO queue_item VALUES (?, ?, ?)", i, try upsert(item), i == queue.currentIndex)
        }
    }

    /// Sensitive items are always left out.
    public func loadQueue() throws -> SavedQueue {
        let rows = try db.query("""
            SELECT \(mediaColumns), q.is_current FROM queue_item q JOIN media m ON m.id = q.media_id WHERE m.sensitive = 0 ORDER BY q.sort_order
            """) { (try mediaItem($0), $0.bool(mediaWidth)) }
        return SavedQueue(items: rows.map(\.0), currentIndex: rows.firstIndex(where: \.1))
    }
}
