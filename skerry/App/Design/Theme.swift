import SwiftUI
import UIKit

/// Skerry's colours and measures. Every colour adapts to light, dark and true black by itself.
/// Use these instead of system colours; the accent marks what is active or watched and nothing else.
@MainActor
enum Theme {
    @Observable
    final class Mode { var usesTrueBlack = false }
    private static let mode = Mode()
    /// Set by `AppModel` from the appearance setting. Views that use a colour follow along.
    static var usesTrueBlack: Bool {
        get { mode.usesTrueBlack }
        set { if mode.usesTrueBlack != newValue { mode.usesTrueBlack = newValue } }
    }

    // The palette of DESIGN.md.
    static let deep = Color(hex: 0x0E1B22)
    static let slate = Color(hex: 0x1B2D36)
    static let foam = Color(hex: 0xEEF3F1)
    static let paper = Color(hex: 0xFBFCFA)
    static let lichen = Color(hex: 0xD9A514)
    static let tide = Color(hex: 0x2F7F86)
    static let kelp = Color(hex: 0xB4473A)

    // Roles. Prefer these.
    /// Behind everything.
    static var background: Color { adaptive(light: 0xFBFCFA, dark: 0x0E1B22, black: 0x000000) }
    /// Bars, chips and controls that lie on the background.
    static var surface: Color { adaptive(light: 0xEEF3F1, dark: 0x1B2D36, black: 0x141F25) }
    static var text: Color { adaptive(light: 0x0E1B22, dark: 0xEEF3F1, black: 0xEEF3F1) }
    static var secondaryText: Color { adaptive(light: 0x4C5F68, dark: 0xA9BBC1, black: 0xA9BBC1) }
    static var hairline: Color { adaptive(light: 0xD5DEDC, dark: 0x2B404A, black: 0x25333A) }
    /// For text, symbols and buttons. Readable on `background` and `surface`.
    static var accent: Color { adaptive(light: 0x8A6500, dark: 0xD9A514, black: 0xD9A514) }
    /// Text on a lichen fill.
    static let onAccent = Color(hex: 0x0E1B22)
    /// Secondary marks such as chapters and community segments, as text or symbol.
    static var mark: Color { adaptive(light: 0x2F7F86, dark: 0x63B3BA, black: 0x63B3BA) }
    /// Destructive actions and live items, as text or symbol.
    static var alert: Color { adaptive(light: 0xB4473A, dark: 0xE58A7D, black: 0xE58A7D) }

    private static func adaptive(light: UInt32, dark: UInt32, black: UInt32) -> Color {
        adaptive(day: UIColor(hex: light), night: UIColor(hex: mode.usesTrueBlack ? black : dark))
    }
    /// SwiftUI also asks for colours on its rendering thread, so the closure must not belong to the main actor.
    private nonisolated static func adaptive(day: UIColor, night: UIColor) -> Color {
        Color(uiColor: UIColor { @Sendable traits in traits.userInterfaceStyle == .dark ? night : day })
    }

    static let artworkRadius: CGFloat = 10

    /// Titles in navigation bars use the serif face too. Call once at launch.
    static func styleNavigationBars() {
        func serif(_ style: UIFont.TextStyle) -> UIFont {
            let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: style)
            let traits = [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]
            let face = (base.withDesign(.serif) ?? base).addingAttributes([.traits: traits])
            return UIFont(descriptor: face, size: 0)
        }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: serif(.largeTitle)]
        UINavigationBar.appearance().titleTextAttributes = [.font: serif(.headline)]
    }
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 40
}

extension Font {
    /// The name of a screen or of what is playing.
    static let pageTitle = Font.system(.title2, design: .serif, weight: .semibold)
    /// A heading inside a screen.
    static let sectionTitle = Font.system(.title3, design: .serif, weight: .semibold)
    /// The title of an item in a list.
    static let itemTitle = Font.system(.callout, design: .serif, weight: .semibold)
    /// Channel, age, length.
    static let meta = Font.footnote
    /// Clock times that change while they are shown.
    static let clock = Font.footnote.monospacedDigit()
}

extension UIColor {
    nonisolated convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    nonisolated init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
    /// "#rrggbb", as SponsorBlock writes its colours. Nil for anything else.
    nonisolated init?(hex text: String) {
        guard text.hasPrefix("#"), text.count == 7, let value = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.init(hex: value)
    }
}

extension View {
    /// The background of a whole screen. Also makes lists and forms see-through so that it shows.
    func screenBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
    }
}

/// Symbol and words close together. A `List` gives symbols a wide column of their own, which leaves a button in a row too little room for its words.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.s) {
            configuration.icon.accessibilityHidden(true)
            configuration.title
        }
    }
}

/// A filled lichen button for the one main action of a screen.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(CompactLabelStyle())
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, Spacing.xl)
            .frame(minHeight: 48)
            .background(Theme.lichen, in: .rect(cornerRadius: 12))
            .opacity(isEnabled ? configuration.isPressed ? 0.7 : 1 : 0.4)
    }
}

/// A quiet button on a tinted ground.
struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(CompactLabelStyle())
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: 44)
            .background(Theme.surface, in: .rect(cornerRadius: 12))
            .opacity(isEnabled ? configuration.isPressed ? 0.6 : 1 : 0.4)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle { static var primary: PrimaryButtonStyle { .init() } }
extension ButtonStyle where Self == SecondaryButtonStyle { static var secondary: SecondaryButtonStyle { .init() } }
