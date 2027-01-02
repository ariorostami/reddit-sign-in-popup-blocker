import SwiftUI

/// The full player for YouTube: the official player on top with nothing over it, Skerry's own controls below.
/// PLACEHOLDER: plays, but the author of the player owns controls and layout. Keep the name and the init.
struct YouTubePlayerScreen: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: Spacing.m) {
            PlayerSurface().aspectRatio(16 / 9, contentMode: .fit).frame(minWidth: 200, minHeight: 200)
            if let failure = player.failure {
                ErrorState(failure.text) { player.retry() }
                if failure.offersYouTube { Button("Open in YouTube", action: player.openOnYouTube).buttonStyle(.secondary) }
            }
            Button("Close", systemImage: "chevron.down", action: player.minimize)
                .labelStyle(.iconOnly)
                .font(.title2)
                .foregroundStyle(Theme.text)
                .frame(minHeight: 44)
                .accessibilityIdentifier("player.minimize")
            PlayerDetailPanel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.youTubePlayer")
    }
}
