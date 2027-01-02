import Foundation

/// Places timed comments in lanes so that no two ever touch. The whole layout is worked out once, so what is on screen
/// depends only on the player's time: pausing, seeking and changing speed need no extra handling.
/// Build a new layout when the comments, the view width or the settings change.
public struct BulletLayout: Sendable {
    public struct Configuration: Hashable, Sendable {
        /// Width of the view, in points.
        public var width: Double
        /// Lane 0 is at the top.
        public var lanes: Int
        /// Seconds a scrolling bullet takes to cross.
        public var scrollDuration: Double
        /// Seconds a top or bottom bullet stays.
        public var fixedDuration: Double
        /// Smallest distance between two bullets in a lane, in points.
        public var gap: Double
        /// Upper limit on bullets shown at once. Nil for as many as fit.
        public var maxOnScreen: Int?
        public init(width: Double, lanes: Int, scrollDuration: Double = 8, fixedDuration: Double = 5, gap: Double = 16, maxOnScreen: Int? = nil) {
            self.width = width; self.lanes = lanes; self.scrollDuration = scrollDuration; self.fixedDuration = fixedDuration
            self.gap = gap; self.maxOnScreen = maxOnScreen
        }
    }

    public struct Bullet: Identifiable, Hashable, Sendable {
        public var comment: TimedComment
        public var lane: Int
        public var width: Double
        public var start: Double
        /// No longer visible at this time.
        public var end: Double
        public var id: String { comment.id }
    }

    public let configuration: Configuration
    /// Sorted by start. Comments that found no free lane are not here.
    public let bullets: [Bullet]

    /// `measure` returns the drawn width of a comment in points.
    public init(_ comments: [TimedComment], configuration: Configuration, measure: (TimedComment) -> Double) {
        self.configuration = configuration
        let c = configuration
        guard c.width > 0, c.lanes > 0, c.scrollDuration > 0, c.fixedDuration > 0 else { bullets = []; return }
        var placed: [Bullet] = []
        var lanes = Array(repeating: Lane(), count: c.lanes)
        var ends: [Double] = []
        for comment in comments.filter({ $0.time.isFinite }).sorted(by: { ($0.time, $0.id) < ($1.time, $1.id) }) {
            let now = comment.time
            ends.removeAll { $0 <= now }
            if let limit = c.maxOnScreen, ends.count >= limit { continue }
            let width = measure(comment)
            guard width.isFinite, width >= 0 else { continue }
            let scrolls = comment.position == .scrolling
            var bullet = Bullet(comment: comment, lane: 0, width: width, start: now, end: now + (scrolls ? c.scrollDuration : c.fixedDuration))
            let free: (Int) -> Bool = { i in
                if lanes[i].fixedUntil > now { return false }
                guard let ahead = lanes[i].lastScroller, ahead.end > now else { return true }
                return scrolls && Self.canFollow(bullet, ahead, c)
            }
            guard let lane = comment.position == .bottom ? lanes.indices.last(where: free) : lanes.indices.first(where: free) else { continue }
            bullet.lane = lane
            if scrolls { lanes[lane].lastScroller = bullet } else { lanes[lane].fixedUntil = bullet.end }
            placed.append(bullet)
            ends.append(bullet.end)
        }
        bullets = placed
    }

    /// Bullets on screen at `time`, oldest first.
    public func visible(at time: Double) -> [Bullet] {
        var low = 0, high = bullets.count
        while low < high {
            let mid = (low + high) / 2
            if bullets[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        let oldest = time - max(configuration.scrollDuration, configuration.fixedDuration)
        var first = low
        while first > 0, bullets[first - 1].start >= oldest { first -= 1 }
        return bullets[first..<low].filter { time < $0.end }
    }

    /// Left edge of a bullet at `time`, in points from the left edge of the view.
    public func x(of bullet: Bullet, at time: Double) -> Double { Self.x(bullet, time, configuration) }

    private struct Lane {
        var lastScroller: Bullet?
        var fixedUntil = -Double.infinity
    }

    private static func x(_ b: Bullet, _ time: Double, _ c: Configuration) -> Double {
        guard b.comment.position == .scrolling else { return (c.width - b.width) / 2 }
        return c.width - (time - b.start) * (c.width + b.width) / c.scrollDuration
    }

    /// The distance between two scrolling bullets changes at a steady rate, so it is enough to check it when the new one
    /// enters and when the one ahead leaves.
    private static func canFollow(_ new: Bullet, _ ahead: Bullet, _ c: Configuration) -> Bool {
        x(ahead, new.start, c) + ahead.width + c.gap <= c.width && x(new, ahead.end, c) >= c.gap
    }
}
