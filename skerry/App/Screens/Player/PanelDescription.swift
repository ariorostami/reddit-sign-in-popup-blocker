import SkerryModel
import SkerrySources
import SwiftUI

/// What the source says about the item: numbers, description, tags, licence, and credit for data from elsewhere.
struct PanelDescription: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var item: MediaItem

    private var words: String {
        if let text = player.detail?.descriptionText, !text.isEmpty { return text }
        return item.summary ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            if !facts.isEmpty { Text(facts).font(.subheadline).foregroundStyle(Theme.secondaryText).accessibilityIdentifier("panel.facts") }
            if !words.isEmpty {
                LinkedText(words, duration: player.duration).font(.body).foregroundStyle(Theme.text).textSelection(.enabled)
            }
            state
            if let tags = player.detail?.tags, !tags.isEmpty { PanelTags(tags: tags, source: item.ref.source) }
            licence
            origin
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Spacing.s)
    }

    private var facts: String {
        var parts: [String] = []
        if let date = item.publishedAt, item.kind != .upcoming { parts.append("Published \(date.formatted(date: .long, time: .omitted))") }
        if let views = item.viewCount, views > 0 { parts.append(panelCount(views, "view")) }
        if let likes = player.detail?.likeCount { parts.append(panelCount(likes, "like")) }
        if let dislikes = player.detail?.dislikeCount { parts.append(panelCount(dislikes, "dislike")) }
        if let estimate = player.dislikeEstimate { parts.append("\(panelCount(estimate.dislikes, "dislike")) (estimated)") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var state: some View {
        if player.detail == nil, player.isLoadingDetail {
            LoadingState(label: "Loading details")
        } else if let error = player.detailError, player.failure == nil {
            ErrorState(error) { player.reloadDetail() }
        } else if words.isEmpty, item.ref.source == .youtube, !app.hasAPIKey {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text("YouTube gives descriptions, like counts and comments only to apps with an API key. You can add your own; it's free.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
                Button("Add a key") { app.go(to: .settings(.youTube), in: .settings) }.buttonStyle(.secondary)
            }
        } else if words.isEmpty, player.detail != nil {
            Text("No description.").font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
    }

    @ViewBuilder private var licence: some View {
        if let name = player.detail?.licenseName {
            VStack(alignment: .leading, spacing: 0) {
                Text("Licence").font(.meta).foregroundStyle(Theme.secondaryText).accessibilityHidden(player.detail?.licenseURL != nil)
                if let url = player.detail?.licenseURL {
                    Button { app.openInBrowser(url) } label: { Text(name).frame(minHeight: 44).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .font(.subheadline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityLabel("Licence: \(name)")
                } else {
                    Text(name).font(.subheadline).foregroundStyle(Theme.text)
                }
            }
        }
    }

    private var origin: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("From \(SourceText.name(item.ref))").font(.meta).foregroundStyle(Theme.secondaryText)
            if player.dislikeEstimate != nil { credit(DislikeClient.attribution) }
            if player.deArrowTitle != nil { credit("\(DeArrowClient.attribution) (\(SponsorBlockClient.licenseName))") }
        }
    }

    private func credit(_ text: String) -> some View { LinkedText(text).font(.meta).foregroundStyle(Theme.secondaryText) }
}

/// Tags in one line that scrolls sideways. Each searches the same source.
private struct PanelTags: View {
    @Environment(AppModel.self) private var app
    var tags: [String]
    var source: SourceID

    var body: some View {
        var seen: Set<String> = []
        let unique = tags.filter { seen.insert($0).inserted }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Spacing.s) {
                ForEach(unique, id: \.self) { tag in
                    Button(tag) { app.go(to: .search(text: tag, source: source), in: .explore) }
                        .buttonStyle(.secondary)
                        .accessibilityHint("Searches for this tag")
                }
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tags")
    }
}
