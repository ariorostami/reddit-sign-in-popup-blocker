import SkerryModel
import SkerryStore
import SwiftUI

/// Name, symbol and members of a subscription group.
struct GroupEditorView: View {
    /// Nil makes a new group.
    var id: UUID?

    private enum Phase { case loading, ready, gone, failed(ErrorText) }
    private struct Draft: Equatable {
        var name = ""
        var symbol = GroupSymbol.standard
        var members: Set<ChannelRef> = []
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading
    @State private var saved = Draft()
    @State private var draft = Draft()
    @State private var channels: [ChannelSubscription] = []
    @State private var groupCount = 0
    @State private var search = ""
    @State private var isSaving = false
    @State private var isDiscarding = false
    @State private var isDeleting = false
    @State private var isOrdering = false

    var body: some View {
        content
            .screen("group", title: id == nil ? "New group" : "Edit group")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(hasChanges)
            .toolbar { toolbar }
            .confirmationDialog("Discard your changes?", isPresented: $isDiscarding, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
            }
            .confirmationDialog("Delete this group?", isPresented: $isDeleting, titleVisibility: .visible) {
                Button("Delete group", role: .destructive, action: delete)
            } message: { Text("You keep following its channels.") }
            .sheet(isPresented: $isOrdering) { GroupOrderSheet().tint(Theme.accent).presentationBackground(Theme.background) }
            .task { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: LoadingState().frame(maxHeight: .infinity)
        case .failed(let error): ScrollView { ErrorState(error) { Task { await load() } }.padding(.top, Spacing.xxl) }
        case .gone: ScrollView { EmptyState("This group was deleted", message: "You still follow its channels.", symbol: "questionmark.circle").padding(.top, Spacing.xxl) }
        case .ready: form
        }
    }

    // MARK: Form

    private var form: some View {
        List {
            LibraryHeader("Name")
            TextField("Name", text: $draft.name, prompt: Text("For example, Cooking"))
                .font(.itemTitle)
                .submitLabel(.done)
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: 44)
                .background(Theme.surface, in: .rect(cornerRadius: 12))
                .libraryHeaderRow()
                .accessibilityIdentifier("group.name")
            LibraryHeader("Symbol")
            SymbolGrid(selection: $draft.symbol).libraryHeaderRow()
            LibraryHeader("Channels") { Text("\(draft.members.count.formatted()) chosen").font(.meta).foregroundStyle(Theme.secondaryText) }
            memberRows
            if id != nil { otherActions }
        }
        .listStyle(.plain)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Channel or show")
        .scrollDismissesKeyboard(.interactively)
    }

    @ViewBuilder private var memberRows: some View {
        let shown = shown
        ForEach(shown) { member($0.channel) }
        if channels.isEmpty {
            Text("You don't follow any channels yet.").font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
        } else if shown.isEmpty {
            Text("No channel has “\(search.trimmedName)” in its name.").font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
        }
    }

    private var shown: [ChannelSubscription] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return channels.filter { one in words.allSatisfy { one.channel.name.localizedStandardContains($0) } }
    }

    private func member(_ channel: ChannelSummary) -> some View {
        let isMember = draft.members.contains(channel.ref)
        return Button {
            if isMember { draft.members.remove(channel.ref) } else { draft.members.insert(channel.ref) }
        } label: {
            HStack(spacing: Spacing.m) {
                ChannelRow(channel: channel)
                Image(systemName: isMember ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isMember ? Theme.accent : Theme.secondaryText)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isMember ? .isSelected : [])
        .plainRow()
    }

    @ViewBuilder private var otherActions: some View {
        LibraryHeader("This group")
        if groupCount > 1 {
            Button("Order of groups", systemImage: "arrow.up.arrow.down") { isOrdering = true }.foregroundStyle(Theme.text).plainRow().accessibilityIdentifier("group.order")
        }
        Button("Delete group…", systemImage: "trash", role: .destructive) { isDeleting = true }.foregroundStyle(Theme.alert).plainRow().accessibilityIdentifier("group.delete")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if hasChanges { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { isDiscarding = true } } }
        if case .ready = phase {
            ToolbarItem(placement: .confirmationAction) {
                Button(id == nil ? "Create" : "Save", action: save)
                    .disabled(!hasChanges || draft.name.trimmedName.isEmpty || isSaving)
                    .accessibilityIdentifier("group.save")
            }
        }
    }

    // MARK: Data

    private var hasChanges: Bool { if case .ready = phase { draft != saved } else { false } }

    private func load() async {
        // Coming back from another screen must not undo what was typed.
        guard !hasChanges else { return }
        do {
            let groups = try await app.store.groups()
            channels = try await app.store.subscriptions()
            groupCount = groups.count
            if let id {
                guard let group = groups.first(where: { $0.id == id }) else { phase = .gone; return }
                let members = try await app.store.subscriptions(in: .group(id)).map(\.channel.ref)
                saved = Draft(name: group.name, symbol: group.symbol, members: Set(members))
            }
            draft = saved
            phase = .ready
        } catch {
            if !Task.isCancelled { phase = .failed(ErrorText(error)) }
        }
    }

    private func save() {
        isSaving = true
        let (id, name, symbol) = (id, draft.name.trimmedName, draft.symbol)
        // In the order of the list, and without channels that were unfollowed in the meantime.
        let members = channels.map(\.channel.ref).filter(draft.members.contains)
        Task {
            defer { isSaving = false }
            guard await app.withStore({ store in
                if let id { try await store.updateGroup(id, name: name, symbol: symbol) }
                let group = if let id { id } else { try await store.createGroup(name: name, symbol: symbol).id }
                let followed = Set(try await store.subscriptions().map(\.channel.ref))
                try await store.setMembers(members.filter(followed.contains), of: group)
                return true
            }) != nil else { return }
            app.show("“\(name)” saved", symbol: "folder")
            dismiss()
        }
    }

    private func delete() {
        guard let id else { return }
        Task {
            guard await app.withStore({ try await $0.deleteGroup(id) }) != nil else { return }
            app.show("“\(saved.name)” deleted", symbol: "trash")
            dismiss()
        }
    }
}

