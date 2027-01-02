import SkerryLogic
import SkerryModel
import SwiftUI

/// A playlist on a source, opened from a link. Can be saved to the library.
struct RemotePlaylistView: View {
    @Environment(AppModel.self) private var app
    var name: String
    var items: [MediaItem]
    @State private var isNaming = false
    @State private var newName = ""
    @State private var isSaving = false
    /// The playlist it was saved as.
    @State private var saved: UUID?

    private struct Entry: Identifiable { var id: Int; var item: MediaItem }

    /// A playlist may hold the same item twice, so a row is named by its place.
    private var shown: [Entry] { app.filter.apply(items, in: .playlist).enumerated().map { Entry(id: $0.offset, item: $0.element) } }

    var body: some View {
        list(shown)
            .screen("remotePlaylist", title: name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("More", systemImage: "ellipsis.circle") { menu }.disabled(items.isEmpty).accessibilityIdentifier("remotePlaylist.menu")
                }
            }
            .alert("Save playlist", isPresented: $isNaming) {
                TextField("Name", text: $newName)
                Button("Save") { save() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It becomes a playlist of your own. Later changes on the source don't reach it.") }
            .task { await app.loadProgress(for: items.map(\.ref)) }
    }

    private func list(_ shown: [Entry]) -> some View {
        List {
            header(shown.map(\.item)).plainRow().listRowSeparator(.hidden)
            if shown.isEmpty {
                EmptyState(items.isEmpty ? "This playlist is empty" : "Everything here is hidden", message: items.isEmpty ? "The source sent no items for it." : "Your filters and blocks hide all of its items.",
                           symbol: "list.bullet").plainRow().listRowSeparator(.hidden)
            }
            ForEach(shown) { entry in
                Button { app.open(entry.item, in: shown.map(\.item)) } label: { MediaRow(item: entry.item) }
                    .buttonStyle(.plain)
                    .mediaActions(entry.item)
                    .accessibilityIdentifier("media.\(entry.item.id)")
                    .plainRow()
            }
        }
        .listStyle(.plain)
    }

    private func header(_ shown: [MediaItem]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(name).font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(facts(shown)).font(.meta).foregroundStyle(Theme.secondaryText)
            }
            FittingRow {
                Button("Play all", systemImage: "play.fill") { app.startList(shown) }
                    .buttonStyle(.primary)
                    .disabled(shown.isEmpty)
                    .accessibilityIdentifier("remotePlaylist.playAll")
                Button("Shuffle", systemImage: "shuffle") { app.startList(shown, shuffled: true) }
                    .buttonStyle(.secondary)
                    .disabled(shown.isEmpty)
                saveButton
            }
            if isCut {
                Text("Without your own key, YouTube gives only the first 15 videos of a playlist.").font(.meta).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var saveButton: some View {
        if let saved {
            Button("Open saved copy", systemImage: "checkmark") { app.go(to: .playlist(saved)) }.buttonStyle(.secondary)
        } else {
            Button("Save", systemImage: "square.and.arrow.down") {
                newName = name
                isNaming = true
            }
            .buttonStyle(.secondary)
            .disabled(items.isEmpty || isSaving)
            .accessibilityLabel("Save playlist to your library")
            .accessibilityIdentifier("remotePlaylist.save")
        }
    }

    @ViewBuilder private var menu: some View {
        let list = shown.map(\.item)
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { app.playNext(list) }
        Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") { app.playLast(list) }
        Button("Add to another playlist…", systemImage: "text.badge.plus") { app.sheet = .addToPlaylist(list) }
    }

    private func facts(_ shown: [MediaItem]) -> String {
        var parts = [shown.count == 1 ? "1 item" : "\(shown.count) items"]
        let length = shown.compactMap(\.duration).reduce(0, +)
        // Part of a length would be misleading.
        if length > 0, shown.allSatisfy({ $0.duration != nil }) {
            parts.append(Duration.seconds(length).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
        }
        if shown.count < items.count { parts.append("\(items.count - shown.count) hidden by your filters") }
        return parts.joined(separator: " · ")
    }

    private var isCut: Bool { !app.hasAPIKey && items.count == 15 && items[0].ref.source == .youtube }

    private func save() {
        let typed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = typed.isEmpty ? name : typed, items = items
        isSaving = true
        Task {
            defer { isSaving = false }
            let id = await app.withStore { store in
                let playlist = try await store.createPlaylist(name: name)
                do { try await store.addToPlaylist(playlist.id, items: items) } catch {
                    try? await store.deletePlaylist(playlist.id)
                    throw error
                }
                return playlist.id
            }
            guard let id else { return }
            saved = id
            app.show("Saved as “\(name)”")
        }
    }
}
