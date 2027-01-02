import SkerryModel
import SwiftUI

/// Loads the item's details and offers its `downloads`, with the permission that allows each.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct DownloadSheet: View {
    @Environment(\.dismiss) private var dismiss
    var item: MediaItem

    var body: some View {
        NavigationStack {
            EmptyState("Download", message: "This sheet is not built yet.", symbol: "hammer")
                .screen("download", title: "Download")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
