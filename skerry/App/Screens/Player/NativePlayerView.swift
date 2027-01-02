import SkerryLogic
import SwiftUI

/// The full player for everything but YouTube.
/// PLACEHOLDER: plays, but the author of the player owns controls, gestures and layout. Keep the name and the init.
struct NativePlayerView: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: Spacing.m) {
            Group {
                if player.showsVideo { PlayerSurface() } else if let item = player.item { Artwork(item: item, showsLength: false).padding(Spacing.xl) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            if let failure = player.failure { ErrorState(failure.text) { player.retry() } }
            HStack(spacing: Spacing.xl) {
                IconButton("Close", symbol: "chevron.down", action: player.minimize).accessibilityIdentifier("player.minimize")
                IconButton("Back", symbol: "gobackward", action: player.skipBackward)
                IconButton(player.isPlaying ? "Pause" : "Play", symbol: player.isPlaying ? "pause.fill" : "play.fill", action: player.togglePlay)
                    .accessibilityIdentifier("player.playPause")
                IconButton("Forward", symbol: "goforward", action: player.skipForward)
            }
            .font(.title2)
            .foregroundStyle(Theme.text)
            Progress()
            PlayerDetailPanel()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.player")
    }

    private struct Progress: View {
        @Environment(PlayerModel.self) private var player
        var body: some View {
            VStack(spacing: Spacing.s) {
                Waterline(progress: player.fraction, marks: Waterline.marks(for: player.segments, duration: player.duration),
                          ticks: Waterline.ticks(for: player.chapters, duration: player.duration))
                Text("\(Format.duration(player.position)) / \(player.duration.map(Format.duration) ?? "")")
                    .font(.clock).foregroundStyle(Theme.secondaryText).accessibilityIdentifier("player.time")
            }
            .padding(.horizontal, Spacing.l)
        }
    }
}
