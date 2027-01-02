import SkerryModel
import SwiftUI

/// Notifications, trims, speed and groups of a followed channel.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct ChannelOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var ref: ChannelRef

    var body: some View {
        NavigationStack {
            EmptyState("Channel options", message: "This sheet is not built yet.", symbol: "hammer")
                .screen("channelOptions", title: "Channel options")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
