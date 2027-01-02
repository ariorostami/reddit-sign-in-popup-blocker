import SwiftUI

/// Below the picture in both tiers: title, actions, and tabs for description, chapters, segments, comments, related items and the queue.
/// PLACEHOLDER: shows the title and description only. Keep the name and the init.
struct PlayerDetailPanel: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if let item = player.item {
                    Text(item.title).font(.pageTitle).foregroundStyle(Theme.text)
                    Text(MediaText.details(item)).font(.meta).foregroundStyle(Theme.secondaryText)
                }
                if let detail = player.detail { LinkedText(detail.descriptionText, duration: player.duration).foregroundStyle(Theme.text) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Spacing.l)
        }
    }
}
