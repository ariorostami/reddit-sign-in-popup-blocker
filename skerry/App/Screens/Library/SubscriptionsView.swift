import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Everything the user follows, by group.
struct SubscriptionsView: View {
    private enum Phase { case loading, ready, failed(ErrorText) }

    @Environment(AppModel.self) private var app
    @Environment(FeedRefresher.self) private var feed
    @AppStorage("subscriptions.sort") private var sort = SubscriptionSort.name
    @State private var phase = Phase.loading
    @State private var filter = SubscriptionFilter.all
    @State private var groups: [ChannelGroup] = []
    /// The channels of each group, by key.
    @State private var members: [UUID: Set<String>] = [:]
    @State private var channels: [ChannelSubscription] = []
    @State private var search = ""
    @State private var selection: Set<String> = []
    @State private var editMode = EditMode.inactive
    @State private var isOrderingGroups = false
    /// Channels that go into the group being named.
    @State private var forNewGroup: [ChannelRef] = []
    @State private var isNamingGroup = false
    @State private var groupName = ""

    var body: some View {
        content
            .screen("subscriptions", title: "Subscriptions")
            .toolbar { toolbar }
            .sheet(isPresented: $isOrderingGroups) { GroupOrderSheet().tint(Theme.accent).presentationBackground(Theme.background) }
            .alert("New group", isPresented: $isNamingGroup) {
                TextField("Name", text: $groupName)
                Button("Create", action: createGroup).disabled(groupName.trimmedName.isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("With \(LibraryText.channels(forNewGroup.count)). You can choose its symbol later.")
            }
            .task(id: Key(revision: app.revision(.subscriptions, .feed), filter: filter, sort: sort)) { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: LoadingState().frame(maxHeight: .infinity)
        case .failed(let error): ScrollView { ErrorState(error) { Task { await load() } }.padding(.top, Spacing.xxl) }
        case .ready: if channels.isEmpty, filter == .all, groups.isEmpty { nothing } else { list }
        }
    }

    private var nothing: some View {
        ScrollView {
            EmptyState("Not following anyone yet", message: "Follow channels and shows in Explore, and what they publish appears on Home.", symbol: "person.2", actionTitle: "Explore") {
                if app.settings.visibleTabs.contains(.explore) { app.tab = .explore } else { app.go(to: .search(text: "", source: nil)) }
            }
            .padding(.top, Spacing.xxl)
            NavigationLink(value: Route.settings(.backup)) { Text("Bring them from another app") }.buttonStyle(.secondary)
        }
    }

    // MARK: Loading

    private struct Key: Hashable { var revision: Int; var filter: SubscriptionFilter; var sort: SubscriptionSort }

    private func load() async {
        do {
            let (store, filter, sort) = (app.store, filter, sort)
            let newGroups = try await store.groups()
            if case .group(let id) = filter, !newGroups.contains(where: { $0.id == id }) {
                // Its group was deleted. Changing the filter loads again.
                groups = newGroups
                self.filter = .all
                return
            }
            let found = try await store.subscriptions(in: filter, sort: sort)
            var newMembers: [UUID: Set<String>] = [:]
            for group in newGroups { newMembers[group.id] = Set(try await store.subscriptions(in: .group(group.id)).map(\.id)) }
            guard !Task.isCancelled else { return }
            (groups, members, channels) = (newGroups, newMembers, found)
            selection.formIntersection(found.map(\.id))
            if found.isEmpty { stopEditing() }
            phase = .ready
        } catch {
            guard !Task.isCancelled else { return }
            if case .ready = phase { app.show(error) } else { phase = .failed(ErrorText(error)) }
        }
    }

    // MARK: List

    private var shown: [ChannelSubscription] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return channels.filter { channel in words.allSatisfy { channel.channel.name.localizedStandardContains($0) } }
    }

