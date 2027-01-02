import SkerryStore
import SwiftUI

/// Changes to a whole playlist. The library and the playlist's own screen both offer them.
enum PlaylistDialog: Hashable {
    case rename(Playlist)
    case merge(Playlist)
    case delete(Playlist)
}

extension View {
    /// Presents `dialog`. `onDelete` runs when the playlist is gone, also after it was merged into another one.
    func playlistDialogs(_ dialog: Binding<PlaylistDialog?>, onDelete: @escaping () -> Void = {}) -> some View {
        modifier(PlaylistDialogs(dialog: dialog, onDelete: onDelete))
    }

    /// Asks for the name of a new playlist and makes it.
    func newPlaylistAlert(isPresented: Binding<Bool>) -> some View { modifier(NewPlaylistAlert(isPresented: isPresented)) }
}

private struct PlaylistDialogs: ViewModifier {
    @Environment(AppModel.self) private var app
    @Binding var dialog: PlaylistDialog?
    var onDelete: () -> Void
    @State private var name = ""
    @State private var wasDeleted = false

    private var renaming: Playlist? { if case .rename(let playlist) = dialog { playlist } else { nil } }
    private var merging: Playlist? { if case .merge(let playlist) = dialog { playlist } else { nil } }
    private var deleting: Playlist? { if case .delete(let playlist) = dialog { playlist } else { nil } }

    func body(content: Content) -> some View {
        content
            .onChange(of: dialog) { if let renaming { name = renaming.name } }
            .alert("Rename playlist", isPresented: isPresented(renaming), presenting: renaming) { playlist in
                TextField("Name", text: $name)
                Button("Save") { rename(playlist) }.disabled(name.trimmedName.isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this playlist?", isPresented: isPresented(deleting), titleVisibility: .visible, presenting: deleting) { playlist in
                Button("Delete playlist", role: .destructive) { delete(playlist) }
            } message: { playlist in
                Text("“\(playlist.name)” holds \(LibraryText.items(playlist.itemCount)). Saved copies and history stay.")
            }
            .sheet(item: Binding { merging } set: { if $0 == nil { dialog = nil } }, onDismiss: {
                if wasDeleted { wasDeleted = false; onDelete() }
            }) { playlist in
                MergePlaylistSheet(source: playlist) { wasDeleted = true }.tint(Theme.accent).presentationBackground(Theme.background)
            }
    }

    private func isPresented(_ playlist: Playlist?) -> Binding<Bool> {
        Binding { playlist != nil } set: { if !$0 { dialog = nil } }
    }

    private func rename(_ playlist: Playlist) {
        let new = name.trimmedName
        guard !new.isEmpty else { return }
        Task { await app.withStore { try await $0.renamePlaylist(playlist.id, to: new) } }
    }

    private func delete(_ playlist: Playlist) {
        Task {
            guard await app.withStore({ try await $0.deletePlaylist(playlist.id) }) != nil else { return }
            app.show("“\(playlist.name)” deleted", symbol: "trash")
            onDelete()
        }
    }
}

private struct NewPlaylistAlert: ViewModifier {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New playlist", isPresented: $isPresented) {
            TextField("Name", text: $name)
            Button("Create", action: create).disabled(name.trimmedName.isEmpty)
            Button("Cancel", role: .cancel) { name = "" }
        }
    }

    private func create() {
        let new = name.trimmedName
        name = ""
        guard !new.isEmpty else { return }
        Task { await app.withStore { _ = try await $0.createPlaylist(name: new) } }
    }
}

/// Copies everything in one playlist to the end of another.
private struct MergePlaylistSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var source: Playlist
    var onSourceDeleted: () -> Void
    @State private var others: [Playlist]?
    @State private var skipsDuplicates = true
    @State private var deletesSource = false
    @State private var isMerging = false

    var body: some View {
        NavigationStack {
            content
                .screen("mergePlaylist", title: "Merge into…")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { others = await app.withStore { try await $0.playlists() }?.filter { $0.id != source.id } ?? [] }
    }

    @ViewBuilder private var content: some View {
        if let others {
            if others.isEmpty {
                ScrollView { EmptyState("No other playlist", message: "Make a second playlist first, and then merge this one into it.", symbol: "list.bullet") }
            } else { list(others) }
        } else { LoadingState() }
    }

    private func list(_ others: [Playlist]) -> some View {
        List {
            Text("Everything in “\(source.name)” goes to the end of the playlist you pick.").font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
            SettingToggle("Leave out what is already there", isOn: $skipsDuplicates).plainRow()
            SettingToggle("Delete “\(source.name)” afterwards", isOn: $deletesSource).plainRow()
            LibraryHeader("Merge into")
            ForEach(others) { playlist in
                Button { merge(into: playlist) } label: { PlaylistRow(playlist: playlist) }.buttonStyle(.plain).plainRow()
            }
        }
        .listStyle(.plain)
        .disabled(isMerging)
    }

    private func merge(into target: Playlist) {
        isMerging = true
        Task {
            defer { isMerging = false }
            let (source, skips, deletes) = (source.id, skipsDuplicates, deletesSource)
            guard let result = await app.withStore({
                try await $0.mergePlaylist(source, into: target.id, skippingDuplicates: skips, deletingSource: deletes)
            }) else { return dismiss() }
            if deletes { onSourceDeleted() }
            dismiss()
            app.show(result.added == 0 ? "Everything was already in “\(target.name)”" : "\(LibraryText.items(result.added)) added to “\(target.name)”", symbol: "arrow.triangle.merge")
        }
    }
}
