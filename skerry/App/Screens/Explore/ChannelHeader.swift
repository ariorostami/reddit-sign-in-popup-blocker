import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// The top of a channel: who it is, following it, and playing what is listed below.
struct ChannelHeader: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var width
    var channel: ChannelSummary
    var info: ChannelInfo?
    /// Nil when the channel is not followed.
    var subscription: ChannelSubscription?
    var groupNames: [String]
    /// What is listed below, in its order.
    var items: [MediaItem]
    var sorts: [ChannelSort]
    @Binding var sort: ChannelSort
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner = info?.bannerURL {
                RemoteImage(url: banner) { Theme.surface }.frame(height: width == .regular ? 180 : 104).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.m) {
                name
                description
                FittingRow {
                    following
                    playing
                }
                if limitedByKey { keyNote }
                order
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.m)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var name: some View {
        HStack(spacing: Spacing.m) {
            Avatar(channel: channel, size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(channel.name).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if !facts.isEmpty { Text(facts).font(.meta).foregroundStyle(Theme.secondaryText) }
            }
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let followers = info?.subscriberCount, followers > 0 { parts.append("\(Format.count(followers)) followers") }
        if !groupNames.isEmpty { parts.append("In \(groupNames.formatted(.list(type: .and)))") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var description: some View {
        if let text = info?.descriptionText?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                LinkedText(text, linksTimes: false).font(.subheadline).foregroundStyle(Theme.text).lineLimit(isExpanded ? nil : 3)
                // Short enough to fit in three lines on any screen, unless it has line breaks.
                if text.count > 110 || text.contains(where: \.isNewline) {
                    Button(isExpanded ? "Show less" : "Show more") { isExpanded.toggle() }
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                        .accessibilityLabel(isExpanded ? "Show less of the description" : "Show the whole description")
                }
            }
        }
    }

    private var following: some View {
        HStack(spacing: Spacing.xs) {
            FollowButton(channel: channel)
            if let subscription {
                IconButton(subscription.notify ? "Turn off notifications" : "Turn on notifications", symbol: subscription.notify ? "bell.fill" : "bell") { toggle(subscription) }
                    .foregroundStyle(subscription.notify ? Theme.accent : Theme.text)
                    .accessibilityIdentifier("channel.notify")
                IconButton("Channel options", symbol: "slider.horizontal.3") { app.sheet = .channelOptions(channel.ref) }
                    .foregroundStyle(Theme.text)
                    .accessibilityIdentifier("channel.options")
            }
        }
        .font(.body)
    }

    private var playing: some View {
        HStack(spacing: Spacing.s) {
            Button("Play all", systemImage: "play.fill") { app.startList(items) }.accessibilityIdentifier("channel.playAll")
            Button("Shuffle", systemImage: "shuffle") { app.startList(items, shuffled: true) }.accessibilityIdentifier("channel.shuffle")
        }
        .buttonStyle(.secondary)
        .disabled(items.isEmpty)
    }

    private var order: some View {
        Menu {
            Picker("Sort by", selection: $sort) { ForEach(sorts) { Text($0.title).tag($0) } }
        } label: {
            Label(sort.title, systemImage: "arrow.up.arrow.down")
                .labelStyle(CompactLabelStyle())
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("Sort by, \(sort.title)")
        .accessibilityIdentifier("channel.sort")
    }

    private var limitedByKey: Bool { channel.ref.source == .youtube && !app.hasAPIKey }

    private var keyNote: some View {
        FittingRow {
            Text("Without your own key, YouTube lists only the 15 newest videos.").font(.meta).foregroundStyle(Theme.secondaryText)
            Button("Set up a key", action: app.setUpYouTube).buttonStyle(.secondary)
        }
    }

    private func toggle(_ subscription: ChannelSubscription) {
        Task {
            let turnsOn = !subscription.notify
            switch await app.setNotifications(turnsOn, for: channel.ref) {
            case .done: app.show(turnsOn ? "You'll be told about new items" : "No more notifications from this channel", symbol: turnsOn ? "bell" : "bell.slash")
            case .refused: app.show("Notifications are off for Skerry", symbol: "bell.slash", actionTitle: "Open Settings", action: app.openNotificationSettings)
            case .failed: break
            }
        }
    }
}
