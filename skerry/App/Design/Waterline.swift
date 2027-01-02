import SkerryLogic
import SkerryModel
import SwiftUI

/// Skerry's signature: a thin line that fills with lichen as something is watched. It lies along the bottom of artwork,
/// the mini player and the player's own progress bar. Segments and chapters are drawn on the same line.
struct Waterline: View {
    struct Mark: Hashable {
        /// 0...1 along the line.
        var start: Double
        var end: Double
        var color: Color
    }

    /// 0...1. Nil draws only the track and the marks.
    var progress: Double?
    var marks: [Mark] = []
    /// Places of chapter starts, 0...1.
    var ticks: [Double] = []
    var height: CGFloat = 3
    /// Off on artwork, where an empty track would only be noise.
    var showsTrack = true

    var body: some View {
        Canvas { context, size in
            func bar(_ from: Double, _ to: Double) -> Path {
                let x = size.width * min(max(from, 0), 1)
                return Path(CGRect(x: x, y: 0, width: max(size.width * min(max(to, 0), 1) - x, 0), height: size.height))
            }
            if showsTrack { context.fill(bar(0, 1), with: .color(Theme.hairline)) }
            if let progress { context.fill(bar(0, progress), with: .color(Theme.lichen)) }
            for mark in marks {
                // Never thinner than a point and a half, so that short segments stay visible.
                let least = 1.5 / max(size.width, 1)
                context.fill(bar(mark.start, max(mark.end, mark.start + least)), with: .color(mark.color))
            }
            for tick in ticks where tick > 0.002 && tick < 0.998 {
                context.fill(Path(CGRect(x: size.width * tick - 1, y: 0, width: 2, height: size.height)), with: .color(Theme.background))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// Marks for an item's segments.
    static func marks(for segments: [SkipSegment], duration: Double?) -> [Mark] {
        guard let duration, duration > 0 else { return [] }
        return segments.map { Mark(start: $0.start / duration, end: $0.end / duration, color: color(for: $0.category)) }
    }

    static func ticks(for chapters: [Chapter], duration: Double?) -> [Double] {
        guard let duration, duration > 0 else { return [] }
        return chapters.map { $0.start / duration }
    }

    static func color(for category: SkipCategory) -> Color {
        switch category {
        case .custom: Theme.kelp
        case .highlight: Theme.paper
        default: Theme.tide
        }
    }
}
