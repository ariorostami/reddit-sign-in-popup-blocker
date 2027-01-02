import SkerryLogic
import SkerryModel
import SwiftUI

/// The chapters, with the current one marked.
struct PanelChapters: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let chapters = player.chapters
        ForEach(chapters.indices, id: \.self) { index in PanelChapterRow(chapter: chapters[index], index: index).plainRow() }
    }
}

/// On its own, because it follows the time.
private struct PanelChapterRow: View {
    @Environment(PlayerModel.self) private var player
    var chapter: Chapter
    var index: Int

    var body: some View {
        let isCurrent = player.currentChapter == chapter
        let title = chapter.title.isEmpty ? "Chapter \(index + 1)" : chapter.title
        Button { player.seek(to: chapter.start) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                Text(Format.duration(chapter.start)).font(.clock).foregroundStyle(Theme.mark).frame(minWidth: 52, alignment: .leading)
                Text(title).font(.body.weight(isCurrent ? .semibold : .regular)).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                if isCurrent { Image(systemName: "play.fill").font(.caption).foregroundStyle(Theme.accent) }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), at \(Format.spokenDuration(chapter.start) ?? "the start")")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("chapter.\(index)")
    }
}

/// What the source thinks goes with this item, less what the user's filters hide.
struct PanelRelated: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player

    var body: some View {
        var seen: Set<String> = []
        let items = player.related.filter { seen.insert($0.id).inserted }
        return ForEach(items) { item in
            Button { open(item) } label: { MediaRow(item: item) }
                .buttonStyle(.plain)
                .plainRow()
                .mediaActions(item)
                .accessibilityIdentifier("related.\(item.id)")
        }
    }

    /// Goes in front of what is still queued rather than throwing it away.
    private func open(_ item: MediaItem) {
        guard item.kind != .upcoming, !player.queue.upcoming.isEmpty else { app.open(item); return }
        player.insertNext([item])
        player.next()
    }
}
