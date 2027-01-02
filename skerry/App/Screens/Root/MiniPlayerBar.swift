import SkerryModel
import SwiftUI

/// What is playing, docked above the tab bar. The waterline along its bottom edge shows how far it is.
struct MiniPlayerBar: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if let item = player.item {
            HStack(spacing: Spacing.m) {
                Button(action: player.expand) {
                    HStack(spacing: Spacing.m) {
                        picture(item)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(1)
                            Text(subtitle(item)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.title), \(subtitle(item))")
                .accessibilityHint("Opens the player")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("miniPlayer")

                if !player.continuesInFullPlayer {
                    Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill", action: player.togglePlay)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .accessibilityIdentifier("miniPlayer.playPause")
                }
                Button("Close the player", systemImage: "xmark", action: player.close)
                    .foregroundStyle(Theme.secondaryText)
                    .frame(width: 44, height: 44)
                    .accessibilityIdentifier("miniPlayer.close")
            }
            .labelStyle(.iconOnly)
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.leading, Spacing.s)
            .frame(minHeight: 60)
            .background(Theme.surface)
            .overlay(alignment: .bottom) { MiniProgress() }
            .clipShape(.rect(cornerRadius: 14))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .frame(maxWidth: 640)
            .padding(.horizontal, Spacing.s)
            .padding(.bottom, Spacing.xs)
            // The bar stays one line high; the full player shows everything at any size.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    /// A playing video stays visible here, which also lets Picture in Picture start when the app is left.
    @ViewBuilder private func picture(_ item: MediaItem) -> some View {
        if player.tier == .native, player.showsVideo, player.presentation == .mini, !player.isFullPlayerVisible {
            PlayerSurface().frame(width: 78, height: 44).clipShape(.rect(cornerRadius: 6))
        } else {
            Artwork(item: item, showsLength: false, progress: 0).frame(width: item.kind == .audio ? 44 : 78, height: 44)
        }
    }

    private func subtitle(_ item: MediaItem) -> String {
        if player.failure != nil { return "Can't play this" }
        if player.continuesInFullPlayer { return "Tap to continue" }
        return item.channel?.name ?? SourceText.name(item.ref)
    }
}

/// On its own, so that only this is redrawn while time passes.
private struct MiniProgress: View {
    @Environment(PlayerModel.self) private var player
    var body: some View { Waterline(progress: player.fraction) }
}
