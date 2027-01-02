import Observation
import SkerryModel

/// Searches, one list per source, so that a slow or broken source doesn't hold up the others.
@MainActor @Observable
final class SearchModel {
    typealias Results = PagedLoader<SearchResult, String>

    private(set) var results: [SourceID: Results] = [:]
    /// Empty until `learn` has run.
    private(set) var capabilities: [SourceID: SourceCapabilities] = [:]
    @ObservationIgnored private var asked: [SourceID: SearchQuery] = [:]

    /// Asks what each source can do now. YouTube's answer depends on the key.
    func learn(from app: AppModel) async {
        for source in app.enabledSources {
            guard let known = try? app.source(source) else { continue }
            capabilities[source] = await known.capabilities
        }
    }

    func can(_ capability: SourceCapabilities, _ source: SourceID) -> Bool { capabilities[source]?.contains(capability) ?? false }

    /// Which of `candidates` answer a search in this scope.
    func searchable(_ candidates: [SourceID], scope: SearchQuery.Scope, access: YouTubeAccess) -> [SourceID] {
        candidates.filter { can(.search, $0) && (scope == .media || can(.channelSearch, $0)) && ($0 != .youtube || access == .ready) }
    }

    /// Asks each source, unless it has already answered the same question. Every YouTube search counts against the user's daily limit.
    func search(_ query: SearchQuery, in sources: [SourceID], app: AppModel) async {
        var waiting: [Results] = []
        for source in sources {
            let query = Self.narrowed(query, for: source, capabilities[source] ?? [])
            if let known = results[source], asked[source] == query, case .loaded = known.phase { continue }
            let fetch: Results.Fetch = { token in
                let page = try await app.source(source).search(query, page: token)
                return (await app.visible(page.items), page.next)
            }
            if let known = results[source] { known.reset(fetch: fetch) } else { results[source] = Results(fetch: fetch) }
            asked[source] = query
            if let loader = results[source] { waiting.append(loader) }
        }
        await withTaskGroup(of: Void.self) { group in
            for loader in waiting { group.addTask { await loader.load() } }
        }
    }

    /// Leaves out what the source would ignore, so that changing a filter asks only the sources that know it.
    static func narrowed(_ query: SearchQuery, for source: SourceID, _ capabilities: SourceCapabilities) -> SearchQuery {
        var query = query
        // Podcasts are always searched by show.
        if source == .podcast { query.scope = .channels }
        let isMedia = query.scope == .media
        if !isMedia || !capabilities.contains(.searchSort) { query.sort = .relevance }
        if !isMedia || !capabilities.contains(.searchLength) { query.length = .any }
        if !isMedia || !capabilities.contains(.searchAge) { query.age = .any }
        return query
    }
}

extension SearchQuery.Sort {
    var title: String {
        switch self {
        case .relevance: "Best match"
        case .newest: "Newest"
        case .mostViewed: "Most viewed"
        }
    }
}

extension SearchQuery.Length {
    var title: String {
        switch self {
        case .any: "Any length"
        case .short: "Under 4 minutes"
        case .medium: "4 to 20 minutes"
        case .long: "Over 20 minutes"
        }
    }
}

extension SearchQuery.Age {
    var title: String {
        switch self {
        case .any: "Any time"
        case .day: "Past day"
        case .week: "Past week"
        case .month: "Past month"
        case .year: "Past year"
        }
    }
}
