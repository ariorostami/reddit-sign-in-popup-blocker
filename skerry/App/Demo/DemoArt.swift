#if DEBUG
import UIKit

/// Draws a small seascape per seed, so that lists have varied artwork without shipping images.
enum DemoArt {
    static let scheme = "demo-art"

    static func draw(_ url: URL, pixels: CGFloat) -> UIImage? {
        var random = Seeded(url.absoluteString)
        let isSquare = url.query() != nil
        let size = CGSize(width: pixels, height: isSquare ? pixels : pixels * 9 / 16)
        let skies: [(UInt32, UInt32)] = [(0x1B2D36, 0x6F9CA3), (0xD9A514, 0xF3E3B0), (0x2F7F86, 0xBFDAD6), (0x5A4A66, 0xE0A98F), (0x24404F, 0xC9D6D2), (0xB4473A, 0xF0C9A0)]
        let sky = skies[random.next(skies.count)]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            let colors = [UIColor(hex: sky.0).cgColor, UIColor(hex: sky.1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.7), options: .drawsAfterEndLocation)
            }
            let sun = size.height * (0.08 + random.fraction() * 0.1)
            c.setFillColor(UIColor(hex: 0xFBFCFA).withAlphaComponent(0.85).cgColor)
            c.fillEllipse(in: CGRect(x: size.width * random.fraction() * 0.8, y: size.height * (0.1 + random.fraction() * 0.2), width: sun * 2, height: sun * 2))
            // The island.
            let center = size.width * (0.25 + random.fraction() * 0.5), reach = size.width * (0.15 + random.fraction() * 0.25)
            c.setFillColor(UIColor(hex: 0x0E1B22).cgColor)
            c.move(to: CGPoint(x: center - reach, y: size.height * 0.68))
            for step in 1..<6 {
                let x = center - reach + reach * 2 * CGFloat(step) / 6
                c.addLine(to: CGPoint(x: x, y: size.height * (0.62 - random.fraction() * 0.3 * (1 - abs(CGFloat(step) - 3) / 3.5))))
            }
            c.addLine(to: CGPoint(x: center + reach, y: size.height * 0.68))
            c.fillPath()
            for (i, hex) in ([0x2F7F86, 0x24656D, 0x1B4B54] as [UInt32]).enumerated() {
                let top = size.height * (0.64 + CGFloat(i) * 0.12), phase = random.fraction() * 6
                c.setFillColor(UIColor(hex: hex).cgColor)
                c.move(to: CGPoint(x: 0, y: size.height))
                for step in 0...24 {
                    let x = size.width * CGFloat(step) / 24
                    c.addLine(to: CGPoint(x: x, y: top + sin(CGFloat(step) / 2.6 + phase) * size.height * 0.018))
                }
                c.addLine(to: CGPoint(x: size.width, y: size.height))
                c.fillPath()
            }
        }
    }

    private struct Seeded {
        private var state: UInt64
        init(_ text: String) { state = text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 } }
        mutating func fraction() -> CGFloat {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            return CGFloat(state % 10_000) / 10_000
        }
        mutating func next(_ count: Int) -> Int { Int(fraction() * CGFloat(count)) % count }
    }
}
#endif
