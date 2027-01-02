import SkerryLogic
import SkerryModel
import SwiftUI
import UIKit

/// Title, channel and what can be done with the item.
struct PanelHeader: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize
    var item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            titles
            if let channel = item.channel, !channel.name.isEmpty, item.ref.source != .local { channelRow(channel) }
            PanelActions(item: item)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(item.title).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader).accessibilityIdentifier("panel.title")
            // YouTube's own title stays above it, unchanged.
            if let title = player.deArrowTitle {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Title from DeArrow").font(.caption).foregroundStyle(Theme.mark)
                    Text(title).font(.subheadline).foregroundStyle(Theme.text)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("panel.deArrowTitle")
            }
            let details = MediaText.details(item, showsChannel: false)
            if !details.isEmpty { Text(details).font(.meta).foregroundStyle(Theme.secondaryText) }
            if !player.fullVideoLabels.isEmpty {
                let names = player.fullVideoLabels.map(\.displayName).formatted(.list(type: .and))
                Label("Viewers marked the whole video: \(names)", systemImage: "tag").font(.meta).foregroundStyle(Theme.mark)
            }
        }
    }

    private func channelRow(_ channel: ChannelSummary) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout {
            Button { app.go(to: .channel(channel.ref)) } label: { ChannelRow(channel: channel) }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the channel")
                .accessibilityIdentifier("panel.channel")
            FollowButton(channel: channel)
        }
    }
}

/// A row of symbols: playlist, share, download, report and more.
private struct PanelActions: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(DownloadManager.self) private var downloads
    var item: MediaItem
    /// The links to choose from, made when the share button is tapped so that the time stands still.
    @State private var share: Links?

    private struct Links { var plain: URL; var timed: URL?; var time: Double }
    private var isOwnFile: Bool { item.ref.source == .local }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.m) { buttons }
                .font(.title3)
                .foregroundStyle(Theme.text)
                // The symbols, not their tap areas, line up with the text.
                .padding(.leading, -Spacing.s)
            if let share { choices(share) }
        }
        .onChange(of: item.ref) { share = nil }
    }

    @ViewBuilder private var buttons: some View {
        IconButton("Add to playlist", symbol: "text.badge.plus") { app.sheet = .addToPlaylist([item]) }.accessibilityIdentifier("panel.addToPlaylist")
        if app.shareURL(for: item) != nil {
            IconButton("Share", symbol: "square.and.arrow.up", action: toggleShare)
                .accessibilityValue(share == nil ? "" : "Choices are shown below")
                .accessibilityIdentifier("panel.share")
        }
        downloadButton
        if !isOwnFile {
            IconButton("Report", symbol: "exclamationmark.bubble") { app.report(.item(item)) }.accessibilityIdentifier("panel.report")
        }
        PanelMenu("More", symbol: "ellipsis.circle") { more }.accessibilityIdentifier("panel.more")
    }

    /// Only where the publisher or the licence allows a copy, so never for YouTube.
    @ViewBuilder private var downloadButton: some View {
        if downloads.record(for: item.ref) != nil {
            IconButton("Show in downloads", symbol: "arrow.down.circle.fill") { app.go(to: .downloads, in: .library) }.accessibilityIdentifier("panel.download")
        } else if let detail = player.detail, !detail.downloads.isEmpty, item.ref.source.usesNativePlayer {
            IconButton("Download", symbol: "arrow.down.circle") { app.sheet = .download(item) }.accessibilityIdentifier("panel.download")
        }
    }

    @ViewBuilder private var more: some View {
        let isWatched = app.isWatched(item.ref)
        Button(isWatched ? "Mark as not watched" : "Mark as watched", systemImage: isWatched ? "circle" : "checkmark.circle") { app.setWatched(!isWatched, [item]) }
        if let channel = item.channel, app.isSubscribed(to: channel.ref) {
            Button("Options for \(channel.name)…", systemImage: "slider.horizontal.3") { app.sheet = .channelOptions(channel.ref) }
        }
        if let url = item.webURL, !isOwnFile { Button("Open in the browser", systemImage: "safari") { app.openInBrowser(url) } }
        if let channel = item.channel, !isOwnFile {
            Divider()
            Button("Block \(channel.name)", systemImage: "hand.raised", role: .destructive) { app.block(channel) }
        }
    }

    private func toggleShare() {
        guard share == nil, let plain = app.shareURL(for: item) else { share = nil; return }
        let time = player.position
        let timed = player.isLive ? nil : app.shareURL(for: item, at: time)
        share = Links(plain: plain, timed: timed == plain ? nil : timed, time: time)
    }

    private func choices(_ links: Links) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.s) { choiceButtons(links) }
            VStack(alignment: .leading, spacing: Spacing.s) { choiceButtons(links) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel.shareChoices")
    }

    @ViewBuilder private func choiceButtons(_ links: Links) -> some View {
        ShareLink(item: links.plain, subject: Text(item.title)) { Text("Share link") }.buttonStyle(.secondary)
        if let timed = links.timed {
            ShareLink(item: timed, subject: Text(item.title)) { Text("Share from \(Format.duration(links.time))") }.buttonStyle(.secondary)
        }
        Button("Copy link") {
            UIPasteboard.general.url = links.plain
            app.show("Link copied", symbol: "doc.on.doc")
        }
        .buttonStyle(.secondary)
    }
}
