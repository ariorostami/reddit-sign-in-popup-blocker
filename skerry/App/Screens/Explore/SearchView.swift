import SkerryModel
import SwiftUI

/// Search in one source or all of them. A link in the field opens directly.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @State private var model = SearchModel()
    @State private var text: String
    /// What the results are for. Nil before the first search.
    @State private var submitted: String?
    /// Nil searches every enabled source.
    @State private var source: SourceID?
    @State private var isSearching: Bool
    @FocusState private var isTyping: Bool

    // Kept for the next search.
    @AppStorage("search.scope") private var scope = SearchQuery.Scope.media
    @AppStorage("search.sort") private var sort = SearchQuery.Sort.relevance
    @AppStorage("search.length") private var length = SearchQuery.Length.any
    @AppStorage("search.age") private var age = SearchQuery.Age.any

    /// - Parameters:
    ///   - text: searched for at once when not empty.
    ///   - source: nil searches every enabled source.
    init(text: String = "", source: SourceID? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        _text = State(initialValue: text)
        _submitted = State(initialValue: text.isEmpty ? nil : text)
        _source = State(initialValue: source)
        _isSearching = State(initialValue: text.isEmpty)
    }

    var body: some View {
        content
            .pinnedBar { bar }
            .screen("search", title: "Search")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, isPresented: $isSearching, placement: .navigationBarDrawer(displayMode: .always), prompt: "Title, channel or link")
            .searchFocused($isTyping)
            .onSubmit(of: .search) { submit(text) }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { if offersFilters { filters } } }
            .task(id: request) { await run(request) }
    }

    @ViewBuilder private var content: some View {
        if app.enabledSources.isEmpty {
            ScrollView {
                EmptyState("Every source is off", message: "Turn on at least one to search.", symbol: "antenna.radiowaves.left.and.right.slash",
                           actionTitle: "Choose sources") { app.go(to: .settings(.sources)) }
            }
        } else if let submitted, submitted == text.trimmingCharacters(in: .whitespacesAndNewlines) {
            results(submitted)
        } else {
            RecentSearches(text: text, search: submit)
        }
    }

    @ViewBuilder private func results(_ words: String) -> some View {
        if picked == .youtube, app.youTubeAccess != .ready {
            ScrollView { YouTubeAccessView() }
        } else if let picked {
            if let loader = model.results[picked] {
                SourceResults(loader: loader, words: words, resetFilters: reset).id(picked)
            } else {
                ScrollView { LoadingState(label: "Searching") }
            }
        } else {
            AllResults(model: model, sources: searched, words: words, resetFilters: reset) { source = $0 }
        }
    }

    // MARK: Choices

    /// The chosen source, unless it has been turned off since.
    private var picked: SourceID? {
        if app.enabledSources.count == 1 { return app.enabledSources[0] }
        return source.flatMap { app.enabledSources.contains($0) ? $0 : nil }
    }

    /// The sources the filters and the scope are about.
    private var candidates: [SourceID] { picked.map { [$0] } ?? app.enabledSources }
    private var searched: [SourceID] { model.searchable(candidates, scope: effectiveScope, access: app.youTubeAccess) }
    /// Podcasts have only shows to find, and some sources have no channel search.
    private var offersScope: Bool { picked != .podcast && candidates.contains { model.can(.channelSearch, $0) } }
    private var effectiveScope: SearchQuery.Scope { offersScope ? scope : .media }

    private func offers(_ filter: SourceCapabilities) -> Bool { effectiveScope == .media && candidates.contains { model.can(filter, $0) } }
    private var offersFilters: Bool { offers(.searchSort) || offers(.searchLength) || offers(.searchAge) }
    private var isFiltered: Bool {
        (offers(.searchSort) && sort != .relevance) || (offers(.searchLength) && length != .any) || (offers(.searchAge) && age != .any)
    }

    private func resetFilters() {
        sort = .relevance
        length = .any
        age = .any
    }

    /// Nil when there is nothing to reset.
    private var reset: (() -> Void)? {
        guard isFiltered else { return nil }
        return { resetFilters() }
    }

    @ViewBuilder private var bar: some View {
        if app.enabledSources.count > 1 {
            FilterChips(selection: Binding { picked } set: { source = $0 }, chips: chips)
        }
        if offersScope {
            Picker("Search for", selection: $scope) {
                Text("Videos and audio").tag(SearchQuery.Scope.media)
                Text("Channels and shows").tag(SearchQuery.Scope.channels)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 480)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.s)
        }
    }

    private var chips: [FilterChips<SourceID?>.Chip] {
        var chips = [FilterChips<SourceID?>.Chip(nil, "Everywhere")]
        for source in app.enabledSources { chips.append(.init(source, source.displayName)) }
        return chips
    }

    private var filters: some View {
        Menu {
            if offers(.searchSort) { choice("Sort by", $sort, SearchQuery.Sort.allCases, \.title) }
            if offers(.searchLength) { choice("Length", $length, SearchQuery.Length.allCases, \.title) }
            if offers(.searchAge) { choice("Published", $age, SearchQuery.Age.allCases, \.title) }
            if isFiltered { Button("Reset filters", systemImage: "arrow.counterclockwise", action: resetFilters) }
        } label: {
            Label(isFiltered ? "Filters, in use" : "Filters", systemImage: isFiltered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .accessibilityIdentifier("search.filters")
    }

    private func choice<Value: Hashable>(_ title: String, _ selection: Binding<Value>, _ values: [Value], _ name: @escaping (Value) -> String) -> some View {
        Picker(title, selection: selection) {
            ForEach(values, id: \.self) { Text(name($0)).tag($0) }
        }
        .pickerStyle(.menu)
    }

    // MARK: Searching

    private struct Request: Hashable {
        var query: SearchQuery?
        var source: SourceID?
        var enabled: [SourceID]
        var servers: [String]
        var access: YouTubeAccess
    }

    private var request: Request {
        Request(query: submitted.map { SearchQuery(text: $0, scope: scope, sort: sort, length: length, age: age) },
                source: picked, enabled: app.enabledSources, servers: app.peerTubeHosts, access: app.youTubeAccess)
    }

    private func run(_ request: Request) async {
        await model.learn(from: app)
        guard var query = request.query else { return }
        query.scope = effectiveScope
        await model.search(query, in: searched, app: app)
    }

    private func submit(_ words: String) {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        isTyping = false
        if let url = LinkText.link(words) {
            app.openLink(url, fallsBackToBrowser: false)
            return
        }
        text = words
        submitted = words
        guard !app.settings.searchHistoryPaused else { return }
        Task { await app.withStore { try await $0.recordSearch(words) } }
    }
}
