import SkerryModel
import SwiftUI

/// Home before anything is followed: ways to fill the feed, and channels that published something people watch now.
/// The suggestions come from the sources' own lists; Skerry picks none of them.
struct FeedStart: View {
    @Environment(AppModel.self) private var app
    /// Closes the page once something is followed.
    var finish: @MainActor () -> Void
    @State private var loader: PagedLoader<Suggestion, Int>?
    /// What the suggestions were loaded from, so that coming back to this page doesn't ask again.
    @State private var loaded: [SourceID]?

    struct Suggestion: Identifiable, Sendable {
        var channel: ChannelSummary
        var latest: String
        var id: String { channel.ref.key }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ContinueStrip()
                introduction
                if !sources.isEmpty { suggestions }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await refresh() }
        .safeAreaInset(edge: .bottom) { if !app.subscribedRefs.isEmpty { done } }
        .task(id: sources) { await load() }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Start your feed").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Follow channels and shows, and what they publish appears here. It needs no account, and the list stays on this device.")
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
            FittingRow {
                Button("Search", systemImage: "magnifyingglass") { app.go(to: .search(text: "", source: nil)) }
                Button("Import subscriptions", systemImage: "square.and.arrow.down") { app.go(to: .settings(.backup)) }.accessibilityIdentifier("home.import")
            }
            .buttonStyle(.secondary)
        }
        .padding(Spacing.l)
    }

    @ViewBuilder private var suggestions: some View {
        Text("Popular channels right now").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            .padding(.horizontal, Spacing.l).padding(.top, Spacing.s)
        switch loader?.phase {
        case .loaded: if let loader, !loader.items.isEmpty { rows(loader.items) } else { failure(nil) }
        case .failed(let error): failure(error)
        default: LoadingState(label: "Looking for channels")
        }
    }

    private func rows(_ suggestions: [Suggestion]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(suggestions) { suggestion in
                ChannelLink(channel: suggestion.channel, detail: suggestion.latest)
                    .padding(.vertical, Spacing.s)
                    .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1).accessibilityHidden(true) }
            }
        }
        .padding(.horizontal, Spacing.l)
    }

    @ViewBuilder private func failure(_ error: (any Error)?) -> some View {
        if let error {
            ErrorState(error) { Task { await loader?.load() } }
        } else {
            Text("There are no suggestions at the moment.").font(.subheadline).foregroundStyle(Theme.secondaryText).padding(Spacing.l)
        }
    }

    private var done: some View {
        let count = app.subscribedRefs.count
        return Button(count == 1 ? "Show my feed (1 channel)" : "Show my feed (\(count) channels)", action: finish)
            .buttonStyle(.primary)
            .padding(Spacing.m)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
            .accessibilityIdentifier("home.showFeed")
    }

    // MARK: Loading

    /// Sources that list what is popular without an account or a key. Podcasts have no such list.
    private var sources: [SourceID] { app.enabledSources.filter { $0 != .youtube && $0 != .podcast } }

    private func refresh() async { await Task { await loader?.load() }.value }

    private func load() async {
        guard loaded != sources else { return }
        let app = app, sources = sources
        let loader = PagedLoader<Suggestion, Int>(fetch: { _ in (items: try await Self.find(in: sources, app: app), next: nil) })
        self.loader = loader
        await loader.load()
        if case .loaded = loader.phase, !Task.isCancelled { loaded = sources }
    }

    private static func find(in sources: [SourceID], app: AppModel) async throws -> [Suggestion] {
        let answers = await withTaskGroup(of: (SourceID, Result<[MediaItem], any Error>).self) { group in
            for id in sources {
                guard let source = try? app.source(id) else { continue }
                group.addTask {
                    do { return (id, .success(try await source.trending(page: nil).items)) } catch { return (id, .failure(error)) }
                }
            }
            var answers: [SourceID: Result<[MediaItem], any Error>] = [:]
            for await (id, answer) in group { answers[id] = answer }
            return answers
        }
        try Task.checkCancellation()

        var lists: [[Suggestion]] = [], failure: (any Error)?
        for id in sources {
            switch answers[id] {
            case .success(let items): lists.append(channels(of: await app.visible(items, in: .trending)))
            case .failure(let error): failure = failure ?? error
            case nil: break
            }
        }
        if let failure, lists.allSatisfy(\.isEmpty) { throw failure }
        // One from each source in turn, so that no source fills the page.
        return (0..<5).flatMap { place in lists.compactMap { $0.indices.contains(place) ? $0[place] : nil } }
    }

    private static func channels(of items: [MediaItem]) -> [Suggestion] {
        var seen: Set<ChannelRef> = []
        return items.compactMap { item in
            guard let channel = item.channel, seen.insert(channel.ref).inserted else { return nil }
            return Suggestion(channel: channel, latest: "\(channel.ref.source.displayName) · \(item.title)")
        }
    }
}
