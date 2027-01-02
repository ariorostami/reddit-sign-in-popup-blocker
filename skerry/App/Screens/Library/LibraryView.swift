import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// The Library tab: what was played last, the ways in, playlists, and the space it all takes.
struct LibraryView: View {
    @Environment(AppModel.self) private var app
    @Environment(DownloadManager.self) private var downloads
    @Environment(LocalFiles.self) private var files
    @ScaledMetric(relativeTo: .callout) private var tileWidth: CGFloat = 168
    @State private var playlists: [Playlist]?
    @State private var recent: [HistoryEntry] = []
    @State private var freeBytes: Int64?
    @State private var dialog: PlaylistDialog?
    @State private var isNamingPlaylist = false
    @State private var editMode = EditMode.inactive

    var body: some View {
        List {
            if !recent.isEmpty { recentItems }
            places
            playlistRows
            storage
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .screen("library", title: "Library")
        .playlistDialogs($dialog)
        .newPlaylistAlert(isPresented: $isNamingPlaylist)
        .task(id: app.revision(.playlists)) {
            playlists = await app.withStore { try await $0.playlists() } ?? playlists ?? []
            if playlists?.isEmpty == true { editMode = .inactive }
        }
        .task(id: app.revision(.history)) {
            recent = await app.withStore { try await $0.history(HistoryQuery(limit: 12)) } ?? recent
            await app.loadProgress(for: recent.map(\.item.ref))
        }
        .task(id: downloads.usedBytes + files.usedBytes) { freeBytes = DownloadManager.freeBytes() }
    }

    // MARK: Recently played

    @ViewBuilder private var recentItems: some View {
        LibraryHeader("Recently played")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: Spacing.l) {
                ForEach(recent) { entry in
                    Button { app.open(entry.item) } label: { MediaTile(item: entry.item).frame(width: min(tileWidth, 300)) }
                        .buttonStyle(.plain)
                        .contextMenu { MediaMenu(item: entry.item) }
                        .accessibilityIdentifier("recent.\(entry.id)")
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.s)
        }
        .libraryWideRow()
    }

    // MARK: Ways in

    @ViewBuilder private var places: some View {
        place("Subscriptions", symbol: "person.2", route: .subscriptions, name: "subscriptions", detail: app.subscribedRefs.isEmpty ? nil : app.subscribedRefs.count.formatted())
        place("History", symbol: "clock", route: .history, name: "history", detail: app.settings.historyPaused ? "Paused" : nil)
        place("Downloads", symbol: "arrow.down.circle", route: .downloads, name: "downloads", detail: downloadsDetail)
        place("My Files", symbol: "folder", route: .localFiles, name: "localFiles", detail: files.files.isEmpty ? nil : files.files.count.formatted())
    }

    private var downloadsDetail: String? {
        let running = downloads.records.count { $0.state == .downloading || $0.state == .queued }
        if running > 0 { return "Saving \(running.formatted())" }
        return downloads.records.isEmpty ? nil : downloads.records.count.formatted()
    }

    private func place(_ title: String, symbol: String, route: Route, name: String, detail: String?) -> some View {
        NavigationLink(value: route) {
            LabeledContent {
                if let detail { Text(detail).monospacedDigit().foregroundStyle(Theme.secondaryText) }
            } label: {
                Label(title, systemImage: symbol).foregroundStyle(Theme.text)
            }
            .frame(minHeight: 32)
        }
        .plainRow()
        .accessibilityIdentifier("library.\(name)")
    }

    // MARK: Playlists

    @ViewBuilder private var playlistRows: some View {
        LibraryHeader("Playlists") { playlistButtons }
        if let playlists {
            ForEach(playlists, content: row).onMove { move($0, to: $1) }
            if playlists.isEmpty {
                EmptyState("No playlists yet", message: "Put videos and episodes in an order of your own. Items from every source can share a playlist.", symbol: "list.bullet",
                           actionTitle: "New playlist") { isNamingPlaylist = true }
                    .libraryWideRow()
            }
        } else {
            LoadingState().libraryWideRow()
        }
    }

    @ViewBuilder private var playlistButtons: some View {
        if editMode.isEditing {
            Button("Done") { withAnimation { editMode = .inactive } }.buttonStyle(.plain).font(.body.weight(.semibold)).foregroundStyle(Theme.accent).frame(minWidth: 44, minHeight: 44)
        } else {
            if let playlists, playlists.count > 1 {
                IconButton("Reorder playlists", symbol: "arrow.up.arrow.down") { withAnimation { editMode = .active } }.accessibilityIdentifier("library.reorder")
            }
            IconButton("New playlist", symbol: "plus") { isNamingPlaylist = true }.accessibilityIdentifier("library.newPlaylist")
        }
    }

    private func row(_ playlist: Playlist) -> some View {
        NavigationLink(value: Route.playlist(playlist.id)) { PlaylistRow(playlist: playlist) }
            .plainRow()
            .contextMenu { menu(playlist) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Not the destructive role: it takes the row away before the question is answered.
                Button("Delete", systemImage: "trash") { dialog = .delete(playlist) }.tint(Theme.kelp)
                Button("Rename", systemImage: "pencil") { dialog = .rename(playlist) }.tint(Theme.slate)
            }
            .accessibilityIdentifier("playlist.\(playlist.id)")
    }

    @ViewBuilder private func menu(_ playlist: Playlist) -> some View {
        Button("Play", systemImage: "play") { play(playlist) }.disabled(playlist.itemCount == 0)
        Button("Shuffle", systemImage: "shuffle") { play(playlist, shuffled: true) }.disabled(playlist.itemCount == 0)
        Divider()
        Button("Rename…", systemImage: "pencil") { dialog = .rename(playlist) }
        Button("Merge into…", systemImage: "arrow.triangle.merge") { dialog = .merge(playlist) }
        Button("Delete…", systemImage: "trash", role: .destructive) { dialog = .delete(playlist) }
    }

    private func play(_ playlist: Playlist, shuffled: Bool = false) {
        Task {
            guard let entries = await app.withStore({ try await $0.playlistEntries(playlist.id) }) else { return }
            app.play(entries, shuffled: shuffled)
        }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        playlists?.move(fromOffsets: offsets, toOffset: destination)
        let order = playlists?.map(\.id) ?? []
        Task { await app.withStore { try await $0.reorderPlaylists(order) } }
    }

    // MARK: Storage

    private var usedBytes: Int64 { downloads.usedBytes + files.usedBytes }

    @ViewBuilder private var storage: some View {
        LibraryHeader("Storage")
        NavigationLink(value: Route.settings(.storage)) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                Text(storageText).font(.subheadline).foregroundStyle(Theme.text)
                if let freeBytes, freeBytes > 0, usedBytes > 0 {
                    Waterline(progress: nil, marks: [.init(start: 0, end: Double(usedBytes) / Double(usedBytes + freeBytes), color: Theme.tide)])
                }
            }
            .padding(.vertical, Spacing.xs)
        }
        .plainRow()
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("library.storage")
    }

    private var storageText: String {
        var parts: [String] = []
        if downloads.usedBytes > 0 { parts.append("Downloads \(Format.fileSize(downloads.usedBytes))") }
        if files.usedBytes > 0 { parts.append("My Files \(Format.fileSize(files.usedBytes))") }
        if parts.isEmpty { parts.append("No saved media") }
        if let freeBytes { parts.append("\(Format.fileSize(freeBytes)) free on this device") }
        return parts.joined(separator: " · ")
    }
}
