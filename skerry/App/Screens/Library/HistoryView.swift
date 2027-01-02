import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Everything that was played, by day.
struct HistoryView: View {
    private enum Phase { case loading, ready, failed(ErrorText) }
    private static let pageSize = 200

    @Environment(AppModel.self) private var app
    @State private var phase = Phase.loading
    @State private var days: [HistoryDay] = []
    @State private var search = ""
    @State private var sort = HistoryQuery.Sort.lastPlayed
    @State private var ascending = false
    @State private var range = HistoryRange.any
    @State private var from = Calendar.current.date(byAdding: .month, value: -1, to: .now) ?? .now
    @State private var to = Date.now
    /// How many to load. Grows at the end of the list, so that a change reloads exactly what is on screen.
    @State private var limit = Self.pageSize
    @State private var hasMore = false
    @State private var selection: Set<String> = []
    @State private var editMode = EditMode.inactive
    @State private var clearing: HistoryClearing?

    var body: some View {
        content
            .screen("history", title: "History")
            .toolbar { toolbar }
            .confirmationDialog("Delete from history?", isPresented: Binding { clearing != nil } set: { if !$0 { clearing = nil } },
                                titleVisibility: .visible, presenting: clearing) { choice in
                Button(choice.button, role: .destructive) { clear(choice) }
            } message: { Text($0.message) }
            .task(id: Key(query: query, revision: app.revision(.history))) { await load() }
            // Titles are expected from A, times and counts from the top.
            .onChange(of: sort) { ascending = sort == .title }
            .onChange(of: search) { limit = Self.pageSize }
            .onChange(of: range) { limit = Self.pageSize }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: LoadingState().frame(maxHeight: .infinity)
        case .failed(let error): ScrollView { ErrorState(error) { Task { await load() } }.padding(.top, Spacing.xxl) }
        case .ready: list
        }
    }

    // MARK: Loading

    private struct Key: Hashable { var query: HistoryQuery; var revision: Int }

    private var query: HistoryQuery {
        let span = range.span(from: from, to: to)
        return HistoryQuery(search: search, sort: sort, ascending: ascending, from: span.from, to: span.to, limit: limit)
    }

    private var isNarrowed: Bool { range != .any || !search.trimmedName.isEmpty }
    private var entries: [HistoryEntry] { days.flatMap(\.entries) }

    private func load() async {
        do {
            let found = try await app.store.history(query)
            await app.loadProgress(for: found.map(\.item.ref))
            guard !Task.isCancelled else { return }
            days = HistoryDay.days(found, byDay: sort == .lastPlayed)
            hasMore = found.count == limit
            selection.formIntersection(found.map(\.id))
            if found.isEmpty { stopEditing() }
            phase = .ready
        } catch {
            guard !Task.isCancelled else { return }
            if case .ready = phase { app.show(error) } else { phase = .failed(ErrorText(error)) }
        }
    }

    // MARK: List

    private var list: some View {
        List(selection: $selection) {
            if app.settings.historyPaused {
                LibraryNotice(text: "History is paused. What you play isn't added here, and Skerry doesn't remember where you stopped.", symbol: "pause.circle",
                              actionTitle: "Turn history on") { app.settings.historyPaused = false }
            }
            FilterChips(selection: $range, chips: HistoryRange.allCases.map { .init($0, $0.title) }).libraryWideRow()
            if range == .custom { datePickers }
            ForEach(days) { day in
                if let title = day.title { LibraryHeader(title) }
                ForEach(day.entries, content: row)
            }
            if days.isEmpty { empty.libraryWideRow() }
            if hasMore { ProgressView().frame(maxWidth: .infinity).accessibilityLabel("Loading more").libraryHeaderRow().onAppear { limit += Self.pageSize } }
        }
        .listStyle(.plain)
        .environment(\.editMode, $editMode)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Title or channel")
        .safeAreaInset(edge: .bottom, spacing: 0) { if editMode.isEditing { selectionBar } }
    }

    private var datePickers: some View {
        Group {
            DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
            DatePicker("To", selection: $to, in: min(from, .now)...Date.now, displayedComponents: .date)
        }
        .font(.subheadline)
        .libraryHeaderRow()
    }

    @ViewBuilder private var empty: some View {
        if isNarrowed {
            EmptyState("Nothing found", message: "Nothing in your history matches this. Try another word or a longer time.", symbol: "magnifyingglass", actionTitle: "Show everything") {
                search = ""
                range = .any
            }
        } else {
            EmptyState("No history yet", message: "What you play appears here, only on this device.", symbol: "clock")
        }
    }

    @ViewBuilder private func row(_ entry: HistoryEntry) -> some View {
        let label = MediaRow(item: entry.item, note: note(entry))
        if editMode.isEditing {
            label.plainRow()
        } else {
            Button { app.open(entry.item) } label: { label }
                .buttonStyle(.plain)
                .mediaActions(entry.item, extra: [MediaAction(title: "Delete from history", symbol: "trash", isDestructive: true, isSwipe: true) { remove([entry]) }])
                .plainRow()
                .accessibilityIdentifier("media.\(entry.item.id)")
        }
    }

    private func note(_ entry: HistoryEntry) -> String {
        let times = entry.playCount == 1 ? "" : "played \(entry.playCount.formatted()) times"
        if sort == .lastPlayed { return [entry.lastPlayed.formatted(date: .omitted, time: .shortened), times].filter { !$0.isEmpty }.joined(separator: ", ") }
        let last = entry.lastPlayed.formatted(date: .abbreviated, time: .omitted)
        return times.isEmpty ? "Played on \(last)" : "Played \(entry.playCount.formatted()) times, last on \(last)"
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if editMode.isEditing {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { withAnimation { stopEditing() } } }
        } else {
            ToolbarItem(placement: .topBarTrailing) { sortMenu }
            ToolbarItem(placement: .topBarTrailing) { moreMenu }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) { ForEach(HistoryQuery.Sort.allCases, id: \.self) { Text($0.title).tag($0) } }
            Picker("Direction", selection: $ascending) {
                Text(sort.directions.down).tag(false)
                Text(sort.directions.up).tag(true)
            }
        } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            .accessibilityIdentifier("history.sort")
    }

    private var moreMenu: some View {
        Menu {
            if !days.isEmpty { Button("Select", systemImage: "checkmark.circle") { withAnimation { editMode = .active } } }
            Button(app.settings.historyPaused ? "Turn history on" : "Pause history", systemImage: app.settings.historyPaused ? "play.circle" : "pause.circle") {
                app.settings.historyPaused.toggle()
            }
            Divider()
            if isNarrowed, !days.isEmpty { Button("Delete what is shown…", systemImage: "trash", role: .destructive) { clearing = .shown } }
            Menu("Delete older than", systemImage: "calendar.badge.minus") {
                ForEach(HistoryAge.allCases, id: \.self) { age in Button(age.title) { clearing = .older(age) } }
            }
            Button("Delete all history…", systemImage: "trash", role: .destructive) { clearing = .all }
        } label: { Label("More", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("history.more")
    }

    // MARK: Selection

    private func stopEditing() {
        editMode = .inactive
        selection = []
    }

    private var selectionBar: some View {
        let entries = entries
        let selected = entries.filter { selection.contains($0.id) }
        return LibrarySelectionBar(count: selection.count, total: entries.count) {
            selection = selection.count == entries.count ? [] : Set(entries.map(\.id))
        } actions: {
            IconButton("Add to playlist", symbol: "text.badge.plus") { app.sheet = .addToPlaylist(selected.map(\.item)) }
            IconButton("Add to queue", symbol: "text.line.last.and.arrowtriangle.forward") { app.playLast(selected.map(\.item)) }
            IconButton("Delete from history", symbol: "trash") { remove(selected) }
        }
    }

    // MARK: Deleting

    private func remove(_ entries: [HistoryEntry]) {
        guard !entries.isEmpty else { return }
        Task {
            guard await app.withStore({ store -> Void in for entry in entries { try await store.deleteHistory(for: entry.item.ref) } }) != nil else { return }
            app.show(entries.count == 1 ? "Deleted from history" : "\(LibraryText.items(entries.count)) deleted from history", symbol: "trash", undo: {
                var old = LibrarySnapshot()
                old.media = entries.map(\.item)
                old.history = entries.map { .init(media: $0.item.ref, lastPlayed: $0.lastPlayed, playCount: $0.playCount) }
                let snapshot = old
                Task { await app.withStore { try await $0.restore(snapshot, mode: .merge) } }
            })
        }
    }

    private func clear(_ choice: HistoryClearing) {
        switch choice {
        case .shown:
            var whole = query
            whole.limit = nil
            Task { [whole] in
                if let found = await app.withStore({ try await $0.history(whole) }) { remove(found) }
            }
        case .older(let age):
            let date = age.date
            Task {
                guard let count = await app.withStore({ try await $0.deleteHistory(olderThan: date) }) else { return }
                app.show(count == 0 ? "Nothing was that old" : "\(LibraryText.items(count)) deleted from history", symbol: "trash")
            }
        case .all:
            Task {
                if await app.withStore({ try await $0.clearHistory() }) != nil { app.show("History deleted", symbol: "trash") }
            }
        }
    }
}

/// The entries of one day, or all of them when the list is sorted by something else.
struct HistoryDay: Identifiable {
    /// Nil for a list that is not split by day.
    var date: Date?
    var entries: [HistoryEntry]
    var id: Date { date ?? .distantPast }

    var title: String? {
        guard let date else { return nil }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let isThisYear = calendar.isDate(date, equalTo: .now, toGranularity: .year)
        return date.formatted(isThisYear ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.day().month(.wide).year())
    }

    /// Splits entries that are in order of time.
    static func days(_ entries: [HistoryEntry], byDay: Bool, calendar: Calendar = .current) -> [HistoryDay] {
        guard byDay else { return entries.isEmpty ? [] : [HistoryDay(entries: entries)] }
        var days: [HistoryDay] = []
        for entry in entries {
            let date = calendar.startOfDay(for: entry.lastPlayed)
            if days.last?.date == date { days[days.count - 1].entries.append(entry) } else { days.append(HistoryDay(date: date, entries: [entry])) }
        }
        return days
    }
}

enum HistoryRange: Hashable, CaseIterable {
    case any, today, week, month, custom

    var title: String {
        switch self {
        case .any: "Any time"
        case .today: "Today"
        case .week: "Last 7 days"
        case .month: "Last 30 days"
        case .custom: "Choose dates"
        }
    }

    /// Whole days. The end is the start of the day after the last one.
    func span(from: Date, to: Date, now: Date = .now, calendar: Calendar = .current) -> (from: Date?, to: Date?) {
        func day(_ offset: Int, from date: Date) -> Date? { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) }
        return switch self {
        case .any: (nil, nil)
        case .today: (day(0, from: now), nil)
        case .week: (day(-6, from: now), nil)
        case .month: (day(-29, from: now), nil)
        case .custom: (day(0, from: from), day(1, from: to))
        }
    }
}

