import SkerryModel
import SwiftUI

/// Below the picture in both tiers: title, actions, and tabs for description, chapters, segments, comments, related items and the queue.
/// It scrolls by itself, so give it all the space that is left.
struct PlayerDetailPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    /// Puts Skerry's controls for YouTube at the top, where they scroll along. For text so large that they would leave no room.
    var showsYouTubeControls = false
    @State private var chosen = PanelTab.description
    @State private var comments = PanelComments()
    /// A segment being marked. Kept here so that it survives a look at another tab.
    @State private var draft: PanelSegmentDraft?

    private static let top = "top"

    var body: some View {
        if let item = player.item { panel(item) } else { Color.clear }
    }

    private func panel(_ item: MediaItem) -> some View {
        let tabs = tabs(for: item)
        let tab = tabs.contains(chosen) ? chosen : tabs[0]
        return ScrollViewReader { scroll in
            list(item, tabs: tabs, tab: tab)
                .onChange(of: item.ref) { if tab != .queue { scroll.scrollTo(Self.top, anchor: .top) } }
        }
        .task(id: CommentsKey(ref: item.ref, isShown: tab == .comments, hasKey: app.hasAPIKey)) {
            if tab == .comments, let source = try? app.source(item.ref.source) { await comments.open(item.ref, from: source) }
        }
    }

    private struct CommentsKey: Hashable { var ref: MediaRef; var isShown: Bool; var hasKey: Bool }

    private func list(_ item: MediaItem, tabs: [PanelTab], tab: PanelTab) -> some View {
        List {
            Section {
                if showsYouTubeControls { YouTubeControls().panelRow() }
                PanelHeader(item: item).panelRow().id(Self.top)
            }
            Section {
                content(tab, item)
            } header: {
                FilterChips(selection: Binding { tab } set: { chosen = $0 }, chips: tabs.map { .init($0, $0.title) })
                    .textCase(nil)
                    .background(Theme.background)
                    .overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5) }
                    .listRowInsets(EdgeInsets())
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("panel.tabs")
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(0)
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
    }

    @ViewBuilder private func content(_ tab: PanelTab, _ item: MediaItem) -> some View {
        switch tab {
        case .description: PanelDescription(item: item).panelRow()
        case .chapters: PanelChapters()
        case .segments: PanelSegments(item: item, draft: $draft)
        case .comments: PanelCommentList(item: item, comments: comments)
        case .related: PanelRelated()
        case .queue: PanelQueue()
        }
    }

    /// Tabs with something in them, less those the user has hidden in Settings.
    private func tabs(for item: MediaItem) -> [PanelTab] {
        let hidden = app.settings.hiddenDetailSections
        return PanelTab.allCases.filter { tab in
            if let section = tab.section, hidden.contains(section) { return false }
            switch tab {
            case .description, .queue: return true
            case .chapters: return !player.chapters.isEmpty
            case .segments: return item.kind != .live
            // YouTube says whether there are comments only to those with a key. The tab explains that.
            case .comments: return item.ref.source == .youtube || player.detail?.hasComments == true
            case .related: return !player.related.isEmpty
            }
        }
    }
}
