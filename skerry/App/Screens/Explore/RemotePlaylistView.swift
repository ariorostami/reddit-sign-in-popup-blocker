import SkerryModel
import SwiftUI

/// A playlist on a source, opened from a link. Can be saved to the library.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct RemotePlaylistView: View {
    var name: String
    var items: [MediaItem]

    var body: some View {
        EmptyState("Playlist", message: "This screen is not built yet.", symbol: "hammer").screen("remotePlaylist", title: "Playlist")
    }
}
