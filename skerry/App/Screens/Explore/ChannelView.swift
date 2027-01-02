import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// A channel, show or collection with its items.
struct ChannelView: View {
    @Environment(AppModel.self) private var app
    var ref: ChannelRef
    @State private var loader: PagedLoader<MediaItem, String>?
    @State private var info: ChannelInfo?
    /// What the library knows. Nil when the channel is not followed.
    @State private var subscription: ChannelSubscription?
    @State private var groups: [ChannelGroup] = []
    @State private var memberOf: Set<UUID> = []
    @State private var sort = ChannelSort.newest
    @State private var search = ""
    /// What the page was loaded with, so that coming back to it doesn't ask again.
    @State private var loaded: LoadKey?

    private struct LoadKey: Hashable { var ref: ChannelRef; var access: YouTubeAccess }
    private struct LibraryKey: Hashable { var ref: ChannelRef; var revision: Int }

    var body: some View {
        content
            .screen("channel", title: channel?.name ?? "Channel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { buttons }
            .task(id: loadKey) { await load(loadKey) }
            .task(id: LibraryKey(ref: lasting, revision: app.revision(.subscriptions))) { await readLibrary() }
    }

    /// A YouTube "@handle" is replaced by the permanent id once that is known.
    private var lasting: ChannelRef { info?.summary.ref ?? ref }
    private var channel: ChannelSummary? { info?.summary ?? subscription?.channel ?? loader?.items.first { $0.channel?.ref == ref }?.channel }
    private var needsTerms: Bool { ref.source == .youtube && !app.settings.youTubeTermsAccepted }

    @ViewBuilder private var content: some View {
        if let blocked = app.blockedChannels.first(where: { $0.channel.ref == lasting })?.channel {
            ScrollView {
                EmptyState("You blocked \(blocked.name)", message: "Skerry hides everything from this channel.", symbol: "hand.raised", actionTitle: "Unblock") {
                    Task { await app.withStore { try await $0.unblock(blocked.ref) } }
                }
            }
        } else if needsTerms {
            ScrollView { YouTubeAccessView() }
        } else if let loader {
            list(loader)
        } else {
            LoadingState()
        }
    }

    private func list(_ loader: PagedLoader<MediaItem, String>) -> some View {
        SourceList(loader, scope: .channel, showsChannel: false, loadsByItself: sort == .newest && words.isEmpty, arrange: arrange,
                   header: { header(loader) }, empty: { empty })
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search what is loaded")
    }

    @ViewBuilder private func header(_ loader: PagedLoader<MediaItem, String>) -> some View {
        if let channel {
            ChannelHeader(channel: channel, info: info, subscription: subscription, groupNames: groups.filter { memberOf.contains($0.id) }.map(\.name),
                          items: arrange(app.filter.apply(loader.items, in: .channel)), sorts: ChannelSort.offered(for: loader.items), sort: $sort)
        }
    }

    @ViewBuilder private var empty: some View {
        if words.isEmpty {
            EmptyState("Nothing here", message: "The channel has published nothing yet, or your filters hide all of it.", symbol: "water.waves")
        } else {
            EmptyState("Nothing found", message: "No loaded item matches “\(search)”.", symbol: "magnifyingglass")
        }
    }

    private var words: [Substring] { search.split(whereSeparator: \.isWhitespace) }

    private func arrange(_ items: [MediaItem]) -> [MediaItem] {
        let words = words
        let found = words.isEmpty ? items : items.filter { item in
            words.allSatisfy { item.title.localizedStandardContains($0) || item.summary?.localizedStandardContains($0) == true }
        }
        return sort.arranged(found)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        // The name is in the header; the bar says where the channel is from.
        ToolbarItem(placement: .principal) { Text(SourceText.name(ref)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1) }
        ToolbarItem(placement: .topBarTrailing) {
            if let channel {
                Menu("More", systemImage: "ellipsis.circle") { menu(channel) }.accessibilityIdentifier("channel.menu")
            }
        }
    }

    @ViewBuilder private func menu(_ channel: ChannelSummary) -> some View {
        if subscription != nil {
            Button("Channel options…", systemImage: "slider.horizontal.3") { app.sheet = .channelOptions(channel.ref) }
            if !groups.isEmpty {
                Menu("Groups", systemImage: "square.stack") { GroupToggles(channel: channel.ref, groups: groups, memberOf: $memberOf) }
            }
            Divider()
        }
        ChannelMenu(channel: channel, webURL: info?.webURL)
    }

    // MARK: Loading

    private var loadKey: LoadKey { LoadKey(ref: ref, access: ref.source == .youtube ? app.youTubeAccess : .ready) }

    private func load(_ key: LoadKey) async {
        guard key.access != .needsTerms, loaded != key else { return }
        let loader = loader ?? makeLoader()
        self.loader = loader
        if ref.source == .podcast {
            // One after the other, because both read the same feed and the second finds it in the cache.
            await loader.load()
            await loadInfo()
        } else {
            async let items: Void = loader.load()
            await loadInfo()
            await items
        }
        if case .loaded = loader.phase, !Task.isCancelled { loaded = key }
    }

    private func makeLoader() -> PagedLoader<MediaItem, String> {
        let app = app, ref = ref
        return PagedLoader<MediaItem, String>(page: { token in
            let page = try await app.source(ref.source).channelItems(ref, page: token)
            return Page(items: await app.visible(page.items, in: .channel), next: page.next)
        })
    }

    /// The header does without what can't be loaded; the list reports the error.
    private func loadInfo() async {
        guard let found = try? await app.source(ref.source).channel(ref), !Task.isCancelled else { return }
        info = found
        // Names and pictures change. Does nothing for a channel that is not followed.
        await app.withStore { try await $0.updateChannel(found.summary) }
    }

    private func readLibrary() async {
        let ref = lasting
        let found = await app.withStore { store in
            (subscription: try await store.subscription(for: ref), groups: try await store.groups(), memberOf: try await store.groupIDs(containing: ref))
        }
        guard let found, !Task.isCancelled else { return }
        subscription = found.subscription
        groups = found.groups
        memberOf = found.memberOf
    }
}

/// Orders for the loaded items of a channel. Sources always send the newest first.
enum ChannelSort: String, CaseIterable, Identifiable {
    case newest, oldest, mostViewed
    var id: String { rawValue }

    var title: String {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .mostViewed: "Most viewed first"
        }
    }

    /// Podcasts and keyless YouTube lists may have no view counts to sort by.
    static func offered(for items: [MediaItem]) -> [ChannelSort] { items.contains { $0.viewCount != nil } ? allCases : [.newest, .oldest] }

    func arranged(_ items: [MediaItem]) -> [MediaItem] {
        switch self {
        case .newest: items
        case .oldest: items.reversed()
        case .mostViewed: items.sorted { ($0.viewCount ?? 0) > ($1.viewCount ?? 0) }
        }
    }
}
