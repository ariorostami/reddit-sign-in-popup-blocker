import SkerryLogic
import SkerryModel
import SwiftUI

/// An action that only one screen offers, such as "Remove from playlist".
struct MediaAction: Identifiable {
    var id: String { title }
    var title: String
    var symbol: String
    var isDestructive = false
    /// Also offer it when the row is swiped from the end.
    var isSwipe = false
    var perform: @MainActor () -> Void
}

/// Everything a user can do with an item. Use it inside any `Menu` or `.contextMenu`.
struct MediaMenu: View {
    @Environment(AppModel.self) private var app
    var item: MediaItem
    var extra: [MediaAction] = []

    var body: some View {
        ForEach(extra) { action in Button(action.title, systemImage: action.symbol, role: action.isDestructive ? .destructive : nil, action: action.perform) }
        if !extra.isEmpty { Divider() }
        Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { app.playNext([item]) }
        Button("Add to queue", systemImage: "text.line.last.and.arrowtriangle.forward") { app.playLast([item]) }
        Button("Add to playlist…", systemImage: "text.badge.plus") { app.sheet = .addToPlaylist([item]) }
        if item.ref.source.usesNativePlayer, item.ref.source != .local { Button("Download…", systemImage: "arrow.down.circle") { app.sheet = .download(item) } }
        Divider()
        let isWatched = app.isWatched(item.ref)
        Button(isWatched ? "Mark as not watched" : "Mark as watched", systemImage: isWatched ? "circle" : "checkmark.circle") { app.setWatched(!isWatched, [item]) }
        if let channel = item.channel { Button("Go to \(channel.name)", systemImage: "person.crop.circle") { app.go(to: .channel(channel.ref)) } }
        if let url = app.shareURL(for: item) { ShareLink(item: url, subject: Text(item.title)) }
        if item.ref.source != .local {
            Divider()
            if let channel = item.channel { Button("Block \(channel.name)", systemImage: "hand.raised", role: .destructive) { app.block(channel) } }
            Button("Report…", systemImage: "exclamationmark.bubble", role: .destructive) { app.report(.item(item)) }
        }
    }
}

extension View {
    /// The context menu, VoiceOver actions and, inside a `List`, the swipes of an item.
    func mediaActions(_ item: MediaItem, extra: [MediaAction] = []) -> some View { modifier(MediaActions(item: item, extra: extra)) }

    /// A list row in Skerry's look: no boxes, only whitespace and hairlines.
    func plainRow() -> some View {
        listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: Spacing.s, leading: Spacing.l, bottom: Spacing.s, trailing: Spacing.l))
            .listRowSeparatorTint(Theme.hairline)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
}

private struct MediaActions: ViewModifier {
    @Environment(AppModel.self) private var app
    var item: MediaItem
    var extra: [MediaAction]

    func body(content: Content) -> some View {
        content
            .contextMenu { MediaMenu(item: item, extra: extra) }
            .swipeActions(edge: .leading) {
                Button("Play next", systemImage: "text.line.first.and.arrowtriangle.forward") { app.playNext([item]) }.tint(Theme.tide)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                ForEach(extra.filter(\.isSwipe)) { action in
                    Button(action.title, systemImage: action.symbol, role: action.isDestructive ? .destructive : nil, action: action.perform)
                        .tint(action.isDestructive ? Theme.kelp : Theme.slate)
                }
                Button("Playlist", systemImage: "text.badge.plus") { app.sheet = .addToPlaylist([item]) }.tint(Theme.slate)
            }
    }
}

/// A whole screen of items in the layout the user chose: list, grid or cards. Scrolls by itself.
/// Items must have different ids; for a playlist, which may repeat an item, build a `List` of `MediaRow`s instead.
///
///     MediaCollection(items) { PagedFooter(loader) }
///     MediaCollection(items, showsChannel: false, header: { Banner() }, footer: { PagedFooter(loader) })
struct MediaCollection<Header: View, Footer: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    private let items: [MediaItem]
    private let showsChannel: Bool
    private let playsList: Bool
    private let layout: ListLayout?
    private let extra: (MediaItem) -> [MediaAction]
    private let header: Header
    private let footer: Footer

    /// - Parameters:
    ///   - playsList: tapping an item queues the whole list. Off where the order means nothing, such as search results.
    ///   - layout: overrides the user's setting. Rarely right.
    ///   - extra: actions of this screen only, shown first in the menu.
    init(_ items: [MediaItem], showsChannel: Bool = true, playsList: Bool = true, layout: ListLayout? = nil,
         extra: @escaping (MediaItem) -> [MediaAction] = { _ in [] },
         @ViewBuilder header: () -> Header = { EmptyView() }, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
        self.items = items; self.showsChannel = showsChannel; self.playsList = playsList; self.layout = layout; self.extra = extra
        self.header = header(); self.footer = footer()
    }

    var body: some View {
        Group {
            switch layout ?? app.settings.listLayout {
            case .list: list
            case .grid: grid
            case .cards: cards
            }
        }
        .screenBackground()
        .task(id: items.map(\.ref)) { await app.loadProgress(for: items.map(\.ref)) }
    }

    private var list: some View {
        List {
            header.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            ForEach(items) { item in
                button(item) { MediaRow(item: item, showsChannel: showsChannel) }.plainRow()
            }
            footer.listRowBackground(Color.clear).listRowSeparator(.hidden)
        }
        .listStyle(.plain)
    }

    private var grid: some View {
        ScrollView {
            header
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(items) { item in button(item) { MediaTile(item: item, showsChannel: showsChannel) } }
            }
            .padding(Spacing.l)
            footer
        }
    }

    private var cards: some View {
        ScrollView {
            header
            // Cards on a wide screen sit side by side rather than growing to its full width.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: Spacing.xl, alignment: .top)], spacing: Spacing.xxl) {
                ForEach(items) { item in button(item) { MediaCard(item: item, showsChannel: showsChannel) } }
            }
            .padding(Spacing.l)
            footer
        }
    }

    private var columns: [GridItem] {
        // Very large text needs the whole width, whatever the setting.
        let count = typeSize.isAccessibilitySize ? 1 : app.settings.gridColumns
        if count == 0 { return [GridItem(.adaptive(minimum: 156), spacing: Spacing.l, alignment: .top)] }
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.l, alignment: .top), count: count)
    }

    private func button(_ item: MediaItem, @ViewBuilder label: () -> some View) -> some View {
        Button { app.open(item, in: playsList ? items : []) } label: { label() }
            .buttonStyle(.plain)
            .mediaActions(item, extra: extra(item))
            .accessibilityIdentifier("media.\(item.id)")
    }
}