private enum HistoryAge: Hashable, CaseIterable {
    case week, month, threeMonths, year

    var title: String {
        switch self {
        case .week: "A week…"
        case .month: "A month…"
        case .threeMonths: "Three months…"
        case .year: "A year…"
        }
    }
    var date: Date {
        let (unit, count): (Calendar.Component, Int) = switch self {
        case .week: (.day, 7)
        case .month: (.month, 1)
        case .threeMonths: (.month, 3)
        case .year: (.year, 1)
        }
        // Falls back to deleting nothing.
        return Calendar.current.date(byAdding: unit, value: -count, to: .now) ?? .distantPast
    }
}

private enum HistoryClearing: Hashable {
    case shown, older(HistoryAge), all

    var button: String {
        switch self {
        case .shown: "Delete what is shown"
        case .older: "Delete older entries"
        case .all: "Delete all history"
        }
    }
    var message: String {
        switch self {
        case .shown: "Deletes every entry that matches your search and dates. Where you stopped in each item is kept."
        case .older(let age): "Deletes everything last played before \(age.date.formatted(date: .long, time: .omitted)). Where you stopped in each item is kept."
        case .all: "This can't be undone. Where you stopped in each item is kept."
        }
    }
}

extension HistoryQuery.Sort {
    fileprivate var title: String {
        switch self {
        case .lastPlayed: "Last played"
        case .title: "Title"
        case .playCount: "Times played"
        }
    }
    fileprivate var directions: (up: String, down: String) {
        switch self {
        case .lastPlayed: ("Oldest first", "Newest first")
        case .title: ("A to Z", "Z to A")
        case .playCount: ("Fewest first", "Most first")
        }
    }
}
