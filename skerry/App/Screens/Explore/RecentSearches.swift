import SkerryModel
import SkerryStore
import SwiftUI

/// Shown while typing: the link or words in the field, and earlier searches that start the same.
struct RecentSearches: View {
    @Environment(AppModel.self) private var app
    var text: String
    var search: (String) -> Void
    @State private var recent: [String] = []
    @State private var isLoaded = false
    @State private var isClearing = false

    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private struct Key: Hashable { var words: String; var revision: Int }

    var body: some View {
        Group {
            if words.isEmpty, recent.isEmpty {
                ScrollView {
                    if isLoaded {
                        EmptyState("Search every source at once", message: "Type a title, a channel or a show. A link opens directly.", symbol: "magnifyingglass")
                    }
                }
            } else {
                List {
                    if !words.isEmpty { typed }
                    if !recent.isEmpty { earlier }
                }
                .listStyle(.plain)
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .task(id: Key(words: words, revision: app.revision(.history))) { await load() }
    }

    @ViewBuilder private var typed: some View {
        let isLink = LinkText.link(words) != nil
        Button { search(words) } label: {
            Label(isLink ? "Open this link" : "Search for “\(words)”", systemImage: isLink ? "link" : "magnifyingglass")
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("search.submit")
        .plainRow()
    }

    @ViewBuilder private var earlier: some View {
        HStack {
            Text("Recent searches").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.s)
            if words.isEmpty {
                Button("Clear all") { isClearing = true }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                    .accessibilityLabel("Clear all recent searches")
                    .accessibilityIdentifier("search.clearRecent")
                    .confirmationDialog("Clear all recent searches?", isPresented: $isClearing, titleVisibility: .visible) {
                        Button("Clear all", role: .destructive) { Task { await app.withStore { try await $0.clearSearches() } } }
                    }
            }
        }
        .plainRow()
        .listRowSeparator(.hidden)
        ForEach(recent, id: \.self, content: row)
        if app.settings.searchHistoryPaused, words.isEmpty {
            Text("New searches aren't kept, because you paused search history.").font(.meta).foregroundStyle(Theme.secondaryText)
                .plainRow().listRowSeparator(.hidden)
        }
    }

    private func row(_ old: String) -> some View {
        HStack(spacing: 0) {
            Button { search(old) } label: {
                Label(old, systemImage: "clock.arrow.circlepath")
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            IconButton("Remove “\(old)”", symbol: "xmark") { remove(old) }.font(.footnote).foregroundStyle(Theme.secondaryText)
        }
        .plainRow()
        .swipeActions { Button("Remove", systemImage: "trash", role: .destructive) { remove(old) } }
    }

    private func remove(_ old: String) {
        Task { await app.withStore { try await $0.deleteSearch(old) } }
    }

    private func load() async {
        let words = words
        let found = await app.withStore { try await $0.searchSuggestions(prefix: words, limit: 20) }
        guard !Task.isCancelled else { return }
        recent = found ?? recent
        isLoaded = true
    }
}
