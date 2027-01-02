import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Saved copies and running downloads.
struct DownloadsView: View {
    private enum Deletion: Hashable { case watched, all }

    @Environment(AppModel.self) private var app
    @Environment(DownloadManager.self) private var downloads
    @Environment(NetworkStatus.self) private var network
    @AppStorage("downloads.sort") private var sort = DownloadSort.newest
    @State private var search = ""
    @State private var freeBytes: Int64?
    /// Saved files under readable names, for sharing.
    @State private var named: [UUID: URL] = [:]
    @State private var deletion: Deletion?

    var body: some View {
        content
            .screen("downloads", title: "Downloads")
            .toolbar { toolbar }
            .confirmationDialog("Delete saved copies?", isPresented: Binding { deletion != nil } set: { if !$0 { deletion = nil } },
                                titleVisibility: .visible, presenting: deletion) { choice in
                Button(choice == .all ? "Delete all" : "Delete watched", role: .destructive) { delete(choice) }
            } message: { choice in
                Text(choice == .all ? "Deletes every saved copy and stops what is being saved." : "Deletes the copies of everything you have watched. Your history stays.")
            }
            .task(id: downloads.records.map(\.id)) { await app.loadProgress(for: downloads.records.map(\.item.ref)) }
            .task(id: finished.map(\.id)) {
                named = NamedCopies.make(for: finished.map { ($0.id, $0.item.title, downloads.fileURL(for: $0)) })
                freeBytes = DownloadManager.freeBytes()
            }
            .onDisappear { NamedCopies.clear() }
    }

    @ViewBuilder private var content: some View {
        if downloads.records.isEmpty {
            ScrollView {
                EmptyState("Nothing saved", message: "Podcasts, and videos whose publisher or licence allows it, can be kept for when you are offline. Hold an item and choose Download.",
                           symbol: "arrow.down.circle")
                    .padding(.top, Spacing.xxl)
            }
        } else { list }
    }

    // MARK: List

    private var found: [DownloadRecord] {
        let words = search.split(whereSeparator: \.isWhitespace)
        let matches = downloads.records.filter { record in
            words.allSatisfy { record.item.title.localizedStandardContains($0) || record.item.channel?.name.localizedStandardContains($0) == true }
        }
        return sort.apply(to: matches)
    }
    private var finished: [DownloadRecord] { downloads.records.filter { $0.state == .finished } }
    private var unfinished: [DownloadRecord] { downloads.records.filter { $0.state != .finished } }

