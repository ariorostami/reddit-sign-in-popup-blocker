import Foundation

/// Raw values are SponsorBlock's category names, except `custom`, which is for segments the user marks.
public enum SkipCategory: String, Codable, Sendable, CaseIterable, Hashable, CodingKeyRepresentable {
    case sponsor, selfpromo, interaction, intro, outro, preview, hook, filler
    case offTopicMusic = "music_offtopic"
    case exclusiveAccess = "exclusive_access"
    case highlight = "poi_highlight"
    case custom

    public var displayName: String {
        switch self {
        case .sponsor: "Sponsor"
        case .selfpromo: "Self-promotion"
        case .interaction: "Like and subscribe reminder"
        case .intro: "Intro"
        case .outro: "Outro"
        case .preview: "Preview or recap"
        case .hook: "Hook"
        case .filler: "Filler"
        case .offTopicMusic: "Non-music part"
        case .exclusiveAccess: "Exclusive access"
        case .highlight: "Highlight"
        case .custom: "My segments"
        }
    }
}

public enum SkipAction: String, Codable, Sendable, CaseIterable, Hashable {
    case skip, mute
    /// Labels the whole video. Never acted on.
    case full
    /// A single moment worth jumping to.
    case poi
}

public enum SkipSource: String, Codable, Sendable, CaseIterable, Hashable { case community, user, trim }

public enum SkipMode: String, Codable, Sendable, CaseIterable, Hashable {
    case off
    /// Drawn on the progress bar only.
    case showOnly
    case button, automatic
}

public struct SkipSegment: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var start: Double
    public var end: Double
    public var category: SkipCategory
    public var action: SkipAction
    public var source: SkipSource
    /// Length of the video when the segment was submitted. Nil or 0 when unknown.
    public var videoDuration: Double?
    public init(id: String = UUID().uuidString, start: Double, end: Double, category: SkipCategory, action: SkipAction = .skip,
                source: SkipSource, videoDuration: Double? = nil) {
        self.id = id; self.start = start; self.end = end; self.category = category; self.action = action
        self.source = source; self.videoDuration = videoDuration
    }
}

/// Seconds to leave out at both ends of every episode of a show.
public struct Trim: Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double
    public init(start: Double = 0, end: Double = 0) {
        self.start = start.isFinite ? max(start, 0) : 0
        self.end = end.isFinite ? max(end, 0) : 0
    }
    /// A trim that would leave nothing to play does not apply. An unknown duration keeps it.
    func applying(to duration: Double?) -> Trim {
        let usable = Trim(start: start, end: end) // decoding and assignment skip the checks in `init`
        guard let duration = known(duration), usable.start + usable.end >= duration else { return usable }
        return Trim()
    }
}

/// Players report 0, NaN or infinity for an item that has not loaded or has no end. None of those is a length to compare with.
func known(_ duration: Double?) -> Double? { duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } }

/// One or more overlapping segments that are skipped together.
public struct SkipSpan: Hashable, Sendable {
    public var start: Double
    public var end: Double
    public var segments: [SkipSegment]
    public init(start: Double, end: Double, segments: [SkipSegment]) { self.start = start; self.end = end; self.segments = segments }
}

/// Decides when to skip. Call `decide` on every time update and `userSeeked` on every seek the user makes.
/// Seeks that carry out a skip are not user seeks.
public struct SkipEngine: Sendable {
    public enum Decision: Hashable, Sendable {
        case none
        /// Show a skip button for as long as this is returned. On tap, call `acceptOffer` and seek to its result.
        case offer(SkipSpan)
        /// Seek now. Returned once per pass over the span.
        case skip(to: Double, span: SkipSpan)
    }

    /// Set when the player learns it; community segments made for another cut of the video then drop out.
    /// 0, NaN and infinity count as not known.
    public var duration: Double? { didSet { if duration != oldValue { rebuild() } } }
    /// Seconds skipped so far, less anything the user went back to.
    public private(set) var timeSaved: Double = 0
    /// Segments to draw on the progress bar: everything not off, stale or malformed.
    public private(set) var visibleSegments: [SkipSegment] = []
    /// Where "jump to highlight" goes.
    public private(set) var highlight: Double?

    private let segments: [SkipSegment]
    private let modes: [SkipCategory: SkipMode]
    private let trim: Trim
    private var automatic: [SkipSpan] = []
    private var offered: [SkipSpan] = []
    /// Skipped, but the player may not have arrived yet. Without this a seek that lands early would skip again forever.
    private var inFlight: SkipSpan?
    private var rewoundInto: SkipSpan?
    private var taken: [(span: SkipSpan, saved: Double)] = []

    /// A skip this close to the end of a span is not worth a seek.
    private static let tail = 0.3
    private static let mergeGap = 0.5
    private static let staleTolerance = 2.0
    /// A seek lands at most about this early. Further back, the item was started again.
    private static let earlyLanding = 10.0

