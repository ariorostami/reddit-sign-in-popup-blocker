import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Blocked channels and commenters, and how to let them back in.
struct BlockedSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if app.blockedChannels.isEmpty && app.blockedAuthors.isEmpty {
            ScrollView {
                EmptyState("Nobody is blocked", message: "To block a channel or a commenter, open the menu of something they posted.", symbol: "hand.raised")
            }
            .screen("settings.blocked", title: SettingsPage.blocked.title)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            SettingsForm(.blocked) {
                if !app.blockedChannels.isEmpty { channels }
                if !app.blockedAuthors.isEmpty { authors }
            }
        }
    }

    private var channels: some View {
        SettingsSection("Channels", note: "Nothing from these channels appears anywhere in Skerry.") {
            ForEach(app.blockedChannels) { blocked in
                row {
                    ChannelRow(channel: blocked.channel, detail: "\(SourceText.name(blocked.channel.ref)) · \(since(blocked.blockedAt))")
                    unblockButton(blocked.channel.name) { unblock(blocked) }
                }
            }
        }
    }

    private var authors: some View {
        SettingsSection("Commenters", note: "Their comments are hidden, in lists and over videos.") {
            ForEach(app.blockedAuthors) { author in
                row {
                    SettingLabel(author.name, "\(author.source.displayName) · \(since(author.blockedAt))").accessibilityElement(children: .combine)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    unblockButton(author.name) { unblock(author) }
                }
            }
        }
    }

    /// Side by side, or with very large text one above the other.
    private func row(@ViewBuilder content: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        return layout { content() }
    }

    private func unblockButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button("Unblock", action: action).buttonStyle(.secondary).accessibilityLabel("Unblock \(name)").accessibilityIdentifier("blocked.unblock")
    }

    private func since(_ date: Date) -> String { "since \(date.formatted(date: .abbreviated, time: .omitted))" }

    private func unblock(_ blocked: BlockedChannel) {
        Task {
            guard await app.withStore({ try await $0.unblock(blocked.channel.ref) }) != nil else { return }
            app.show("\(blocked.channel.name) is no longer blocked", undo: {
                Task { await app.withStore { try await $0.block(blocked.channel, at: blocked.blockedAt) } }
            })
        }
    }

    private func unblock(_ author: BlockedAuthor) {
        Task {
            guard await app.withStore({ try await $0.unblockAuthor(author.authorID, source: author.source) }) != nil else { return }
            app.show("\(author.name) is no longer blocked", undo: { Task { await app.withStore { try await $0.block(author) } } })
        }
    }
}
