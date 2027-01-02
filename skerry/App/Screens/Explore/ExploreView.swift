import SkerryLogic
import SkerryModel
import SwiftUI

/// What is popular on each source, with the ways into search and links.
struct ExploreView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("explore.source") private var chosen = SourceID.peertube
    @State private var loaders: [SourceID: PagedLoader<MediaItem, String>] = [:]
    /// What each list was loaded with, so that coming back to this tab doesn't ask again.
    @State private var loaded: [SourceID: LoadKey] = [:]

    private struct LoadKey: Hashable {
        var source: SourceID?
        var servers: [String]
        var access: YouTubeAccess
        var hide: HideOptions
    }

    private var source: SourceID? { app.enabledSources.contains(chosen) ? chosen : app.enabledSources.first }

    var body: some View {
        Group {
            if let source {
                if app.enabledSources.count > 1 { page(source).pinnedBar { chips(source) } } else { page(source) }
            } else {
                ScrollView {
                    EmptyState("Every source is off", message: "Turn on at least one to browse and search.", symbol: "antenna.radiowaves.left.and.right.slash",
                               actionTitle: "Choose sources") { app.go(to: .settings(.sources)) }
                }
            }
        }
        .screen("explore", title: "Explore")
        .task(id: key) { await load(key) }
    }

    private func chips(_ source: SourceID) -> some View {
        FilterChips(selection: Binding { source } set: { chosen = $0 }, chips: app.enabledSources.map { .init($0, $0.displayName) })
    }

    @ViewBuilder private func page(_ source: SourceID) -> some View {
        if source == .youtube, app.youTubeAccess != .ready {
            still(source) { YouTubeAccessView() }
        } else if source == .podcast {
            still(source) {
                EmptyState("Find a show", message: "Search Apple's podcast directory by name, or paste the address of an RSS feed. Episodes come straight from the show itself.",
                           symbol: "waveform", actionTitle: "Search podcasts") { app.go(to: .search(text: "", source: .podcast)) }
            }
        } else if let loader = loaders[source] {
            SourceList(loader, scope: .trending, header: { ExploreHeader(title: Self.title(source)) }, empty: { empty(source) }).id(source)
        } else {
            still(source) { LoadingState() }
        }
    }

    private func still(_ source: SourceID, @ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                ExploreHeader(title: nil)
                content()
            }
        }
    }

    @ViewBuilder private func empty(_ source: SourceID) -> some View {
        if source == .peertube, app.peerTubeHosts.isEmpty {
            EmptyState("No PeerTube server is on", message: "Turn on at least one of the servers Skerry includes.", symbol: "server.rack",
                       actionTitle: "Choose servers") { app.go(to: .settings(.sources)) }
        } else {
            EmptyState("Nothing to show", message: "The source sent nothing, or your filters hide all of it.", symbol: "line.3.horizontal.decrease",
                       actionTitle: "See your filters") { app.go(to: .settings(.filters)) }
        }
    }

    /// Says what the order really is, which differs per source.
    private static func title(_ source: SourceID) -> String {
        switch source {
        case .peertube: "Popular on PeerTube now"
        case .ccc: "New talks, then the most viewed of each year"
        case .archive: "Most opened this week"
        case .youtube: "Popular in your region"
        case .podcast, .local: source.displayName
        }
    }

    // MARK: Loading

    private var key: LoadKey { LoadKey(source: source, servers: app.peerTubeHosts, access: app.youTubeAccess, hide: app.settings.hide) }

    private func load(_ key: LoadKey) async {
        guard let source = key.source, source != .podcast, source != .youtube || key.access == .ready, loaded[source] != key else { return }
        let loader = loaders[source] ?? makeLoader(source)
        loaders[source] = loader
        await loader.load()
        // A failed list is tried again the next time it is shown.
        if case .loaded = loader.phase, !Task.isCancelled { loaded[source] = key }
    }

    private func makeLoader(_ source: SourceID) -> PagedLoader<MediaItem, String> {
        let app = app
        return PagedLoader<MediaItem, String>(page: { token in
            let page = try await app.source(source).trending(page: token)
            return Page(items: await app.visible(page.items, in: .trending), next: page.next)
        })
    }
}

/// The way into search, the paste button and what the list below is.
private struct ExploreHeader: View {
    @Environment(AppModel.self) private var app
    var title: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Button { app.go(to: .search(text: "", source: nil)) } label: {
                Label("Search or type a link", systemImage: "magnifyingglass")
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, Spacing.m)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .background(Theme.surface, in: .rect(cornerRadius: 12))
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("explore.search")
            FittingRow {
                Text("Copied a link? Open it here.").font(.meta).foregroundStyle(Theme.secondaryText)
                PasteLinkButton()
            }
            if let title {
                Text(title).font(.sectionTitle).foregroundStyle(Theme.text).padding(.top, Spacing.s).accessibilityAddTraits(.isHeader)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.m)
        .padding(.bottom, Spacing.xs)
    }
}
