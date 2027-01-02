import Observation
import SkerryModel
import SwiftUI

/// Loads a list page by page. Keep it in `@State`, and show it with `PagedContent`.
///
/// Sources may return an empty page that still has a next one, and may repeat items; both are dealt with here.
@MainActor @Observable
final class PagedLoader<Element: Identifiable & Sendable, Cursor: Sendable> where Element.ID: Hashable & Sendable {
    enum Phase { case idle, loading, loaded, failed(any Error) }
    typealias Fetch = @MainActor (Cursor?) async throws -> (items: [Element], next: Cursor?)

    private(set) var items: [Element] = []
    private(set) var phase = Phase.idle
    private(set) var isLoadingMore = false
    /// Why the last reload failed while there were items to keep.
    private(set) var refreshError: (any Error)?
    /// Everything asked for so far has arrived.
    var isUpToDate: Bool { if case .loaded = phase { refreshError == nil } else { false } }
    /// The error of a later page. The items before it stay.
    private(set) var moreError: (any Error)?
    private(set) var hasMore = false

    @ObservationIgnored private var fetch: Fetch
    @ObservationIgnored private var cursor: Cursor?
    @ObservationIgnored private var seen: Set<Element.ID> = []
    @ObservationIgnored private var run = 0
    private static var emptyPagesInARow: Int { 5 }

    /// `fetch` gets nil for the first page. Filter inside it, with `app.visible(_:in:)`.
    init(fetch: @escaping Fetch) { self.fetch = fetch }

    /// Loads the first page. What is shown stays until the new page is there, so this also serves pull to refresh.
    /// Call from `.task(id:)` with everything the list depends on.
    func load() async {
        run += 1
        let run = run
        if items.isEmpty { phase = .loading }
        refreshError = nil
        do {
            let page = try await pages(after: nil, known: [])
            guard run == self.run else { return }
            seen = Set(page.items.map(\.id))
            items = page.items
            cursor = page.next
            hasMore = page.next != nil
            moreError = nil
            isLoadingMore = false
            phase = .loaded
        } catch is CancellationError {
            if run == self.run, items.isEmpty { phase = .idle }
        } catch {
            guard run == self.run else { return }
            // What is there stays usable, and can go on with its next page.
            if items.isEmpty { phase = .failed(error) } else { phase = .loaded; refreshError = error }
        }
    }

    /// Starts over with another question, such as a new search.
    func reset(fetch: @escaping Fetch) {
        run += 1
        self.fetch = fetch
        items = []; seen = []; cursor = nil; hasMore = false; moreError = nil; refreshError = nil; isLoadingMore = false
        phase = .idle
    }

    func loadMore() async {
        guard hasMore, !isLoadingMore, case .loaded = phase else { return }
        isLoadingMore = true
        moreError = nil
        let run = run
        defer { if run == self.run { isLoadingMore = false } }
        do {
            let page = try await pages(after: cursor, known: seen)
            guard run == self.run else { return }
            seen.formUnion(page.items.map(\.id))
            items += page.items
            cursor = page.next
            hasMore = page.next != nil
        } catch is CancellationError {} catch {
            if run == self.run { moreError = error }
        }
    }

    /// Takes an item out of the list at once, for example after the user removed it.
    func remove(_ id: Element.ID) { items.removeAll { $0.id == id } }

    private func pages(after start: Cursor?, known: Set<Element.ID>) async throws -> (items: [Element], next: Cursor?) {
        var at = start, known = known
        for _ in 0..<Self.emptyPagesInARow {
            let page = try await fetch(at)
            let new = page.items.filter { known.insert($0.id).inserted }
            if !new.isEmpty || page.next == nil { return (new, page.next) }
            at = page.next
        }
        // Everything was hidden or a repeat. The list ends here rather than asking forever.
        return ([], nil)
    }
}

extension PagedLoader where Cursor == String {
    /// For a source's own pages.
    convenience init(page: @escaping @MainActor (String?) async throws -> Page<Element>) {
        self.init(fetch: { token in
            let page = try await page(token)
            return (page.items, page.next)
        })
    }
}

/// Shows a `PagedLoader`: spinner, error with retry, empty state, or the content. Put `PagedFooter` at the end of the content.
struct PagedContent<Element: Identifiable & Sendable, Cursor: Sendable, Content: View, Empty: View>: View where Element.ID: Hashable & Sendable {
    var loader: PagedLoader<Element, Cursor>
    @ViewBuilder var content: ([Element]) -> Content
    @ViewBuilder var empty: Empty

    init(_ loader: PagedLoader<Element, Cursor>, @ViewBuilder content: @escaping ([Element]) -> Content, @ViewBuilder empty: () -> Empty) {
        self.loader = loader; self.content = content; self.empty = empty()
    }

    var body: some View {
        switch loader.phase {
        case .idle, .loading: if loader.items.isEmpty { LoadingState() } else { content(loader.items) }
        case .failed(let error): centered { ErrorState(error) { Task { await loader.load() } } }
        case .loaded: if loader.items.isEmpty { centered { empty } } else { content(loader.items) }
        }
    }

    /// Scrolls so that large text fits and pull to refresh works.
    private func centered(@ViewBuilder _ view: () -> some View) -> some View {
        ScrollView { view().padding(.top, Spacing.xxl) }.scrollBounceBehavior(.always)
    }
}

/// Loads the next page when it comes into view.
struct PagedFooter<Element: Identifiable & Sendable, Cursor: Sendable>: View where Element.ID: Hashable & Sendable {
    var loader: PagedLoader<Element, Cursor>
    init(_ loader: PagedLoader<Element, Cursor>) { self.loader = loader }

    var body: some View {
        if let error = loader.moreError {
            VStack(spacing: Spacing.s) {
                Text(ErrorText(error).message).font(.meta).foregroundStyle(Theme.secondaryText)
                Button("Try again") { Task { await loader.loadMore() } }.buttonStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(Spacing.l)
        } else if loader.hasMore {
            ProgressView().frame(maxWidth: .infinity).padding(Spacing.l).accessibilityLabel("Loading more")
                .task(id: loader.items.count) { await loader.loadMore() }
        }
    }
}
