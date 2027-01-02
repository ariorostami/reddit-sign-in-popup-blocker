import Foundation

/// Stops playback after a while or when the current item ends. The caller passes the time in, and the seconds left
/// in the current item, which only `endOfItem` uses.
public struct SleepTimer: Hashable, Codable, Sendable {
    private static let fade = 10.0
    /// Nil means at the end of the current item.
    public private(set) var deadline: Date?

    public init(after seconds: Double, now: Date) { deadline = now.addingTimeInterval(seconds) }
    private init() {}
    public static let endOfItem = SleepTimer()

    /// Seconds left. Nil when waiting for the end of an item of unknown length.
    public func remaining(now: Date, itemRemaining: Double? = nil) -> Double? {
        (deadline.map { $0.timeIntervalSince(now) } ?? itemRemaining.flatMap { $0.isFinite ? $0 : nil }).map { max($0, 0) }
    }

    /// When the item ends before this was polled, the caller should also stop on its own end-of-item event if `deadline` is nil.
    public func isFinished(now: Date, itemRemaining: Double? = nil) -> Bool {
        remaining(now: now, itemRemaining: itemRemaining).map { $0 <= 0 } ?? false
    }

    /// Multiply the player's volume by this: 1 until the last ten seconds, then down to 0.
    public func volume(now: Date, itemRemaining: Double? = nil) -> Double {
        remaining(now: now, itemRemaining: itemRemaining).map { min($0 / Self.fade, 1) } ?? 1
    }

    /// Adds time to what is left. An end-of-item timer becomes a timed one.
    public mutating func extend(by seconds: Double, now: Date, itemRemaining: Double? = nil) {
        deadline = now.addingTimeInterval((remaining(now: now, itemRemaining: itemRemaining) ?? 0) + seconds)
    }
}
