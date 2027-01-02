import SkerryLogic
import SkerryModel
import SwiftUI

/// The line under a title: channel, age, views, length. Also the words VoiceOver reads for an item.
enum MediaText {
    @MainActor
    static func details(_ item: MediaItem, showsChannel: Bool = true) -> String {
        var parts: [String] = []
        if showsChannel, let name = item.channel?.name { parts.append(name) }
        switch item.kind {
        case .live: parts.append("Live now")
        case .upcoming: parts.append(item.publishedAt.map { "Starts \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "Upcoming")
        default: if let date = item.publishedAt { parts.append(Format.relative(date)) }
        }
        if let views = item.viewCount, views > 0 { parts.append("\(Format.count(views)) views") }
        return parts.joined(separator: " · ")
    }

    @MainActor
    static func spoken(_ item: MediaItem, showsChannel: Bool = true, progress: Double?) -> String {
        var parts = [item.title, details(item, showsChannel: showsChannel).replacing(" · ", with: ", ")]
        if let duration = item.duration, let text = Format.spokenDuration(duration) { parts.append(text) }
        if let progress { parts.append(progress >= 0.95 ? "Watched" : progress > 0 ? "\(Int(progress * 100)) percent watched" : "") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// One item in a list: words first, artwork at the end of the line. Not a button by itself; see `MediaCollection` or wrap it.
struct MediaRow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    var item: MediaItem
    /// Off on the channel's own page.
    var showsChannel = true
    /// An extra line, such as "Played 3 times".
    var note: String?

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Spacing.m))
        layout {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? 6 : 3)
                Text(MediaText.details(item, showsChannel: showsChannel)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                if let note { Text(note).font(.meta).foregroundStyle(Theme.mark) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Artwork(item: item).frame(width: item.kind == .audio ? 76 : 128)
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([MediaText.spoken(item, showsChannel: showsChannel, progress: app.progress(of: item.ref)?.fraction), note].compactMap { $0 }.joined(separator: ", "))
    }
}

/// One item in a grid.
struct MediaTile: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    var item: MediaItem
    var showsChannel = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            // Sound gets the same space as video, so that the rows of a grid line up.
            Theme.background.aspectRatio(16 / 9, contentMode: .fit).overlay(alignment: .leading) { Artwork(item: item) }
            Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(typeSize.isAccessibilitySize ? 6 : 2, reservesSpace: !typeSize.isAccessibilitySize)
            Text(MediaText.details(item, showsChannel: showsChannel)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MediaText.spoken(item, showsChannel: showsChannel, progress: app.progress(of: item.ref)?.fraction))
    }
}

/// One item at full width, with the start of its description.
struct MediaCard: View {
    @Environment(AppModel.self) private var app
    var item: MediaItem
    var showsChannel = true

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Artwork(item: item).frame(maxWidth: item.kind == .audio ? 220 : .infinity)
            Text(item.title).font(.sectionTitle).foregroundStyle(Theme.text).lineLimit(6)
            Text(MediaText.details(item, showsChannel: showsChannel)).font(.meta).foregroundStyle(Theme.secondaryText)
            if let summary = item.summary, !summary.isEmpty { Text(summary).font(.subheadline).foregroundStyle(Theme.secondaryText).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(MediaText.spoken(item, showsChannel: showsChannel, progress: app.progress(of: item.ref)?.fraction))
    }
}

/// A channel, show or collection. With a follow button when `showsFollow` is set. Wrap it in a `NavigationLink(value: Route.channel(ref))`.
struct ChannelRow: View {
    @Environment(AppModel.self) private var app
    var channel: ChannelSummary
    /// A second line; nil shows the source.
    var detail: String?
    var showsFollow = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            HStack(spacing: Spacing.m) {
                Avatar(channel: channel, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(2)
                    Text(detail ?? SourceText.name(channel.ref)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if showsFollow { FollowButton(channel: channel) }
        }
        .padding(.vertical, Spacing.xs)
        .contentShape(.rect)
    }
}

enum SourceText {
    /// "Podcasts & RSS", or "PeerTube · framatube.org".
    static func name(_ ref: ChannelRef) -> String { name(ref.source, ref.host) }
    static func name(_ ref: MediaRef) -> String { name(ref.source, ref.host) }
    private static func name(_ source: SourceID, _ host: String) -> String { host.isEmpty ? source.displayName : "\(source.displayName) · \(host)" }
}

/// Follows or stops following a channel.
struct FollowButton: View {
    @Environment(AppModel.self) private var app
    var channel: ChannelSummary

    var body: some View {
        let isFollowing = app.isSubscribed(to: channel.ref)
        Button(isFollowing ? "Following" : "Follow") { isFollowing ? app.unsubscribe(from: channel) : app.subscribe(to: channel) }
            .buttonStyle(.secondary)
            .accessibilityLabel(isFollowing ? "Stop following \(channel.name)" : "Follow \(channel.name)")
            .accessibilityIdentifier("follow")
    }
}
