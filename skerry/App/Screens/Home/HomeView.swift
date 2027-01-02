import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// The Home tab: new items from followed channels, with a chip per group and what was left unfinished.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(FeedRefresher.self) private var feed
    @State private var filter = SubscriptionFilter.all
    @State private var groups: [ChannelGroup] = []
    @State private var hasUngrouped = false
    @State private var loader: PagedLoader<MediaItem, FeedCursor>?
    /// Keeps the first-run page open while the user is still picking channels.
    @State private var isStarting = false

    private struct Key: Hashable { var filter: SubscriptionFilter; var revision: Int; var hide: HideOptions }

    /// Before the library has been read, nobody is followed yet only because nobody is known yet.
    private var isReady: Bool { app.revision(.subscriptions) > 0 }

    var body: some View {
        content
            .screen("home", title: "Home")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { if isReady, !showsStart { options } } }
            .task(id: app.revision(.subscriptions)) { await readGroups() }
            .task(id: isReady) { if isReady { isStarting = app.subscribedRefs.isEmpty } }
            .task(id: Key(filter: filter, revision: app.revision(.feed, .subscriptions, .filters), hide: app.settings.hide)) { await load() }
    }

    private var showsStart: Bool { app.subscribedRefs.isEmpty || isStarting }

    @ViewBuilder private var content: some View {
        if !isReady {
            LoadingState()
        } else if showsStart {
            FeedStart { isStarting = false }
        } else if groups.isEmpty {
            list
        } else {
            list.pinnedBar { FilterChips(selection: $filter, chips: chips) }
        }
    }

    private var chips: [FilterChips<SubscriptionFilter>.Chip] {
        var chips = [FilterChips<SubscriptionFilter>.Chip(.all, "Everything")]
        for group in groups { chips.append(.init(.group(group.id), group.name, symbol: group.symbol)) }
        if hasUngrouped { chips.append(.init(.ungrouped, "No group")) }
        return chips
    }

    // MARK: Feed

    @ViewBuilder private var list: some View {
        if let loader {
            PagedContent(loader) { items in
                // A new id takes another group back to its top.
                MediaCollection(items, header: { header(items) }, footer: { PagedFooter(loader) }).id(filter)
            } empty: {
                VStack(spacing: Spacing.xl) {
                    header([])
                    empty
                }
                // Takes back the room that `PagedContent` leaves above an empty state.
                .padding(.top, -Spacing.xxl)
            }
            .refreshable { await refresh() }
        } else {
            LoadingState()
        }
    }

    private func header(_ items: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ContinueStrip()
            FeedStatus(items: items)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var empty: some View {
        if feed.isRefreshing {
            LoadingState(label: "Checking your channels")
        } else if app.settings.hide.watched.contains(.feed), feed.lastRefresh != nil {
            EmptyState("All caught up", message: "Anything you have watched is hidden here.", symbol: "checkmark.circle", actionTitle: "Show watched") {
                app.settings.hide.watched.remove(.feed)
            }
        } else if filter != .all {
            EmptyState("Nothing from this group", message: "Its channels have published nothing Skerry has seen, or your filters hide it.", symbol: "water.waves",
                       actionTitle: "Show everything") { filter = .all }
        } else {
            EmptyState("Nothing new yet", message: "The channels you follow have published nothing Skerry has seen, or your filters hide it.", symbol: "water.waves",
                       actionTitle: "Check now") { Task { await feed.refreshAll() } }
        }
    }

    private func refresh() async {
        // In a task of its own: the spinner's task ends when the list behind it is replaced.
        await Task { await feed.refreshAll() }.value
    }

    // MARK: Loading

    private func load() async {
        let loader = loader ?? PagedLoader(fetch: fetch)
        self.loader = loader
        await loader.load()
    }

    private func fetch(after cursor: FeedCursor?) async throws -> (items: [MediaItem], next: FeedCursor?) {
        let hide = app.settings.hide
        let page = try await app.store.feed(FeedQuery(filter: filter, hideWatched: hide.watched.contains(.feed), hideShorts: hide.shorts.contains(.feed),
                                                      hideUpcoming: hide.upcoming.contains(.feed), after: cursor))
        return (await app.visible(page.entries.map(\.item), in: .feed), page.next)
    }

    private func readGroups() async {
        groups = await app.withStore { try await $0.groups() } ?? groups
        hasUngrouped = await app.withStore { try await !$0.subscriptions(in: .ungrouped).isEmpty } ?? hasUngrouped
        guard !Task.isCancelled else { return }
        // The group may have been deleted, or its last channel sorted.
        switch filter {
        case .all: break
        case .group(let id): if !groups.contains(where: { $0.id == id }) { filter = .all }
        case .ungrouped: if groups.isEmpty || !hasUngrouped { filter = .all }
        }
    }

    // MARK: Options

    private var options: some View {
        Menu("Feed options", systemImage: isHiding ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
            Section("Hide in the feed") {
                Toggle("Watched", isOn: hides(\.watched))
                Toggle("Shorts", isOn: hides(\.shorts))
                Toggle("Live", isOn: hides(\.live))
                Toggle("Upcoming", isOn: hides(\.upcoming))
            }
            .menuActionDismissBehavior(.disabled)
            Section {
                Button("Shuffle", systemImage: "shuffle") { app.startList(loader?.items ?? [], shuffled: true) }.disabled(loader?.items.isEmpty ?? true)
                Button("Check for new items", systemImage: "arrow.clockwise") { Task { await feed.refreshAll() } }.disabled(feed.isRefreshing)
            }
            Section {
                Button("Channels and groups", systemImage: "person.2") { app.go(to: .subscriptions) }
                Button("Feed and notifications", systemImage: "bell") { app.go(to: .settings(.feed)) }
            }
        }
        .accessibilityIdentifier("home.options")
    }

    private var isHiding: Bool {
        let hide = app.settings.hide
        return [hide.watched, hide.shorts, hide.live, hide.upcoming].contains { $0.contains(.feed) }
    }

    private func hides(_ kind: WritableKeyPath<HideOptions, Set<FilterScope>> & Sendable) -> Binding<Bool> {
        Binding { app.settings.hide[keyPath: kind].contains(.feed) } set: { isOn in
            if isOn { app.settings.hide[keyPath: kind].insert(.feed) } else { app.settings.hide[keyPath: kind].remove(.feed) }
        }
    }
}
