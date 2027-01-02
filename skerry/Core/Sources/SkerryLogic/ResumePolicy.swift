import Foundation

/// Where playback starts, and when an item counts as finished.
public enum ResumePolicy {
    /// `explicit` comes from a link or a tapped timestamp and beats everything else, unless it lies outside the item.
    public static func start(saved: Double?, duration: Double?, explicit: Double? = nil, resumeEnabled: Bool = true, trim: Trim = Trim()) -> Double {
        if let explicit, explicit.isFinite, explicit >= 0, known(duration).map({ explicit < $0 }) ?? true { return explicit }
        let beginning = trim.applying(to: duration).start
        guard resumeEnabled, let saved, saved.isFinite, saved >= 5, !isFinished(at: saved, duration: duration, trim: trim) else { return beginning }
        return max(saved, beginning)
    }

    /// True in the last 5% of the item, and at most its last 30 seconds, not counting a trimmed end. Use it to mark items as watched.
    public static func isFinished(at position: Double, duration: Double?, trim: Trim = Trim()) -> Bool {
        guard let duration = known(duration) else { return false }
        let end = duration - trim.applying(to: duration).end
        return position >= end - min(30, end * 0.05)
    }
}