    private var list: some View {
        let found = found
        let waiting = found.filter { $0.state != .finished }, saved = found.filter { $0.state == .finished }
        return List {
            notice
            if !waiting.isEmpty {
                LibraryHeader("In progress")
                ForEach(waiting) { DownloadRow(record: $0, sharedFile: nil, list: []) }
            }
            if !saved.isEmpty {
                LibraryHeader("Saved") { Text(space).font(.meta).foregroundStyle(Theme.secondaryText) }
                ForEach(saved) { DownloadRow(record: $0, sharedFile: named[$0.id], list: saved.map(\.item)) }
            }
            if found.isEmpty {
                EmptyState("No matches", message: "No download has “\(search.trimmedName)” in its title or channel name.", symbol: "magnifyingglass").libraryWideRow()
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Title or channel")
    }

    private var space: String {
        let used = Format.fileSize(downloads.usedBytes)
        return freeBytes.map { "\(used) · \(Format.fileSize($0)) free" } ?? used
    }

    @ViewBuilder private var notice: some View {
        if downloads.records.contains(where: { $0.state == .downloading || $0.state == .queued }) {
            if !network.isOnline {
                LibraryNotice(text: "No connection. Downloads go on when you are back online.", symbol: "wifi.slash")
            } else if network.isCellular, !app.settings.downloadOnCellular {
                LibraryNotice(text: "Downloads wait for Wi-Fi, because downloading over mobile data is off.", symbol: "antenna.radiowaves.left.and.right", actionTitle: "Change") {
                    app.go(to: .settings(.storage))
                }
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if downloads.records.count > 1 { ToolbarItem(placement: .topBarTrailing) { sortMenu } }
        if !downloads.records.isEmpty { ToolbarItem(placement: .topBarTrailing) { moreMenu } }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sort) { ForEach(DownloadSort.allCases, id: \.self) { Text($0.title).tag($0) } }
        } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            .accessibilityIdentifier("downloads.sort")
    }

    private var moreMenu: some View {
        let running = unfinished.filter { $0.state == .downloading || $0.state == .queued }
        let stopped = unfinished.filter { $0.state != .downloading && $0.state != .queued }
        return Menu {
            if !running.isEmpty { Button("Pause all", systemImage: "pause") { each(running) { try await downloads.pause($0) } } }
            if !stopped.isEmpty { Button("Resume all", systemImage: "arrow.down.circle") { each(stopped) { try await downloads.resume($0) } } }
            Button("Download settings", systemImage: "gearshape") { app.go(to: .settings(.storage)) }
            Divider()
            if !watched.isEmpty { Button("Delete watched…", systemImage: "checkmark.circle.badge.xmark", role: .destructive) { deletion = .watched } }
            Button("Delete all…", systemImage: "trash", role: .destructive) { deletion = .all }
        } label: { Label("More", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("downloads.more")
    }

    private var watched: [DownloadRecord] { finished.filter { app.isWatched($0.item.ref) } }

    private func delete(_ choice: Deletion) {
        NamedCopies.clear()
        each(choice == .all ? downloads.records : watched) { try await downloads.remove($0) }
    }

    /// Stops at the first problem, which the others would most likely have too.
    private func each(_ records: [DownloadRecord], _ work: @escaping @MainActor (UUID) async throws -> Void) {
        Task { do { for record in records { try await work(record.id) } } catch { app.show(error) } }
    }
}

/// One download: what it is, how far it is, why it may be kept, and what can be done now.
private struct DownloadRow: View {
    @Environment(AppModel.self) private var app
    @Environment(DownloadManager.self) private var downloads
    var record: DownloadRecord
    /// The saved file under a readable name. Nil until it is there.
    var sharedFile: URL?
    /// Everything that plays after this one.
    var list: [MediaItem]

    private var isSaved: Bool { record.state == .finished }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if isSaved {
                Button { app.open(record.item, in: list) } label: { MediaRow(item: record.item) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plays the saved copy")
                    .accessibilityIdentifier("media.\(record.item.id)")
            } else {
                MediaRow(item: record.item)
            }
            HStack(spacing: Spacing.m) {
                status.frame(maxWidth: .infinity, alignment: .leading)
                control.font(.title3).foregroundStyle(Theme.text)
            }
            if let fraction, !isSaved { Waterline(progress: nil, marks: [.init(start: 0, end: fraction, color: Theme.tide)]) }
        }
        .contextMenu { MediaMenu(item: record.item, extra: actions) }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete).tint(Theme.kelp)
        }
        .plainRow()
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(statusText).font(.clock).foregroundStyle(isFailed ? Theme.alert : Theme.mark)
            Text("\(record.option.label) · \(record.option.permission.shortText)").font(.meta).foregroundStyle(Theme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var control: some View {
        switch record.state {
        case .queued, .downloading: IconButton("Pause", symbol: "pause.circle") { run { try await downloads.pause(record.id) } }
        case .paused: IconButton("Resume", symbol: "arrow.down.circle") { run { try await downloads.resume(record.id) } }
        case .failed: IconButton("Try again", symbol: "arrow.clockwise.circle") { run { try await downloads.resume(record.id) } }
        case .finished:
            if let sharedFile {
                ShareLink(item: sharedFile, subject: Text(record.item.title)) {
                    Image(systemName: "square.and.arrow.up").font(.body).frame(minWidth: 44, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Share file")
                .accessibilityIdentifier("download.share")
            }
        }
    }

    private var isFailed: Bool { if case .failed = record.state { true } else { false } }

    private var fraction: Double? {
        if let live = downloads.progress[record.id] { return live }
        guard let size = record.byteSize, size > 0 else { return nil }
        return min(Double(record.receivedBytes) / Double(size), 1)
    }

    private var statusText: String {
        let size = record.byteSize.map { Format.fileSize($0) }
        let part = fraction.flatMap { fraction in size.map { "\(Int(fraction * 100))% of \($0)" } } ?? size
        switch record.state {
        case .queued: return "Waiting"
        case .downloading: return part.map { "Saving, \($0)" } ?? "Saving"
        case .paused: return part.map { "Paused, \($0)" } ?? "Paused"
        case .finished: return size ?? "Saved"
        case .failed(let reason): return reason
        }
    }

    private var actions: [MediaAction] {
        var actions: [MediaAction] = []
        switch record.state {
        case .queued, .downloading: actions.append(.init(title: "Pause download", symbol: "pause.circle") { run { try await downloads.pause(record.id) } })
        case .paused: actions.append(.init(title: "Resume download", symbol: "arrow.down.circle") { run { try await downloads.resume(record.id) } })
        case .failed: actions.append(.init(title: "Try again", symbol: "arrow.clockwise.circle") { run { try await downloads.resume(record.id) } })
        case .finished: break
        }
        actions.append(.init(title: isSaved ? "Delete saved copy" : "Cancel download", symbol: "trash", isDestructive: true, perform: delete))
        return actions
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        Task { do { try await work() } catch { app.show(error) } }
    }

    private func delete() {
        NamedCopies.clear(record.id)
        run {
            try await downloads.remove(record.id)
            app.show(isSaved ? "Saved copy deleted" : "Download cancelled", symbol: "trash", actionTitle: "Save again") {
                run { try await downloads.add(record.item, option: record.option) }
            }
        }
    }
}

private enum DownloadSort: String, CaseIterable {
    case newest, title, size

    var title: String {
        switch self {
        case .newest: "Newest first"
        case .title: "Title"
        case .size: "Largest first"
        }
    }

    /// `records` are newest first.
    func apply(to records: [DownloadRecord]) -> [DownloadRecord] {
        switch self {
        case .newest: records
        case .title: records.sorted { $0.item.title.localizedStandardCompare($1.item.title) == .orderedAscending }
        case .size: records.sorted { ($0.byteSize ?? 0) > ($1.byteSize ?? 0) }
        }
    }
}

/// Saved files have names only the app understands. For sharing, each gets a second name (a hard link, which takes no space) in a temporary folder.
enum NamedCopies {
    private static var folder: URL { .temporaryDirectory.appending(path: "NamedCopies", directoryHint: .isDirectory) }

    static func make(for files: [(id: UUID, title: String, file: URL)]) -> [UUID: URL] {
        clear()
        var made: [UUID: URL] = [:]
        for (id, title, file) in files {
            let place = folder.appending(path: id.uuidString, directoryHint: .isDirectory)
            let named = place.appending(path: fileName(title: title, type: file.pathExtension))
            do {
                try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                try FileManager.default.linkItem(at: file, to: named)
                made[id] = named
            } catch {
                // The plain name is better than no way to share.
                if FileManager.default.fileExists(atPath: file.path) { made[id] = file }
            }
        }
        return made
    }

    /// While a second name exists, deleting a download frees no space. Nil clears them all.
    static func clear(_ id: UUID? = nil) {
        try? FileManager.default.removeItem(at: id.map { folder.appending(path: $0.uuidString) } ?? folder)
    }

    static func fileName(title: String, type: String) -> String {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.newlines).union(.controlCharacters)).joined(separator: " ").trimmedName
        // The file system counts bytes, and a name in some scripts takes four for each character.
        var short = name.hasPrefix(".") ? String(name.drop { $0 == "." }) : name
        while short.utf8.count > 200 { short.removeLast() }
        return "\(short.isEmpty ? "Skerry" : short)\(type.isEmpty ? "" : ".\(type)")"
    }
}
