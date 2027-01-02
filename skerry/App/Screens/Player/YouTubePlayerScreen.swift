import SkerryModel
import SwiftUI

/// The full player for YouTube: the official player on top with nothing over it, Skerry's own controls below.
/// On a wide screen the panel moves next to the picture.
struct YouTubePlayerScreen: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    /// YouTube's terms ask for a player of at least 200 x 200 points.
    private static let least: CGFloat = 200

    var body: some View {
        GeometryReader { geometry in
            let inset = geometry.safeAreaInsets
            // With the insets, so that the keyboard, which is one of them, changes nothing here.
            let height = geometry.size.height + inset.top + inset.bottom
            let isWide = geometry.size.width > height && geometry.size.width >= 560
            let column = isWide ? geometry.size.width - min(max(geometry.size.width * 0.36, 280), 420) : geometry.size.width
            let isTyping = inset.bottom > 120
            // A new container would take the player out of the window for a moment and pause it. An `AnyLayout` keeps it.
            let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                VStack(spacing: 0) {
                    PlayerSurface().frame(width: max(column, Self.least), height: pictureHeight(width: column, available: height))
                    if isWide { ScrollView { controls } } else if !typeSize.isAccessibilitySize, !isTyping { controls }
                }
                .frame(width: column)
                PlayerDetailPanel(showsYouTubeControls: !isWide && typeSize.isAccessibilitySize)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { player.minimize() }
        .accessibilityIdentifier("screen.youTubePlayer")
    }

    private var controls: some View {
        YouTubeControls()
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.xs)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
    }

    /// 16:9, or taller for a Short. Never so tall that the rest of the screen is lost.
    private func pictureHeight(width: CGFloat, available: CGFloat) -> CGFloat {
        let isTall = player.item?.kind == .short
        let height = isTall ? min(width * 16 / 9, available * 0.5) : min(width * 9 / 16, available * 0.65)
        return max(height.rounded(), Self.least)
    }
}
