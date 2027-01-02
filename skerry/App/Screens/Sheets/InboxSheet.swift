import SwiftUI

/// Several links shared to Skerry while it was closed.
struct InboxSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var links: [URL]

    var body: some View {
        NavigationStack {
            List(links, id: \.self) { link in
                Button {
                    app.afterSheet = { app.openLink(link, fallsBackToBrowser: false) }
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link.host() ?? "Link").font(.itemTitle).foregroundStyle(Theme.text)
                        Text(link.absoluteString).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(2)
                    }
                }
                .plainRow()
            }
            .listStyle(.plain)
            .screenBackground()
            .navigationTitle("Shared links")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
