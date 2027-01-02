import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// A saved playlist. The same item can be in it several times, so rows are told apart by their entry, not by their item.
struct PlaylistView: View {
    var id: UUID

    private enum Phase { case loading, ready, gone, failed(ErrorText) }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading
    @State private var playlist: Playlist?
    /// In the chosen order and matching the search, before the user's filters.
    @State private var all: [PlaylistEntry] = []
    @State private var shown: [PlaylistEntry] = []
    @State private var links = ""
    @State private var search = ""
    @State private var selection: Set<Int64> = []
    @State private var editMode = EditMode.inactive
    @State private var dialog: PlaylistDialog?
    /// Every playlist remembers its own order.
    @AppStorage private var sort: PlaylistSort
    @AppStorage private var ascending: Bool

    init(id: UUID) {
        self.id = id
        _sort = AppStorage(wrappedValue: .manual, "playlist.\(id).sort")
        _ascending = AppStorage(wrappedValue: true, "playlist.\(id).ascending")
    }

    var body: some View {
        content
            .screen("playlist", title: playlist?.name ?? "Playlist")
            .toolbar { toolbar }
            .playlistDialogs($dialog) { dismiss() }
            .task(id: Key(revision: app.revision(.playlists, .filters), sort: sort, ascending: ascending, search: search, hide: app.settings.hide)) { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: LoadingState().frame(maxHeight: .infinity)
        case .failed(let error): ScrollView { ErrorState(error) { Task { await load() } }.padding(.top, Spacing.xxl) }
        case .gone:
            ScrollView {
                EmptyState("No longer in your library", message: "This playlist was deleted.", symbol: "questionmark.circle").padding(.top, Spacing.xxl)
            }
        case .ready:
            if playlist?.itemCount == 0 {
                ScrollView {
                    EmptyState("Nothing in it yet", message: "Hold a video or an episode anywhere in Skerry and choose Add to playlist.", symbol: "text.badge.plus").padding(.top, Spacing.xxl)
                }
            } else { list }
        }
    }

    // MARK: Loading

    private struct Key: Hashable {
        var revision: Int
        var sort: PlaylistSort
        var ascending: Bool
        var search: String
        var hide: HideOptions
    }

    private func load() async {
        do {
            guard let found = try await app.store.playlist(id) else { phase = .gone; playlist = nil; return }
            let entries = try await app.store.playlistEntries(id, sort: sort, ascending: ascending, search: search)
            await app.loadProgress(for: entries.map(\.item.ref))
            guard !Task.isCancelled else { return }
            playlist = found
            all = entries
            shown = entries.filter { app.filter.explain($0.item, in: .playlist, isWatched: { app.isWatched($0) }) == nil }
            links = Self.links(in: shown)
            selection.formIntersection(shown.map(\.id))
            if found.itemCount == 0 { stopEditing() }
            phase = .ready
        } catch {
            guard !Task.isCancelled else { return }
            if case .ready = phase { app.show(error) } else { phase = .failed(ErrorText(error)) }
        }
    }

    /// Title and address of each item, in the order shown. The user's own files have no address.
    static func links(in entries: [PlaylistEntry]) -> String {
        entries.compactMap { entry in
            guard entry.item.ref.source != .local, let url = entry.item.webURL else { return nil }
            return "\(entry.item.title)\n\(url.absoluteString)"
        }.joined(separator: "\n\n")
    }

    // MARK: List

    private var canReorder: Bool { sort == .manual && ascending && search.trimmedName.isEmpty }

    private var reorder: ((IndexSet, Int) -> Void)? { canReorder ? { move($0, to: $1) } : nil }