    private var list: some View {
        let shown = shown
        return List(selection: $selection) {
            if !groups.isEmpty { chips.libraryWideRow() }
            Text(LibraryText.channels(shown.count)).font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
            ForEach(shown, content: row)
            if shown.isEmpty { empty.libraryWideRow() }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Channel or show")
        .refreshable { await feed.refreshAll() }
        .safeAreaInset(edge: .bottom, spacing: 0) { if editMode.isEditing { selectionBar(shown) } }
    }

    private var chips: some View {
        FilterChips(selection: $filter, chips: [.init(.all, "Everything")] + groups.map { .init(.group($0.id), $0.name, symbol: $0.symbol) } + [.init(.ungrouped, "In no group")])
    }

    @ViewBuilder private var empty: some View {
        if !search.trimmedName.isEmpty {
            EmptyState("No matches", message: "No channel here has “\(search.trimmedName)” in its name.", symbol: "magnifyingglass")
        } else if case .group(let id) = filter {
            EmptyState("This group is empty", message: "Choose which channels belong to it.", symbol: "person.2", actionTitle: "Edit group") { app.go(to: .group(id)) }
        } else {
            EmptyState("Nothing here", message: "Every channel you follow is in a group.", symbol: "checkmark.circle")
        }
    }

    private func row(_ subscription: ChannelSubscription) -> some View {
        let channel = subscription.channel
        return NavigationLink(value: Route.channel(channel.ref)) { ChannelRow(channel: channel, detail: detail(subscription)) }
            .plainRow()
            .contextMenu { menu(subscription) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Unfollow", systemImage: "person.badge.minus", role: .destructive) { app.unsubscribe(from: channel) }.tint(Theme.kelp)
                Button("Options", systemImage: "slider.horizontal.3") { app.sheet = .channelOptions(channel.ref) }.tint(Theme.slate)
            }
            .accessibilityIdentifier("channel.\(subscription.id)")
    }

    private func detail(_ subscription: ChannelSubscription) -> String {
        let source = subscription.channel.ref.source.displayName
        return subscription.latestUpload.map { "Last upload \(Format.relative($0)) · \(source)" } ?? source
    }

    @ViewBuilder private func menu(_ subscription: ChannelSubscription) -> some View {
        let channel = subscription.channel
        Button("Options…", systemImage: "slider.horizontal.3") { app.sheet = .channelOptions(channel.ref) }
        Menu("Groups", systemImage: "folder") {
            ForEach(groups) { group in
                let isMember = members[group.id]?.contains(subscription.id) == true
                Button(group.name, systemImage: isMember ? "checkmark" : group.symbol) { isMember ? leave(group.id, [channel.ref]) : join(group, [channel.ref]) }
                    .accessibilityAddTraits(isMember ? .isSelected : [])
            }
            Divider()
            Button("New group…", systemImage: "plus") { nameGroup(for: [channel.ref]) }
        }
        Divider()
        Button("Unfollow", systemImage: "person.badge.minus", role: .destructive) { app.unsubscribe(from: channel) }
        Button("Block", systemImage: "hand.raised", role: .destructive) { app.block(channel) }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation { stopEditing() } } }
        } else {
            if channels.count > 1 { ToolbarItem(placement: .topBarTrailing) { sortMenu } }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) {
                Text("Name").tag(SubscriptionSort.name)
                Text("Latest upload").tag(SubscriptionSort.latestUpload)
                Text("Newest followed").tag(SubscriptionSort.dateAdded)
            }
        } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            .accessibilityIdentifier("subscriptions.sort")
    }

    private var moreMenu: some View {
        Menu {
            if !channels.isEmpty { Button("Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } } }
            Divider()
            if case .group(let id) = filter { Button("Edit group", systemImage: "pencil") { app.go(to: .group(id)) } }
            Button("New group", systemImage: "folder.badge.plus") { app.go(to: .group(nil)) }
            if groups.count > 1 { Button("Order of groups", systemImage: "arrow.up.arrow.down") { isOrderingGroups = true } }
        } label: { Label("More", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("subscriptions.more")
    }

    // MARK: Selection

    private func stopEditing() {
        editMode = .inactive
        selection = []
    }

    private func selectionBar(_ shown: [ChannelSubscription]) -> some View {
        let selected = shown.filter { selection.contains($0.id) }, refs = selected.map(\.channel.ref)
        // During a search, channels can be selected that are not in sight. Only what can be seen is changed.
        return LibrarySelectionBar(count: selected.count, total: shown.count) {
            selection = selected.count == shown.count ? [] : Set(shown.map(\.id))
        } actions: {
            Menu {
                ForEach(groups) { group in Button(group.name, systemImage: group.symbol) { join(group, refs) } }
                Divider()
                Button("New group…", systemImage: "plus") { nameGroup(for: refs) }
            } label: { Image(systemName: "folder.badge.plus").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                .accessibilityLabel("Add to group")
            if case .group(let id) = filter { IconButton("Take out of this group", symbol: "folder.badge.minus") { leave(id, refs) } }
            IconButton("Unfollow", symbol: "person.badge.minus") { unfollow(selected) }
        }
    }

    // MARK: Changes

    private func join(_ group: ChannelGroup, _ refs: [ChannelRef]) {
        Task {
            guard await app.withStore({ try await $0.addToGroup(group.id, channels: refs) }) != nil else { return }
            app.show("\(LibraryText.channels(refs.count)) added to “\(group.name)”", symbol: "folder")
        }
    }

    private func leave(_ group: UUID, _ refs: [ChannelRef]) {
        Task {
            guard await app.withStore({ try await $0.removeFromGroup(group, channels: refs) }) != nil else { return }
            app.show("\(LibraryText.channels(refs.count)) taken out of the group", symbol: "folder.badge.minus", undo: {
                Task { await app.withStore { try await $0.addToGroup(group, channels: refs) } }
            })
        }
    }

    private func nameGroup(for refs: [ChannelRef]) {
        groupName = ""
        forNewGroup = refs
        isNamingGroup = true
    }

    private func createGroup() {
        let (name, refs) = (groupName.trimmedName, forNewGroup)
        guard !name.isEmpty else { return }
        Task {
            guard await app.withStore({ try await $0.addToGroup($0.createGroup(name: name, symbol: GroupSymbol.standard).id, channels: refs) }) != nil else { return }
            app.show("“\(name)” created", symbol: "folder")
        }
    }

    private func unfollow(_ old: [ChannelSubscription]) {
        if old.count == 1 { return app.unsubscribe(from: old[0].channel) }
        let members = members
        Task {
            guard await app.withStore({ store -> Void in for one in old { try await store.unsubscribe(from: one.channel.ref) } }) != nil else { return }
            app.show("No longer following \(LibraryText.channels(old.count))", symbol: "minus.circle", undo: {
                Task {
                    await app.withStore { store in
                        for one in old {
                            let ref = one.channel.ref
                            try await store.subscribe(to: one.channel, at: one.dateAdded)
                            try await store.setNotify(one.notify, for: ref)
                            try await store.setTrim(start: one.trimStart, end: one.trimEnd, for: ref)
                            try await store.setPlaybackSpeed(one.playbackSpeed, for: ref)
                            for (group, keys) in members where keys.contains(one.id) { try await store.addToGroup(group, channels: [ref]) }
                        }
                    }
                    for one in old { await feed.refresh(one.channel.ref) }
                }
            })
        }
    }
}