    /// Categories missing from `modes` are off. Trims always skip automatically.
    public init(segments: [SkipSegment], modes: [SkipCategory: SkipMode], trim: Trim = Trim(), duration: Double? = nil) {
        self.segments = segments; self.modes = modes; self.trim = trim; self.duration = duration
        rebuild()
    }

    public mutating func decide(at time: Double) -> Decision {
        if let span = inFlight {
            guard time >= span.end - Self.tail || time < span.start - Self.earlyLanding else { return .none }
            inFlight = nil
        }
        if let span = rewoundInto {
            if time >= span.end - Self.tail { rewoundInto = nil } else { return time >= span.start ? .offer(span) : .none }
        }
        if let span = Self.span(in: automatic, at: time) {
            record(span, from: time)
            return .skip(to: span.end, span: span)
        }
        return Self.span(in: offered, at: time).map(Decision.offer) ?? .none
    }

    /// The user tapped the skip button. Returns where to seek, or nil when there is nothing to skip any more.
    public mutating func acceptOffer(at time: Double) -> Double? {
        guard let span = Self.span(in: rewoundInto.map { [$0] } ?? offered, at: time) else { return nil }
        rewoundInto = nil
        record(span, from: time)
        return span.end
    }

    /// Going back into an automatic span plays it, with a button in case it was a mistake. "Undo" after a skip is
    /// `userSeeked(from: span.end, to: span.start)`.
    public mutating func userSeeked(from: Double, to: Double) {
        inFlight = nil
        let playing = rewoundInto
        rewoundInto = nil
        guard to < from else {
            // Moving on inside the same span is still watching it.
            if let playing, to >= playing.start, to < playing.end { rewoundInto = playing }
            return
        }
        rewoundInto = Self.span(in: automatic, at: to)
        if let i = taken.lastIndex(where: { to >= $0.span.start && to < $0.span.end }) {
            timeSaved -= min(taken[i].saved, taken[i].span.end - to)
            taken.remove(at: i)
        }
    }

    /// The same item starts again from the beginning (repeat one).
    public mutating func restart() { inFlight = nil; rewoundInto = nil; taken = [] }

    /// True inside a mute segment whose category is automatic.
    public func isMuted(at time: Double) -> Bool {
        visibleSegments.contains { $0.action == .mute && mode($0) == .automatic && time >= $0.start && time < $0.end }
    }

    private mutating func record(_ span: SkipSpan, from time: Double) {
        inFlight = span
        taken.append((span, span.end - time))
        timeSaved += span.end - time
    }

    private func mode(_ segment: SkipSegment) -> SkipMode { segment.source == .trim ? .automatic : modes[segment.category] ?? .off }

    private mutating func rebuild() {
        let active = segments.filter { mode($0) != .off && !isStale($0) }
        let length = known(duration) ?? .infinity
        highlight = active.first { $0.action == .poi && $0.start.isFinite && $0.start >= 0 && $0.start < length }?.start
        visibleSegments = (active + trimSegments())
            .filter { ($0.action == .skip || $0.action == .mute) && $0.start.isFinite && $0.end.isFinite }
            .map { var s = $0; s.start = max(s.start, 0); s.end = min(s.end, length); return s }
            .filter { $0.end > $0.start }
            .sorted { ($0.start, $0.end, $0.id) < ($1.start, $1.end, $1.id) }
        let skips = visibleSegments.filter { $0.action == .skip }
        automatic = Self.merge(skips.filter { mode($0) == .automatic })
        offered = Self.merge(skips.filter { mode($0) == .button })
    }

    private func isStale(_ segment: SkipSegment) -> Bool {
        guard segment.source == .community, let duration = known(duration), let submitted = segment.videoDuration, submitted > 0 else { return false }
        return abs(submitted - duration) > Self.staleTolerance
    }

    private func trimSegments() -> [SkipSegment] {
        let t = trim.applying(to: duration)
        var out: [SkipSegment] = []
        if t.start > 0 { out.append(SkipSegment(id: "trim-start", start: 0, end: t.start, category: .custom, source: .trim)) }
        if t.end > 0, let duration = known(duration) {
            out.append(SkipSegment(id: "trim-end", start: duration - t.end, end: duration, category: .custom, source: .trim))
        }
        return out
    }

    private static func merge(_ sorted: [SkipSegment]) -> [SkipSpan] {
        var out: [SkipSpan] = []
        for s in sorted {
            if let last = out.indices.last, s.start <= out[last].end + mergeGap {
                out[last].end = max(out[last].end, s.end)
                out[last].segments.append(s)
            } else {
                out.append(SkipSpan(start: s.start, end: s.end, segments: [s]))
            }
        }
        return out
    }

    private static func span(in spans: [SkipSpan], at time: Double) -> SkipSpan? {
        spans.first { time >= $0.start && time < $0.end - tail }
    }
}
