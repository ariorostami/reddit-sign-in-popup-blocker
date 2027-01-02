import SkerryLogic
import SkerryModel
import SwiftUI

/// Items of a source, under a header that stays while the list loads, fails or has nothing in it.
/// What the user blocks or filters while looking at it disappears at once.
struct SourceList<Header: View, Empty: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(NetworkStatus.self) private var network
    private let loader: PagedLoader<MediaItem, String>
    private let scope: FilterScope
    private let showsChannel: Bool
    private let loadsByItself: Bool
    private let arrange: ([MediaItem]) -> [MediaItem]
    private let header: Header
    private let empty: Empty

    /// - Parameters:
    ///   - loadsByItself: off while `arrange` leaves items out. Otherwise a search that finds little would read the whole source.
    ///   - arrange: sorts or narrows what is loaded.
    init(_ loader: PagedLoader<MediaItem, String>, scope: FilterScope, showsChannel: Bool = true, loadsByItself: Bool = true,
         arrange: @escaping ([MediaItem]) -> [MediaItem] = { $0 }, @ViewBuilder header: () -> Header, @ViewBuilder empty: () -> Empty) {
        self.loader = loader; self.scope = scope; self.showsChannel = showsChannel; self.loadsByItself = loadsByItself; self.arrange = arrange
        self.header = header(); self.empty = empty()
    }

    var body: some View {
        let items = arrange(app.filter.apply(loader.items, in: scope))
        Group {
            if items.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        status.padding(.top, Spacing.l)
                    }
                }
                .scrollBounceBehavior(.always)
            } else {
                MediaCollection(items, showsChannel: showsChannel, header: { header }, footer: { footer })
            }
        }
        .refreshable { [app, loader] in await app.refresh(loader) }
        .onChange(of: network.isOnline) { _, isOnline in
            if isOnline, !loader.isUpToDate { reload() }
        }
    }

    private func reload() { Task { await loader.load() } }

    @ViewBuilder private var status: some View {
        switch loader.phase {
        case .idle, .loading: LoadingState()
        case .failed(let error): ErrorState(error, retry: reload)
        case .loaded:
            // With more to come, the footer goes on looking before the list is called empty.
            if !loadsByItself || !loader.hasMore { empty }
            footer
        }
    }

    @ViewBuilder private var footer: some View {
        if let error = loader.refreshError {
            note(ErrorText(error).message, button: "Try again", action: reload)
        } else if !loadsByItself, loader.hasMore, loader.moreError == nil {
            note("Looked through the \(loader.items.count) newest items.", button: "Load more") { Task { await loader.loadMore() } }
                .disabled(loader.isLoadingMore)
        } else {
            PagedFooter(loader)
        }
    }

    private func note(_ text: String, button: String, action: @escaping @MainActor () -> Void) -> some View {
        VStack(spacing: Spacing.s) {
            Text(text).font(.meta).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
            Button(button, action: action).buttonStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(Spacing.l)
    }
}

/// Controls side by side where they fit, otherwise below each other.
struct FittingRow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.s) { content }
            VStack(alignment: .leading, spacing: Spacing.s) { content }
        }
    }
}

extension View {
    /// Choices that stay under the navigation bar while the list below them scrolls.
    func pinnedBar(@ViewBuilder _ bar: () -> some View) -> some View {
        let content = bar()
        return safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                content
                Theme.hairline.frame(height: 1).ignoresSafeArea(edges: .horizontal).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            // Not under the navigation bar, where it would cover the large title.
            .background(Theme.background, ignoresSafeAreaEdges: .horizontal)
        }
    }
}

extension AppModel {
    /// For pull to refresh. What is shown stays when it fails, so the error goes in a toast.
    func refresh(_ loader: PagedLoader<MediaItem, String>) async {
        // In a task of its own: the spinner's task ends when the list behind it is replaced.
        await Task { await loader.load() }.value
        if let error = loader.refreshError { show(error) }
    }

    /// Queues a whole list and starts it from the top, or in random order.
    func startList(_ items: [MediaItem], shuffled: Bool = false) {
        let playable = items.filter { $0.kind != .upcoming }
        guard let first = shuffled ? playable.randomElement() : playable.first else {
            show("There is nothing to play yet", symbol: "calendar")
            return
        }
        afterTerms(for: first.ref.source) { [self] in
            open(first, in: playable)
            if shuffled { player.setShuffled(true) }
        }
    }
}
