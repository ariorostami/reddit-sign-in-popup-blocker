import SkerryModel
import SwiftUI

/// Report something to where it comes from and to Skerry, and block it (guideline 1.2).
struct ReportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var target: ReportTarget

    var body: some View {
        NavigationStack {
            List {
                SettingsSection(note: "\(target.source.displayName) decides what stays on its site, so a report there has the most effect. Reports to Skerry help us leave out sites that don't look after theirs.") {
                    Text(target.title).font(.itemTitle).foregroundStyle(Theme.text)
                }
                SettingsSection {
                    if let url = target.webURL {
                        Button("Report on \(target.source.displayName)", systemImage: "safari") { app.openInBrowser(url) }.accessibilityHint("Opens the page in the browser. Use the report button there.")
                    }
                    Button("Tell Skerry", systemImage: "envelope") { app.openInBrowser(Self.contact(about: target)) }
                }
                SettingsSection { block.foregroundStyle(Theme.alert) }
            }
            .settingsList()
            .screen("report", title: "Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var block: some View {
        switch target {
        case .comment(let comment, let item):
            Button("Block \(comment.authorName)", systemImage: "hand.raised", role: .destructive) { app.block(author: comment, on: item.ref.source); dismiss() }
        case .item(let item):
            if let channel = item.channel { blockButton(channel) }
        case .channel(let channel, _): blockButton(channel)
        }
    }

    private func blockButton(_ channel: ChannelSummary) -> some View {
        Button("Block \(channel.name)", systemImage: "hand.raised", role: .destructive) { app.block(channel); dismiss() }
    }

    static func contact(about target: ReportTarget) -> URL {
        guard let email = Config.contactEmail else { return Config.supportURL }
        var mail = URLComponents()
        mail.scheme = "mailto"
        mail.path = email
        mail.queryItems = [URLQueryItem(name: "subject", value: "Report: \(target.title)"),
                           URLQueryItem(name: "body", value: "What is wrong with it?\n\n\n\(target.webURL?.absoluteString ?? target.id)")]
        return mail.url ?? Config.supportURL
    }
}
