import Foundation
import SkerryModel

/// When to ask for a channel's feed again.
///
/// YouTube's feeds return 404 and 5xx for healthy channels, sometimes for hours, so no outcome ever means
/// "this channel is gone": keep the cached items and the subscription, and show when it last worked.
public struct YouTubeFeedHealth: Hashable, Codable, Sendable {
    public enum Outcome: Hashable, Sendable {
        case success
        case notFound
        case serverError
        case busy(retryAfter: Double?)

        /// Nil when the error says nothing about the feed (offline, cancelled); leave the schedule as it was.
        public init?(error: any Error) {
            switch error as? SourceError {
            case .notFound: self = .notFound
            case .rateLimited(let retryAfter): self = .busy(retryAfter: retryAfter)
            case .http, .badData: self = .serverError
            default: return nil
            }
        }
    }

    public static let retryDelay: TimeInterval = 15 * 60

    /// In a row, since the last success.
    public var failures: Int
    /// Nil: check whenever convenient.
    public var nextCheck: Date?
    public init(failures: Int = 0, nextCheck: Date? = nil) { self.failures = failures; self.nextCheck = nextCheck }

    /// One retry after 15 minutes (feeds are cached that long), then the normal interval. Never longer, except for Retry-After.
    public func recording(_ outcome: Outcome, now: Date, interval: TimeInterval) -> YouTubeFeedHealth {
        if outcome == .success { return YouTubeFeedHealth(failures: 0, nextCheck: now + interval) }
        var delay = failures == 0 ? Self.retryDelay : interval
        if case .busy(let retryAfter?) = outcome, retryAfter > delay { delay = min(retryAfter, 24 * 3600) }
        return YouTubeFeedHealth(failures: failures + 1, nextCheck: now + delay)
    }
}