    private var list: some View {
        List(selection: $selection) {
            PlaylistHeader(entries: shown, total: playlist?.itemCount ?? 0, isEditing: editMode.isEditing)
            ForEach(shown) { row($0) }.onMove(perform: reorder)
            if shown.isEmpty, all.isEmpty {
                EmptyState("No matches", message: "Nothing in this playlist has “\(search.trimmedName)” in its title or channel name.", symbol: "magnifyingglass").libraryWideRow()
            }
            if shown.count < all.count {
                LibraryNotice(text: "\(LibraryText.items(all.count - shown.count)) hidden by your filters.", symbol: "line.3.horizontal.decrease", actionTitle: "Filters") {
                    app.go(to: .settings(.filters))
                }
            }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Title or channel")
        .safeAreaInset(edge: .bottom, spacing: 0) { if editMode.isEditing { selectionBar } }
    }

    @ViewBuilder private func row(_ entry: PlaylistEntry) -> some View {
        let note = sort == .added ? "Added \(Format.relative(entry.addedAt))" : nil
        if editMode.isEditing {
            // Without a button around it, a tap selects the row.
            MediaRow(item: entry.item, note: note).plainRow()
        } else {
            Button { app.play(shown, from: entry) } label: { MediaRow(item: entry.item, note: note) }
                .buttonStyle(.plain)
                .mediaActions(entry.item, extra: actions(for: entry))
                .plainRow()
                .accessibilityIdentifier("media.\(entry.item.id)")
        }
    }

    private func actions(for entry: PlaylistEntry) -> [MediaAction] {
        var actions = [MediaAction(title: "Remove from playlist", symbol: "minus.circle", isDestructive: true, isSwipe: true) { remove([entry.id]) }]
        if canReorder, shown.count > 1 {
            if entry.id != shown.first?.id { actions.append(MediaAction(title: "Move to the top", symbol: "arrow.up.to.line") { move(entry, toTop: true) }) }
            if entry.id != shown.last?.id { actions.append(MediaAction(title: "Move to the end", symbol: "arrow.down.to.line") { move(entry, toTop: false) }) }
        }
        return actions
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation { stopEditing() } } }
        } else if let playlist {
            if playlist.itemCount > 1 { ToolbarItem(placement: .topBarTrailing) { sortMenu } }
            ToolbarItem(placement: .topBarTrailing) { moreMenu(playlist) }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) { ForEach(PlaylistSort.allCases, id: \.self) { Text($0.title).tag($0) } }
            Picker("Direction", selection: $ascending) {
                Text(sort.directions.up).tag(true)
                Text(sort.directions.down).tag(false)
            }
        } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            .accessibilityIdentifier("playlist.sort")
    }

    private func moreMenu(_ playlist: Playlist) -> some View {
        Menu {
            if !shown.isEmpty {
                Button(canReorder ? "Select and reorder" : "Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } }
                Divider()
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { app.playNext(shown.map(\.item)) }
                Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") { app.playLast(shown.map(\.item)) }
                if !links.isEmpty { ShareLink("Share links as text", item: links, subject: Text(playlist.name)) }
                Divider()
            }
            Button("Rename…", systemImage: "pencil") { dialog = .rename(playlist) }
            if playlist.itemCount > 0 {
                Button("Remove duplicates", systemImage: "square.on.square.dashed") { [id] in remove { try await $0.removeDuplicates(from: id) } }
                Button("Remove watched", systemImage: "checkmark.circle.badge.xmark") { [id] in remove { try await $0.removeWatched(from: id) } }
                Button("Merge into…", systemImage: "arrow.triangle.merge") { dialog = .merge(playlist) }
            }
            Divider()
            Button("Delete playlist…", systemImage: "trash", role: .destructive) { dialog = .delete(playlist) }
        } label: { Label("More", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("playlist.more")
    }

    // MARK: Selection

    private func stopEditing() {
        editMode = .inactive
        selection = []
    }

    private var selectedItems: [MediaItem] { shown.filter { selection.contains($0.id) }.map(\.item) }

    private var selectionBar: some View {
        LibrarySelectionBar(count: selection.count, total: shown.count) {
            selection = selection.count == shown.count ? [] : Set(shown.map(\.id))
        } actions: {
            IconButton("Add to playlist", symbol: "text.badge.plus") { app.sheet = .addToPlaylist(selectedItems) }
            IconButton("Remove from playlist", symbol: "trash") { remove(Array(selection)) }
            Menu {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { app.playNext(selectedItems) }
                Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") { app.playLast(selectedItems) }
                Divider()
                Button("Mark as watched", systemImage: "checkmark.circle") { app.setWatched(true, selectedItems) }
                Button("Mark as not watched", systemImage: "circle") { app.setWatched(false, selectedItems) }
            } label: { Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                .accessibilityLabel("More for the selection")
        }
    }

    // MARK: Changes

    private func remove(_ ids: [Int64]) { remove { try await $0.removePlaylistEntries(ids) } }

    /// Runs something that takes entries out, and offers to put back whatever is gone.
    private func remove(_ work: @escaping @Sendable (LibraryStore) async throws -> Int) {
        Task { [id] in
            guard let gone = await app.withStore({ store in
                let before = try await store.playlistEntries(id)
                _ = try await work(store)
                let kept = Set(try await store.playlistEntries(id).map(\.id))
                return before.enumerated().filter { !kept.contains($0.element.id) }.map { (place: $0.offset, entry: $0.element) }
            }) else { return }
            guard !gone.isEmpty else { return app.show("There was nothing to remove", symbol: "checkmark.circle") }
            app.show("\(LibraryText.items(gone.count)) removed", symbol: "minus.circle", undo: {
                Task {
                    await app.withStore { store in
                        // First to last, so that each place counts the ones already back.
                        for (place, entry) in gone {
                            try await store.addToPlaylist(id, items: [entry.item], at: entry.addedAt)
                            if let new = try await store.playlistEntries(id).last { try await store.movePlaylistEntry(new.id, to: place) }
                        }
                    }
                }
            })
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        let moved = offsets.map { shown[$0].id }
        shown.move(fromOffsets: offsets, toOffset: destination)
        savePlaces(of: moved)
    }

    private func move(_ entry: PlaylistEntry, toTop: Bool) {
        guard let index = shown.firstIndex(where: { $0.id == entry.id }) else { return }
        withAnimation { move([index], to: toTop ? 0 : shown.count) }
    }

    private func savePlaces(of moved: [Int64]) {
        let moves = Self.moves(of: moved, in: shown.map(\.id), full: all.map(\.id))
        Task {
            await app.withStore { store in for (entry, place) in moves { try await store.movePlaylistEntry(entry, to: place) } }
            await load()
        }
    }

    /// Single moves that bring `full` into the order of `shown`. `shown` can lack entries that the filters hide, so each moved
    /// entry goes right before the one that now follows it. The last goes first, because the others may follow on it.
    static func moves(of moved: [Int64], in shown: [Int64], full: [Int64]) -> [(entry: Int64, place: Int)] {
        var order = full
        return moved.reversed().map { entry in
            order.removeAll { $0 == entry }
            let next = shown.firstIndex(of: entry).flatMap { shown.dropFirst($0 + 1).first }
            let place = next.flatMap(order.firstIndex(of:)) ?? order.count
            order.insert(entry, at: place)
            return (entry, place)
        }
    }
}

/// How much there is, and the ways to start it.
private struct PlaylistHeader: View {
    @Environment(AppModel.self) private var app
    var entries: [PlaylistEntry]
    /// Entries in the whole playlist, which is more than `entries` during a search.
    var total: Int
    var isEditing: Bool

    var body: some View {
        let next = resumeEntry
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(summary).font(.subheadline).foregroundStyle(Theme.secondaryText)
                if let next, !isEditing { Text("Next: \(next.item.title)").font(.meta).foregroundStyle(Theme.mark).lineLimit(2) }
            }
            .accessibilityElement(children: .combine)
            if !entries.isEmpty, !isEditing {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.s) { main(next); others(next) }
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        main(next)
                        HStack(spacing: Spacing.s) { others(next) }
                    }
                    VStack(alignment: .leading, spacing: Spacing.s) { main(next); others(next) }
                }
            }
        }
        .libraryHeaderRow()
    }

    @ViewBuilder private func main(_ next: PlaylistEntry?) -> some View {
        if let next {
            Button("Resume", systemImage: "play.fill") { app.play(entries, from: next) }.buttonStyle(.primary).accessibilityIdentifier("playlist.resume")
        } else {
            Button("Play", systemImage: "play.fill") { app.play(entries) }.buttonStyle(.primary).accessibilityIdentifier("playlist.play")
        }
    }

    @ViewBuilder private func others(_ next: PlaylistEntry?) -> some View {
        if next != nil { Button("From the start") { app.play(entries) }.buttonStyle(.secondary).accessibilityIdentifier("playlist.play") }
        Button("Shuffle", systemImage: "shuffle") { app.play(entries, shuffled: true) }.buttonStyle(.secondary).accessibilityIdentifier("playlist.shuffle")
    }

    private var summary: String {
        let known = entries.compactMap(\.item.duration)
        let isPart = entries.count < total
        let text = LibraryText.summary(count: isPart ? total : entries.count, length: known.reduce(0, +), unknown: entries.count - known.count)
        return isPart ? "\(entries.count.formatted()) of \(text)" : text
    }

    /// The item that was played last, or the one to watch after it when that is finished. Nil when nothing in here was played.
    private var resumeEntry: PlaylistEntry? {
        var latest: (index: Int, progress: WatchProgress)?
        for (index, entry) in entries.enumerated() {
            guard let progress = app.progress(of: entry.item.ref), progress.updatedAt > latest?.progress.updatedAt ?? .distantPast else { continue }
            latest = (index, progress)
        }
        guard let latest else { return nil }
        if !latest.progress.isWatched { return entries[latest.index] }
        return entries.dropFirst(latest.index + 1).first { !app.isWatched($0.item.ref) && $0.item.kind != .upcoming }
    }
}

extension PlaylistSort {
    fileprivate var title: String {
        switch self {
        case .manual: "Your order"
        case .title: "Title"
        case .duration: "Length"
        case .published: "Published"
        case .added: "Added"
        case .channel: "Channel"
        }
    }
    fileprivate var directions: (up: String, down: String) {
        switch self {
        case .manual: ("First to last", "Last to first")
        case .title, .channel: ("A to Z", "Z to A")
        case .duration: ("Shortest first", "Longest first")
        case .published, .added: ("Oldest first", "Newest first")
        }
    }
}
