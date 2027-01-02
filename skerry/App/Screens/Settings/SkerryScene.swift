import SwiftUI

/// The island Skerry is named after, drawn above its waterline. Stands in for video in previews and opens the onboarding.
/// It is always night here, so that subtitles and comments look the way they do over a film.
struct SkerryScene: View {
    /// How much of the waterline is filled, 0...1.
    var progress: Double = 0.35

    var body: some View {
        Canvas { context, size in
            let water = size.height * 0.72
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [Theme.deep, Theme.slate]), startPoint: .zero, endPoint: CGPoint(x: 0, y: water)))
            context.fill(Self.island(width: size.width, water: water, height: size.height * 0.3, center: 0.62, spread: 0.3), with: .color(Color(hex: 0x38505B)))
            context.fill(Self.island(width: size.width, water: water, height: size.height * 0.1, center: 0.22, spread: 0.12), with: .color(Color(hex: 0x2B404A)))
            context.fill(Path(CGRect(x: 0, y: water, width: size.width, height: size.height - water)), with: .color(Theme.deep))
            context.fill(Path(CGRect(x: 0, y: water, width: size.width, height: 3)), with: .color(Color(hex: 0x38505B)))
            context.fill(Path(CGRect(x: 0, y: water, width: size.width * min(max(progress, 0), 1), height: 3)), with: .color(Theme.lichen))
        }
        .accessibilityHidden(true)
    }

    /// A low hump with a shoulder. `center` and `spread` are shares of the width.
    private static func island(width: CGFloat, water: CGFloat, height: CGFloat, center: CGFloat, spread: CGFloat) -> Path {
        let left = width * (center - spread), right = width * (center + spread), span = right - left
        var path = Path()
        path.move(to: CGPoint(x: left, y: water))
        path.addCurve(to: CGPoint(x: left + span * 0.42, y: water - height), control1: CGPoint(x: left + span * 0.14, y: water - height * 0.15),
                      control2: CGPoint(x: left + span * 0.24, y: water - height))
        path.addCurve(to: CGPoint(x: left + span * 0.74, y: water - height * 0.55), control1: CGPoint(x: left + span * 0.56, y: water - height),
                      control2: CGPoint(x: left + span * 0.62, y: water - height * 0.55))
        path.addCurve(to: CGPoint(x: right, y: water), control1: CGPoint(x: left + span * 0.86, y: water - height * 0.55),
                      control2: CGPoint(x: left + span * 0.92, y: water - height * 0.1))
        path.closeSubpath()
        return path
    }
}
