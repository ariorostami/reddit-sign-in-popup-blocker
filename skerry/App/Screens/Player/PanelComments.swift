import Observation
import SkerryLogic
import SkerryModel
import SwiftUI
import UIKit

/// The comments of one item and the replies that were opened. Lives in the panel, so that looking at another tab doesn't load them again.
@MainActor @Observable
final class PanelComments {
    private(set) var loader: PagedLoader<Comment, String>?
    private(set) var replies: [Comment.ID: PagedLoader<Comment, String>] = [:]
    private(set) var expanded: Set<Comment.ID> = []
    @ObservationIgnored private var ref: MediaRef?
    @ObservationIgnored private var source: (any MediaSource)?

    func open(_ ref: MediaRef, from source: any MediaSource) async {
        if ref != self.ref || loader == nil {
            self.ref = ref
            self.source = source
            replies = [:]
            expanded = []
            loader = PagedLoader<Comment, String>(page: { try await source.comments(ref, page: $0) })
        }
        guard let loader else { return }
        if case .loaded = loader.phase { return }
        await loader.load()
    }

    func toggleReplies(of id: Comment.ID) {
        if expanded.remove(id) != nil { return }
        expanded.insert(id)
        guard replies[id] == nil, let ref, let source else { return }
        let loader = PagedLoader<Comment, String>(page: { try await source.replies(ref, commentID: id, page: $0) })
        replies[id] = loader
        Task { await loader.load() }
    }
}

struct PanelCommentList: View {
    @Environment(AppModel.self) private var app
    var item: MediaItem
    var comments: PanelComments

    var body: some View {
        if let loader = comments.loader {
            if loader.items.isEmpty { PanelListState(loader: loader).panelRow() } else { rows(loader) }
        } else {
            LoadingState(label: "Loading comments").panelRow()
        }
    }

    /// Filters apply while showing rather than while loading, so blocking someone hides them at once.
    @ViewBuilder private func rows(_ loader: PagedLoader<Comment, String>) -> some View {
        let shown = app.filter.apply(loader.items)
        if shown.isEmpty, !loader.hasMore {
            EmptyState("Nothing to show", message: "Your filters hide every comment here.", symbol: "line.3.horizontal.decrease").panelRow()
        }
        ForEach(shown) { comment in
            PanelCommentRow(comment: comment, item: item, isOpen: comments.expanded.contains(comment.id)) { comments.toggleReplies(of: comment.id) }.plainRow()
            if comments.expanded.contains(comment.id), let replies = comments.replies[comment.id] { PanelReplies(loader: replies, item: item) }
        }
        PagedFooter(loader).panelRow()
    }
}

/// What to show while there are no comments yet, or none at all.
private struct PanelListState: View {
    var loader: PagedLoader<Comment, String>
    var body: some View {
        switch loader.phase {
        case .idle, .loading: LoadingState(label: "Loading comments")
        case .failed(let error): ErrorState(error) { Task { await loader.load() } }
        case .loaded: EmptyState("No comments", message: "Nobody has written anything, or comments are turned off.", symbol: "text.bubble")
        }
    }
}

private struct PanelReplies: View {
    @Environment(AppModel.self) private var app
    var loader: PagedLoader<Comment, String>
    var item: MediaItem

    var body: some View {
        ForEach(app.filter.apply(loader.items)) { reply in
            PanelCommentRow(comment: reply, item: item).padding(.leading, Spacing.xl).plainRow()
        }
        state.padding(.leading, Spacing.xl).panelRow()
    }

    @ViewBuilder private var state: some View {
        switch loader.phase {
        case .idle, .loading: ProgressView().frame(maxWidth: .infinity, minHeight: 44).accessibilityLabel("Loading replies")
        case .failed(let error): again(ErrorText(error).message, "Try again") { await loader.load() }
        case .loaded:
            if loader.isLoadingMore {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44).accessibilityLabel("Loading replies")
            } else if let error = loader.moreError {
                again(ErrorText(error).message, "Try again") { await loader.loadMore() }
            } else if loader.hasMore {
                // On demand, because each page may count against the user's own daily limit.
                again(nil, "More replies") { await loader.loadMore() }
            } else if loader.items.isEmpty {
                Text("These replies are gone.").font(.meta).foregroundStyle(Theme.secondaryText)
            }
        }
    }

    private func again(_ message: String?, _ title: String, action: @escaping @MainActor () async -> Void) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            if let message { Text(message).font(.meta).foregroundStyle(Theme.secondaryText) }
            Button(title) { Task { await action() } }.buttonStyle(.secondary)
        }
    }
}

struct PanelCommentRow: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var comment: Comment
    var item: MediaItem
    var isOpen = false
    /// Nil for a reply, which has no replies of its own.
    var toggleReplies: (() -> Void)?

    private var author: ChannelSummary {
        ChannelSummary(ref: ChannelRef(item.ref.source, host: item.ref.host, id: comment.authorID), name: name, avatarURL: comment.avatarURL)
    }
    private var name: String { comment.authorName.isEmpty ? "Someone" : comment.authorName }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.s) {
                Avatar(channel: author, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    if let date = comment.publishedAt { Text(Format.relative(date)).font(.meta).foregroundStyle(Theme.secondaryText) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                PanelMenu("Comment by \(name)", symbol: "ellipsis") { menu }.foregroundStyle(Theme.secondaryText)
            }
            LinkedText(comment.text, duration: player.duration).font(.body).foregroundStyle(Theme.text)
            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comment.\(comment.id)")
    }

    private var footer: some View {
        HStack(spacing: Spacing.l) {
            if let likes = comment.likeCount, likes > 0 {
                Label(Format.count(likes), systemImage: "hand.thumbsup")
                    .font(.meta).foregroundStyle(Theme.secondaryText)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(panelCount(likes, "like"))
            }
            if comment.replyCount > 0, let toggleReplies {
                Button(action: toggleReplies) {
                    Label(comment.replyCount == 1 ? "1 reply" : "\(Format.count(comment.replyCount)) replies", systemImage: isOpen ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mark)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Hides them" : "Shows them")
                .accessibilityIdentifier("comment.\(comment.id).replies")
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Copy text", systemImage: "doc.on.doc") {
            UIPasteboard.general.string = comment.text
            app.show("Comment copied", symbol: "doc.on.doc")
        }
        Divider()
        if !comment.authorID.isEmpty {
            Button("Block \(name)", systemImage: "hand.raised", role: .destructive) { app.block(author: comment, on: item.ref.source) }
        }
        Button("Report…", systemImage: "exclamationmark.bubble", role: .destructive) { app.report(.comment(comment, on: item)) }
    }
}