/// The symbols a group can have, with the words VoiceOver says for them.
enum GroupSymbol {
    static let standard = "square.stack"
    static let all: [(symbol: String, name: String)] = [
        ("square.stack", "Stack"), ("star", "Star"), ("heart", "Heart"), ("bookmark", "Bookmark"), ("play.rectangle", "Video"), ("mic", "Microphone"),
        ("headphones", "Headphones"), ("music.note", "Music"), ("film", "Film"), ("tv", "Television"), ("newspaper", "News"), ("globe", "World"),
        ("book", "Book"), ("graduationcap", "Learning"), ("lightbulb", "Ideas"), ("atom", "Science"), ("function", "Maths"), ("cpu", "Computers"),
        ("hammer", "Making"), ("wrench.and.screwdriver", "Repair"), ("paintbrush", "Art"), ("camera", "Camera"), ("gamecontroller", "Games"), ("sportscourt", "Sport"),
        ("figure.run", "Exercise"), ("fork.knife", "Food"), ("cup.and.saucer", "Tea and coffee"), ("leaf", "Nature"), ("pawprint", "Animals"), ("fish", "Fish"),
        ("sailboat", "Boat"), ("bicycle", "Bicycle"), ("car", "Car"), ("airplane", "Travel"), ("house", "Home"), ("person.2", "People"),
        ("theatermasks", "Theatre"), ("moon", "Night"), ("sun.max", "Sun"), ("building.columns", "History"), ("banknote", "Money"), ("cross.case", "Health"),
    ]
}

private struct SymbolGrid: View {
    @Binding var selection: String

    var body: some View {
        // A group from a backup can have a symbol that isn't offered here.
        let symbols = (GroupSymbol.all.contains { $0.symbol == selection } ? [] : [(symbol: selection, name: "Present symbol")]) + GroupSymbol.all
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: Spacing.xs)], spacing: Spacing.xs) {
            ForEach(symbols, id: \.symbol) { button($0.symbol, $0.name) }
        }
    }

    private func button(_ symbol: String, _ name: String) -> some View {
        let isSelected = symbol == selection
        return IconButton(name, symbol: symbol) { selection = symbol }
            .font(.title3)
            .foregroundStyle(isSelected ? Theme.text : Theme.secondaryText)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Theme.surface : .clear, in: .rect(cornerRadius: Theme.artworkRadius))
            .overlay(alignment: .bottom) { if isSelected { Waterline(progress: 1).padding(.horizontal, Spacing.s) } }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Puts the groups, and so the chips on Home, in order.
struct GroupOrderSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [ChannelGroup] = []

    var body: some View {
        NavigationStack {
            List {
                Text("Home shows your groups in this order.").font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
                ForEach(groups) { group in
                    LabeledContent {
                        Text(LibraryText.channels(group.memberCount)).font(.meta)
                    } label: { Label(group.name, systemImage: group.symbol).foregroundStyle(Theme.text) }
                        .plainRow()
                }
                .onMove { move($0, to: $1) }
            }
            .listStyle(.plain)
            .environment(\.editMode, .constant(.active))
            .screen("groupOrder", title: "Order of groups")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { groups = await app.withStore { try await $0.groups() } ?? [] }
    }

    private func move(_ offsets: IndexSet, to destination: Int) {
        groups.move(fromOffsets: offsets, toOffset: destination)
        let order = groups.map(\.id)
        Task { await app.withStore { try await $0.reorderGroups(order) } }
    }
}
