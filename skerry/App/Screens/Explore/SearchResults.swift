import SkerryLogic
import SkerryModel
import SwiftUI

/// Every result of one source.
struct SourceResults: View {
    @Environment(AppModel.self) private var app
    var loader: SearchModel.Results
    var words: String
    /// Nil when no filter is in use.
    var resetFilters: (() -> Void)?

    var body: some View {
        PagedContent(loader) { found in
            list(app.filter.apply(found))
        } empty: {
            NoResults(words: words, resetFilters: resetFilters)
        }
    }

    @ViewBuilder private func list(_ results: [SearchResult]) -> some View {
        let items = results.compactMap(\.item)
        if results.isEmpty, !loader.hasMore {
            ScrollView { NoResults(words: words, resetFilters: resetFilters) }
        } else if items.count == results.count {
            MediaCollection(items, playsList: false, footer: { PagedFooter(loader) })
        } else {
            List {
                ForEach(results) { SearchResultRow(result: $0) }
                PagedFooter(loader).listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            .listStyle(.plain)
        }
    }
}

/// The first results of every source, each with a way to the rest.
struct AllResults: View {
    @Environment(AppModel.self) private var app
    var model: SearchModel
    var sources: [SourceID]
    var words: String
    /// Nil when no filters are in use.
    var resetFilters: (() -> Void)?
    var pick: (SourceID) -> Void

    var body: some View {
        if sources.isEmpty {
            ScrollView {
                if leavesOutYouTube { YouTubeAccessView() } else { LoadingState(label: "Searching") }
            }
        } else if sources.allSatisfy(foundNothing) {
            ScrollView {
                NoResults(words: words, resetFilters: resetFilters)
                if leavesOutYouTube { YouTubeAccessNote().padding(Spacing.l) }
            }
        } else {
            List {
                ForEach(sources, id: \.self) { source in
                    if let loader = model.results[source] { SourceSection(source: source, loader: loader, note: note(source)) { pick(source) } }
                }
                if leavesOutYouTube { YouTubeAccessNote().plainRow().listRowSeparator(.hidden) }
            }
            .listStyle(.plain)
        }
    }

    private var leavesOutYouTube: Bool { app.enabledSources.contains(.youtube) && app.youTubeAccess != .ready }

    private func foundNothing(_ source: SourceID) -> Bool {
        guard let loader = model.results[source], case .loaded = loader.phase else { return false }
        return loader.items.isEmpty
    }

    private func note(_ source: SourceID) -> String? {
        let knowsAll = model.can([.searchSort, .searchLength, .searchAge], source)
        return resetFilters != nil && !knowsAll ? "Some of your filters don't work here." : nil
    }
}

private struct SourceSection: View {
    @Environment(AppModel.self) private var app
    var source: SourceID
    var loader: SearchModel.Results
    var note: String?
    var showAll: @MainActor () -> Void
    private static let shown = 4

    var body: some View {
        let results = app.filter.apply(loader.items)
        VStack(alignment: .leading, spacing: 2) {
            Text(source.displayName).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if let note, !results.isEmpty { Text(note).font(.meta).foregroundStyle(Theme.secondaryText) }
        }
        .padding(.top, Spacing.m)
        .plainRow()
        .listRowSeparator(.hidden)

        ForEach(results.prefix(Self.shown)) { SearchResultRow(result: $0) }
        ending(results.count)
    }

    @ViewBuilder private func ending(_ count: Int) -> some View {
        switch loader.phase {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity).padding(Spacing.m).accessibilityLabel("Searching \(source.displayName)")
                .plainRow().listRowSeparator(.hidden)
        case .failed(let error):
            FittingRow {
                Text(ErrorText(error).message).font(.meta).foregroundStyle(Theme.secondaryText)
                Button("Try again") { Task { await loader.load() } }.buttonStyle(.secondary)
            }
            .plainRow()
        case .loaded:
            if count == 0 {
                Text("Nothing found").font(.meta).foregroundStyle(Theme.secondaryText).plainRow()
            } else if count > Self.shown || loader.hasMore {
                Button("All results from \(source.displayName)", action: showAll).buttonStyle(.secondary).plainRow()
            }
        }
    }
}

private struct NoResults: View {
    var words: String
    var resetFilters: (() -> Void)?

    var body: some View {
        EmptyState("Nothing found", message: resetFilters == nil ? "No results for “\(words)”. Try fewer or different words, or another source."
                   : "No results for “\(words)” with the filters you set.",
                   symbol: "magnifyingglass", actionTitle: resetFilters == nil ? nil : "Reset filters", action: resetFilters)
    }
}

struct SearchResultRow: View {
    @Environment(AppModel.self) private var app
    var result: SearchResult

    var body: some View {
        switch result {
        case .media(let item):
            Button { app.open(item) } label: { MediaRow(item: item) }
                .buttonStyle(.plain)
                .mediaActions(item)
                .accessibilityIdentifier("media.\(item.id)")
                .plainRow()
        case .channel(let info):
            ChannelLink(channel: info.summary, webURL: info.webURL, detail: Self.detail(info)).plainRow()
        }
    }

    private static func detail(_ info: ChannelInfo) -> String {
        let source = SourceText.name(info.summary.ref)
        guard let followers = info.subscriberCount, followers > 0 else { return source }
        return "\(source) · \(Format.count(followers)) followers"
    }
}

/// A channel in a list: opens it, follows it, and offers sharing, blocking and reporting on a long press.
struct ChannelLink: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    var channel: ChannelSummary
    var webURL: URL?
    var detail: String?

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            Button { app.go(to: .channel(channel.ref)) } label: { ChannelRow(channel: channel, detail: detail) }
                .buttonStyle(.plain)
                .contextMenu { ChannelMenu(channel: channel, webURL: webURL) }
            FollowButton(channel: channel)
        }
    }
}

/// What can be done with any channel, followed or not.
struct ChannelMenu: View {
    @Environment(AppModel.self) private var app
    var channel: ChannelSummary
    var webURL: URL?

    var body: some View {
        if let link {
            ShareLink(item: link, subject: Text(channel.name))
            Button("Open in browser", systemImage: "safari") { app.openInBrowser(link) }
        }
        Divider()
        Button("Block \(channel.name)", systemImage: "hand.raised", role: .destructive) { app.block(channel) }
        Button("Report…", systemImage: "exclamationmark.bubble", role: .destructive) { app.report(.channel(channel, webURL: link)) }
    }

    /// A show without a website still has its feed.
    private var link: URL? { webURL ?? (channel.ref.source == .podcast ? URL(string: channel.ref.id) : nil) }
}

private extension SearchResult {
    var item: MediaItem? { if case .media(let item) = self { item } else { nil } }
}
