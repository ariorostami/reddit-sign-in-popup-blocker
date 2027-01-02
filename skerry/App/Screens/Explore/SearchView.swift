import SkerryModel
import SwiftUI

/// Search across sources, with suggestions and filters.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct SearchView: View {
    /// Searched for at once when not empty.
    var text = ""
    /// Nil searches every enabled source.
    var source: SourceID?

    var body: some View {
        EmptyState("Search", message: "This screen is not built yet.", symbol: "hammer").screen("search", title: "Search")
    }
}
