import SwiftUI

/// Name, symbol and members of a subscription group.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct GroupEditorView: View {
    /// Nil makes a new group.
    var id: UUID?

    var body: some View {
        EmptyState("Group", message: "This screen is not built yet.", symbol: "hammer").screen("group", title: "Group")
    }
}
