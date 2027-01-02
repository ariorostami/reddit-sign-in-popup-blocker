import SkerryModel
import SkerryStore
import SwiftUI

/// Picks or makes a playlist for some items.
struct AddToPlaylistSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var items: [MediaItem]

    @State private var playlists: [Playlist]?
    /// How many of `items` each playlist already holds.
    @State private var present: [UUID: Int] = [:]
    @State private var newName = ""
    @State private var isWorking = false
    /// A playlist that already holds some of the items. Asks what to do.
    @State private var asking: Playlist?

    var body: some View {
        NavigationStack {
            content
                .screen("addToPlaylist", title: "Add to playlist")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .confirmationDialog("Already there", isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } },
                                    titleVisibility: .visible, presenting: asking) { choices($0) } message: { Text(question($0)) }
        }
        .presentationDetents([.medium, .large])
        .task(id: app.revision(.playlists)) { await load() }
    }

    private func load() async {
        let refs = Set(items.map(\.ref))
        let found = await app.withStore { store in
            var counts: [UUID: Int] = [:]
            for ref in refs { for id in try await store.playlistIDs(containing: ref) { counts[id, default: 0] += 1 } }
            return (try await store.playlists(), counts)
        }
        guard let found else { playlists = playlists ?? []; return }
        (playlists, present) = found
    }

    // MARK: List

    @ViewBuilder private var content: some View {
        if let playlists {
            List {
                Text(items.count == 1 ? items[0].title : LibraryText.items(items.count)).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(3).libraryHeaderRow()
                newPlaylist
                if !playlists.isEmpty { LibraryHeader("Your playlists") }
                ForEach(playlists, content: row)
            }
            .listStyle(.plain)
            .disabled(isWorking)
            .scrollDismissesKeyboard(.interactively)
        } else { LoadingState() }
    }

    private var newPlaylist: some View {
        HStack(spacing: Spacing.s) {
            TextField("New playlist", text: $newName, prompt: Text("New playlist"))
                .submitLabel(.done)
                .onSubmit(create)
                .frame(minHeight: 44)
                .accessibilityIdentifier("addToPlaylist.name")
            if !newName.trimmedName.isEmpty {
                Button("Create", action: create).buttonStyle(.plain).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("addToPlaylist.create")
            }
        }
        .padding(.horizontal, Spacing.m)
        .background(Theme.surface, in: .rect(cornerRadius: 12))
        .libraryHeaderRow()
    }

    private func row(_ playlist: Playlist) -> some View {
        let count = present[playlist.id] ?? 0
        return Button { if count == 0 { add(to: playlist) } else { asking = playlist } } label: {
            HStack(spacing: Spacing.m) {
                PlaylistRow(playlist: playlist, detail: detail(playlist, count))
                if count > 0 { Image(systemName: count == uniqueCount ? "checkmark.circle.fill" : "circle.lefthalf.filled").foregroundStyle(Theme.accent).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .plainRow()
        .accessibilityIdentifier("addToPlaylist.\(playlist.id)")
    }

    private var uniqueCount: Int { Set(items.map(\.ref)).count }

    private func detail(_ playlist: Playlist, _ count: Int) -> String? {
        if count == 0 { return nil }
        let state = items.count == 1 ? "already there" : count == uniqueCount ? "all already there" : "\(count.formatted()) already there"
        return "\(LibraryText.items(playlist.itemCount)) · \(state)"
    }

    // MARK: Already there

    private func question(_ playlist: Playlist) -> String {
        if items.count == 1 { return "“\(items[0].title)” is already in “\(playlist.name)”." }
        return "“\(playlist.name)” already holds \((present[playlist.id] ?? 0).formatted()) of these items."
    }

    @ViewBuilder private func choices(_ playlist: Playlist) -> some View {
        if (present[playlist.id] ?? 0) < uniqueCount { Button("Add only the others") { add(to: playlist, skippingDuplicates: true) } }
        Button(items.count == 1 ? "Add again" : "Add all again") { add(to: playlist) }
        if items.count == 1 { Button("Remove from playlist", role: .destructive) { remove(from: playlist) } }
    }

    // MARK: Changes

    private func create() {
        let name = newName.trimmedName
        guard !name.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            guard let playlist = await app.withStore({ try await $0.createPlaylist(name: name) }) else { return dismiss() }
            await insert(into: playlist, skippingDuplicates: false)
        }
    }

    private func add(to playlist: Playlist, skippingDuplicates: Bool = false) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            defer { isWorking = false }
            await insert(into: playlist, skippingDuplicates: skippingDuplicates)
        }
    }

    /// Messages appear behind the sheet, so it closes first, also when something went wrong.
    private func insert(into playlist: Playlist, skippingDuplicates: Bool) async {
        let items = items.filter { !$0.isSensitive }
        let added = await app.withStore { store in
            let result = try await store.addToPlaylist(playlist.id, items: items, skippingDuplicates: skippingDuplicates)
            return try await store.playlistEntries(playlist.id).suffix(result.added).map(\.id)
        }
        dismiss()
        guard let added else { return }
        app.show(added.count == 1 ? "Added to “\(playlist.name)”" : "\(LibraryText.items(added.count)) added to “\(playlist.name)”", symbol: "text.badge.checkmark", undo: {
            Task { await app.withStore { _ = try await $0.removePlaylistEntries(added) } }
        })
    }

    private func remove(from playlist: Playlist) {
        let ref = items[0].ref
        Task {
            let removed = await app.withStore { store in
                let places = try await store.playlistEntries(playlist.id).filter { $0.item.ref == ref }
                return try await store.removePlaylistEntries(places.map(\.id))
            }
            dismiss()
            if removed != nil { app.show("Removed from “\(playlist.name)”", symbol: "minus.circle") }
        }
    }
}
