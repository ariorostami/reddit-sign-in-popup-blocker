import Foundation
import Synchronization

/// Which part of the library changed. Listeners reload what they show.
public enum LibraryChange: Hashable, Sendable, CaseIterable {
    case subscriptions, feed, playlists, history, downloads
    /// Blocked channels and authors, filter rules and the user's own skip segments.
    case filters
    case positions
}

/// Sends each change to every open stream.
final class ChangeBroadcaster: Sendable {
    private let listeners = Mutex<[UUID: AsyncStream<LibraryChange>.Continuation]>([:])

    func stream() -> AsyncStream<LibraryChange> {
        // Unbounded: dropping an event would leave a screen stale, and an event is one byte.
        let (stream, continuation) = AsyncStream.makeStream(of: LibraryChange.self)
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            _ = self?.listeners.withLock { $0.removeValue(forKey: id) }
        }
        listeners.withLock { $0[id] = continuation }
        return stream
    }

    func send(_ changes: [LibraryChange]) {
        let open = listeners.withLock { Array($0.values) }
        for listener in open { for change in changes { listener.yield(change) } }
    }

    deinit {
        // Taken out of the lock first: finishing calls `onTermination`, which takes the lock.
        let open = listeners.withLock { Array($0.values) }
        for listener in open { listener.finish() }
    }
}
