import SkerryModel
import SwiftUI

/// Picks or makes a playlist for some items.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct AddToPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    var items: [MediaItem]

    var body: some View {
        NavigationStack {
            EmptyState("Add to playlist", message: "This sheet is not built yet.", symbol: "hammer")
                .screen("addToPlaylist", title: "Add to playlist")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
