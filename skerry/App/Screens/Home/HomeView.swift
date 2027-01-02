import SkerryModel
import SkerryStore
import SwiftUI

/// The Home tab: new items from followed channels, with a chip per group.
/// PLACEHOLDER: works, but the author of Home owns the layout. Keep the name and the init.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(FeedRefresher.self) private var feed
    @State private var filter = SubscriptionFilter.all
    @State private var groups: [ChannelGroup] = []
    @State private var loader: PagedLoader<MediaItem, FeedCursor>?

    var body: some View {
        Group {
            if let loader {
                PagedContent(loader) { items in
                    MediaCollection(items, header: { chips }, footer: { PagedFooter(loader) })
                } empty: {
                    // The chips stay, or there would be no way back from an empty group.
                    chips
                    EmptyState("Nothing here yet", message: "Follow channels and shows, and what they publish appears here.", symbol: "water.waves",
                               actionTitle: "Explore") { app.tab = .explore }
                }
            } else {
                LoadingState()
            }
        }
        .refreshable { await feed.refreshAll() }
        .screen("home", title: "Home")
        .task(id: app.revision(.subscriptions)) { groups = await app.withStore { try await $0.groups() } ?? groups }
        .task(id: Key(filter: filter, revision: app.revision(.feed, .subscriptions, .filters))) {
            let loader = loader ?? PagedLoader(fetch: fetch)
            self.loader = loader
            await loader.load()
        }
        .onChange(of: filter) { loader?.reset(fetch: fetch) }
    }

    private struct Key: Hashable { var filter: SubscriptionFilter; var revision: Int }

    private func fetch(after cursor: FeedCursor?) async throws -> (items: [MediaItem], next: FeedCursor?) {
        let hide = app.settings.hide
        let page = try await app.store.feed(FeedQuery(filter: filter, hideWatched: hide.watched.contains(.feed), hideShorts: hide.shorts.contains(.feed),
                                                      hideUpcoming: hide.upcoming.contains(.feed), after: cursor))
        return (await app.visible(page.entries.map(\.item), in: .feed), page.next)
    }

    private var chips: some View {
        FilterChips(selection: $filter, chips: [.init(.all, "Everything")] + groups.map { .init(.group($0.id), $0.name, symbol: $0.symbol) })
    }
}
