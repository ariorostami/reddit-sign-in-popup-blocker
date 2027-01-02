import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// When the feed was last checked or how far a check is, and the button that plays it.
struct FeedStatus: View {
    @Environment(AppModel.self) private var app
    @Environment(FeedRefresher.self) private var feed
    @Environment(NetworkStatus.self) private var network
    /// What the feed shows now.
    var items: [MediaItem]

    var body: some View {
        FittingRow {
            state.frame(maxWidth: .infinity, alignment: .leading)
            if !items.isEmpty {
                Button("Play all", systemImage: "play.fill") { app.startList(items) }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("home.playAll")
            }
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
    }

    @ViewBuilder private var state: some View {
        if feed.isRefreshing {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                text(feed.total == 0 ? "Checking…" : "Checked \(feed.checked) of \(feed.total) channels")
                Waterline(progress: feed.total == 0 ? 0 : Double(feed.checked) / Double(feed.total)).frame(maxWidth: 220)
            }
        } else if !network.isOnline {
            text("Offline. This is what was saved earlier.")
        } else {
            TimelineView(.everyMinute) { _ in text(Self.summary(last: feed.lastRefresh, failed: feed.failed)) }
        }
    }

    private func text(_ string: String) -> some View { Text(string).font(.meta).foregroundStyle(Theme.secondaryText) }

    static func summary(last: Date?, failed: Int, now: Date = .now) -> String {
        guard let last else { return "Pull down to check for new items" }
        let time = now.timeIntervalSince(last) < 60 ? "Checked just now" : "Checked \(Format.relative(last, now: now))"
        switch failed {
        case 0: return time
        case 1: return "\(time). 1 channel didn't answer."
        default: return "\(time). \(failed) channels didn't answer."
        }
    }
}

/// Things that were started and not finished, most recent first. Takes no space when there are none.
struct ContinueStrip: View {
    @Environment(AppModel.self) private var app
    @ScaledMetric(relativeTo: .callout) private var scaledWidth: CGFloat = 168
    @State private var recent: [MediaItem] = []

    var body: some View {
        let items = unfinished
        // A stack rather than a group: without content a group never runs its task.
        VStack(spacing: 0) {
            if !items.isEmpty {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Continue").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader).padding(.horizontal, Spacing.l)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: Spacing.m) { ForEach(items, content: tile) }.padding(.horizontal, Spacing.l)
                    }
                    .accessibilityIdentifier("home.continue")
                }
                .padding(.top, Spacing.m)
                .padding(.bottom, Spacing.s)
            }
        }
        .task(id: app.revision(.history, .filters)) { await load() }
    }

    private var width: CGFloat { min(scaledWidth, 280) }

    /// Follows playback as it happens, because `progress(of:)` does.
    private var unfinished: [MediaItem] {
        Array(recent.filter { item in
            guard let progress = app.progress(of: item.ref), !progress.isWatched else { return false }
            return progress.position >= 10
        }.prefix(12))
    }

    private func tile(_ item: MediaItem) -> some View {
        Button { app.open(item) } label: {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Artwork(item: item, showsLength: false).frame(width: width, height: width * 9 / 16, alignment: .leading)
                Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(2, reservesSpace: true)
                Text(timeLeft(item)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            .multilineTextAlignment(.leading)
            .frame(width: width, alignment: .leading)
            .contentShape(.rect)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Continue \(item.title), \(timeLeft(item))")
        }
        .buttonStyle(.plain)
        // Not `mediaActions`: its swipes would end up on the whole strip.
        .contextMenu { MediaMenu(item: item) }
        .accessibilityIdentifier("continue.\(item.id)")
    }

    private func timeLeft(_ item: MediaItem) -> String {
        guard let progress = app.progress(of: item.ref), let length = progress.duration ?? item.duration, length > progress.position else { return "Started" }
        let left = length - progress.position
        guard left >= 60 else { return "Under a minute left" }
        return Duration.seconds(left).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)) + " left"
    }

    private func load() async {
        guard let history = await app.withStore({ try await $0.history(HistoryQuery(limit: 60)) }) else { return }
        let items = app.filter.apply(history.map(\.item), in: .feed).filter { item in
            // Files that were deleted and sources that were turned off can't go on.
            guard item.kind != .live, item.kind != .upcoming else { return false }
            return item.ref.source == .local ? app.localFiles.file(for: item.ref) != nil : app.enabledSources.contains(item.ref.source)
        }
        await app.loadProgress(for: items.map(\.ref))
        if !Task.isCancelled { recent = items }
    }
}
