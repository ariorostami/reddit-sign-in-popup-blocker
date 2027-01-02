import SkerryLogic
import SkerryModel
import SwiftUI

/// What plays now, next and before, with everything that changes the order.
struct PanelQueue: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    /// The name of a new playlist while it is typed.
    @State private var name: String?

    var body: some View {
        let queue = player.queue
        controls(queue).panelRow()
        if let name { PanelPlaylistName(name: name, save: save) { self.name = nil }.panelRow() }
        if let current = queue.current {
            heading("Now")
            MediaRow(item: current.item).plainRow()
        }
        heading("Next")
        if queue.upcoming.isEmpty {
            Text(emptyNote).font(.subheadline).foregroundStyle(Theme.secondaryText).panelRow()
        } else {
            upcoming(queue.upcoming)
        }
        if !queue.history.isEmpty {
            heading("Earlier")
            ForEach(queue.history) { entry in row(entry, extra: [remove(entry)]) }
        }
    }

    // MARK: Rows

    private func heading(_ text: String) -> some View {
        Text(text).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader).panelRow()
    }

    private func upcoming(_ entries: [PlayQueue.Entry]) -> some View {
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            row(entry, extra: moves(index, entries.count) + [remove(entry)])
        }
        .onMove { player.moveUpcoming(from: $0, to: $1) }
    }

    private func row(_ entry: PlayQueue.Entry, extra: [MediaAction]) -> some View {
        Button { player.jump(to: entry.id) } label: { MediaRow(item: entry.item) }
            .buttonStyle(.plain)
            .plainRow()
            .mediaActions(entry.item, extra: extra)
            .accessibilityIdentifier("queue.\(entry.item.id)")
    }

    private func remove(_ entry: PlayQueue.Entry) -> MediaAction {
        MediaAction(title: "Remove from queue", symbol: "minus.circle", isDestructive: true, isSwipe: true) { player.remove(entry.id) }
    }

    /// The same as dragging, for VoiceOver and for hands that can't.
    private func moves(_ index: Int, _ count: Int) -> [MediaAction] {
        var actions: [MediaAction] = []
        if index > 0 { actions.append(MediaAction(title: "Move up", symbol: "arrow.up") { player.moveUpcoming(from: [index], to: index - 1) }) }
        if index + 1 < count { actions.append(MediaAction(title: "Move down", symbol: "arrow.down") { player.moveUpcoming(from: [index], to: index + 2) }) }
        return actions
    }

    private var emptyNote: String {
        if player.queue.repeatMode == .one { return "This one repeats." }
        if player.queue.repeatMode == .all { return "The queue starts again after this." }
        return app.settings.enqueueRelated && app.settings.autoplayNext
            ? "Skerry adds something related when this ends." : "Nothing. Add items with Play next or Add to queue in their menu."
    }

    // MARK: Controls

    private func controls(_ queue: PlayQueue) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.m) {
                IconButton("Shuffle", symbol: "shuffle") { player.setShuffled(!queue.isShuffled) }
                    .foregroundStyle(queue.isShuffled ? Theme.accent : Theme.text)
                    .accessibilityValue(queue.isShuffled ? "On" : "Off")
                    .accessibilityIdentifier("queue.shuffle")
                repeatMenu(queue.repeatMode)
                IconButton("Save as playlist", symbol: "square.and.arrow.down") { name = "Queue, \(Date.now.formatted(date: .abbreviated, time: .omitted))" }
                    .accessibilityIdentifier("queue.save")
                IconButton("Clear what comes next", symbol: "text.badge.xmark", action: clear)
                    .disabled(queue.upcoming.isEmpty)
                    .accessibilityIdentifier("queue.clear")
            }
            .font(.title3)
            .foregroundStyle(Theme.text)
            .padding(.leading, -Spacing.s)
            if queue.upcoming.count > 1 { Text("Hold and drag to change the order.").font(.meta).foregroundStyle(Theme.secondaryText) }
        }
    }

    private func repeatMenu(_ mode: PlayQueue.Repeat) -> some View {
        PanelMenu("Repeat", symbol: mode == .one ? "repeat.1" : "repeat", value: Self.title(of: mode)) {
            Picker("Repeat", selection: Binding { mode } set: { player.setRepeat($0) }) {
                ForEach(PlayQueue.Repeat.allCases, id: \.self) { Text(Self.title(of: $0)).tag($0) }
            }
        }
        .foregroundStyle(mode == .off ? Theme.text : Theme.accent)
        .accessibilityIdentifier("queue.repeat")
    }

    private static func title(of mode: PlayQueue.Repeat) -> String {
        switch mode {
        case .off: "Don't repeat"
        case .one: "Repeat this one"
        case .all: "Repeat the queue"
        }
    }

    private func clear() {
        let removed = player.queue.upcoming.map(\.item)
        player.clearUpcoming()
        app.show("Queue cleared", symbol: "text.badge.xmark", undo: { player.append(removed) })
    }

    private func save(_ name: String) {
        let items = player.queue.entries.map(\.item)
        self.name = nil
        Task {
            guard let playlist = await app.withStore({ store in
                let playlist = try await store.createPlaylist(name: name)
                try await store.addToPlaylist(playlist.id, items: items)
                return playlist
            }) else { return }
            app.show("Saved as \(name)", symbol: "text.badge.checkmark", actionTitle: "Open") { app.go(to: .playlist(playlist.id), in: .library) }
        }
    }
}

/// Asks for a name in the list itself, so that nothing covers the video.
private struct PanelPlaylistName: View {
    @State var name: String
    var save: (String) -> Void
    var cancel: () -> Void
    @FocusState private var isTyping: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            TextField("Playlist name", text: $name)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit { if !trimmed.isEmpty { save(trimmed) } }
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: 44)
                .background(Theme.surface, in: .rect(cornerRadius: Theme.artworkRadius))
                .accessibilityIdentifier("queue.name")
            HStack(spacing: Spacing.s) {
                Button("Save") { save(trimmed) }.buttonStyle(.primary).disabled(trimmed.isEmpty).accessibilityIdentifier("queue.saveName")
                Button("Cancel", action: cancel).buttonStyle(.secondary)
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .onAppear { isTyping = true }
    }
}
