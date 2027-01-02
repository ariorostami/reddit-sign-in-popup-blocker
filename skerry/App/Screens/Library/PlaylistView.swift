import SwiftUI

/// A saved playlist.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct PlaylistView: View {
    var id: UUID

    var body: some View {
        EmptyState("Playlist", message: "This screen is not built yet.", symbol: "hammer").screen("playlist", title: "Playlist")
    }
}
