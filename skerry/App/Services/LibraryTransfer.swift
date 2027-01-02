import CryptoKit
import Foundation
import Observation
import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import SkerryTransfer

/// Imports from other apps, Skerry backups, and exports.
@MainActor @Observable
final class LibraryTransfer {
    /// What a picked file holds, for the user to confirm before anything is saved.
    enum Preview {
        /// From another app. Already limited to sources and servers Skerry offers; `skipped` says what was left out.
        case library(ImportedLibrary)
        case backup(LibrarySnapshot)
        case settings(AppSettings.ImportResult)
    }

    struct Summary: Equatable {
        var subscriptions = 0, playlists = 0, history = 0
        /// Links that no source recognised or that failed to load.
        var failedLinks: [URL] = []
    }

    enum ExportKind: String, CaseIterable, Identifiable {
        case backup, settings, opml, newPipe
        var id: String { rawValue }
        var title: String {
            switch self {
            case .backup: "Whole library"
            case .settings: "Settings only"
            case .opml: "Subscriptions as OPML"
            case .newPipe: "Subscriptions for NewPipe and PipePipe"
            }
        }
        var detail: String {
            switch self {
            case .backup: "Everything except media files, as JSON"
            case .settings: "A readable text file"
            case .opml: "Podcast apps and feed readers can open this"
            case .newPipe: "The subscriptions file those apps import"
            }
        }
    }

    struct Export: Identifiable {
        /// In a temporary folder, ready for `ShareLink` or `.fileMover`.
        var url: URL
        var skipped: [Skipped]
        var id: URL { url }
    }

    struct Backup: Identifiable, Hashable {
        var url: URL
        var date: Date
        var byteSize: Int64
        var id: URL { url }
    }

    /// While links from an import are being looked up.
    private(set) var linkProgress: (done: Int, total: Int)?
    /// Automatic backups on this device, newest first.
    private(set) var backups: [Backup] = []

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let folder: URL
    private static let settingsKey = "app"
    private static let keptBackups = 5

    init(app: AppModel, folder: URL) {
        self.app = app; self.folder = folder
        listBackups()
    }

    // MARK: Import

    /// For a file picked with `.fileImporter`.
    func read(_ url: URL) async throws -> Preview {
        let data = try await Task.detached {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }.value
        return try await read(data, fileName: url.lastPathComponent)
    }

    func read(_ data: Data, fileName: String) async throws -> Preview {
        if let settings = try? app.settings.importing(data) { return .settings(settings) }
        let allowed = app.allowedSources, hosts = app.reviewedHosts
        return try await Task.detached {
            if Self.looksLikeBackup(data) { return Preview.backup(try LibrarySnapshot(jsonData: data)) }
            let library = try importLibrary(data: data, fileName: fileName)
            return .library(library.keeping(otherwise: "From a site Skerry doesn't include") { source, host in
                allowed.contains(source) && (source != .peertube || hosts.contains(host))
            })
        }.value
    }

    /// Skerry's own files start with an object that has both keys; foreign JSON does not.
    nonisolated private static func looksLikeBackup(_ data: Data) -> Bool {
        struct Probe: Decodable { var version: Int; var createdAt: Double }
        return (try? JSONDecoder().decode(Probe.self, from: data)) != nil
    }

    /// Saves what the preview showed. `mode` matters for backups only; a foreign library is always merged.
    /// Merging adds to the library and leaves the settings alone.
    func apply(_ preview: Preview, mode: RestoreMode = .merge) async throws -> Summary {
        switch preview {
        case .settings(let result):
            app.settings = result.settings
            return Summary()
        case .backup(let snapshot):
            try await app.store.restore(snapshot, mode: mode)
            if mode == .replace, let text = snapshot.settings[Self.settingsKey], let result = try? app.settings.importing(Data(text.utf8)) { app.settings = result.settings }
            return Summary(subscriptions: snapshot.subscriptions.count, playlists: snapshot.playlists.count, history: snapshot.history.count)
        case .library(let library):
            let snapshot = Self.snapshot(from: library)
            try await app.store.restore(snapshot, mode: .merge)
            var summary = Summary(subscriptions: snapshot.subscriptions.count, playlists: snapshot.playlists.count, history: snapshot.history.count)
            try await add(library.links, to: &summary)
            return summary
        }
    }

    /// Turns a foreign library into one the store can merge. Ids derive from names, so importing the same file twice adds nothing twice.
    nonisolated static func snapshot(from library: ImportedLibrary, at now: Date = .now) -> LibrarySnapshot {
        var result = LibrarySnapshot(createdAt: now)
        var media: [MediaRef: MediaItem] = [:]
        func note(_ item: MediaItem) { if media[item.ref] == nil { media[item.ref] = item } }

        result.subscriptions = library.subscriptions.map { ChannelSubscription(channel: $0, dateAdded: now) }
        let subscribed = Set(library.subscriptions.map(\.ref))
        var ids = StableIDs()
        result.groups = library.groups.compactMap { group in
            let members = group.members.filter(subscribed.contains)
            return members.isEmpty ? nil : .init(id: ids.next("group", group.name), name: group.name, symbol: "folder", members: members)
        }
        result.playlists = library.playlists.compactMap { list in
            guard !list.items.isEmpty else { return nil }
            list.items.forEach(note)
            return .init(id: ids.next("playlist", list.name), name: list.name, createdAt: now, entries: list.items.map { .init(media: $0.ref, addedAt: now) })
        }

        var plays: [MediaRef: LibrarySnapshot.HistoryItem] = [:]
        for entry in library.history {
            note(entry.item)
            // Other apps keep one row per day; here an item has one row with every play added up.
            var row = plays[entry.item.ref] ?? .init(media: entry.item.ref, lastPlayed: entry.date, playCount: 0)
            row.playCount += entry.count
            row.lastPlayed = max(row.lastPlayed, entry.date)
            plays[entry.item.ref] = row
        }
        result.history = plays.values.sorted { ($0.lastPlayed, $0.media.key) > ($1.lastPlayed, $1.media.key) }
        result.positions = library.positions.map {
            .init(media: $0.ref, progress: WatchProgress(position: $0.seconds, duration: media[$0.ref]?.duration,
                                                         updatedAt: plays[$0.ref]?.lastPlayed ?? Date(timeIntervalSince1970: 0)))
        }
        // Newest first in the file, without dates.
        result.searches = library.searches.enumerated().map { .init(text: $1, lastUsed: now.addingTimeInterval(-Double($0 + 1))) }
        result.media = media.values.sorted { $0.id < $1.id }
        return result
    }

    private struct StableIDs {
        private var used: [String: Int] = [:]
        mutating func next(_ kind: String, _ name: String) -> UUID {
            let key = "\(kind)\n\(name)"
            let count = used[key, default: 0]
            used[key] = count + 1
            let b = Array(SHA256.hash(data: Data("\(key)\n\(count)".utf8)))
            return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
        }
    }

    /// Looks up addresses one at a time: each costs a request, and a burst of them would look like abuse to the other side.
    private func add(_ links: [URL], to summary: inout Summary) async throws {
        guard !links.isEmpty else { return }
        defer { linkProgress = nil }
        var loose: [MediaItem] = []
        for (i, url) in links.enumerated() {
            linkProgress = (i, links.count)
            try Task.checkCancellation()
            do {
                switch try await app.registry.resolve(url) {
                case .channel(let ref):
                    let channel = try await app.registry.source(ref.source).channel(ref)
                    if try await app.store.subscribe(to: channel.summary) { summary.subscriptions += 1 }
                case .media(let ref, _):
                    loose.append(try await app.registry.source(ref.source).detail(ref).item)
                case .playlist(let name, let items):
                    let list = try await app.store.createPlaylist(name: name)
                    try await app.store.addToPlaylist(list.id, items: items)
                    summary.playlists += 1
                case nil:
                    summary.failedLinks.append(url)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                summary.failedLinks.append(url)
            }
        }
        if !loose.isEmpty {
            let list = try await app.store.createPlaylist(name: "Imported links")
            try await app.store.addToPlaylist(list.id, items: loose, skippingDuplicates: true)
            summary.playlists += 1
        }
    }

    // MARK: Export

    func export(_ kind: ExportKind) async throws -> Export {
        let day = Date.now.formatted(.iso8601.year().month().day())
        let file: ExportedFile, name: String
        switch kind {
        case .backup:
            (file, name) = (ExportedFile(data: try await backupData()), "Skerry \(day).json")
        case .settings:
            (file, name) = (ExportedFile(data: try app.settings.exported()), "Skerry settings \(day).json")
        case .opml:
            let groups = try await app.store.groups()
            var members: [ImportedGroup] = []
            for group in groups { members.append(ImportedGroup(name: group.name, members: try await app.store.subscriptions(in: .group(group.id)).map(\.channel.ref))) }
            (file, name) = (OPML.export(subscriptions: try await app.store.subscriptions().map(\.channel), groups: members, title: "Skerry subscriptions"), "Skerry subscriptions \(day).opml")
        case .newPipe:
            (file, name) = (try NewPipeSubscriptions.exportJSON(try await app.store.subscriptions().map(\.channel)), "subscriptions \(day).json")
        }
        let folder = URL.temporaryDirectory.appending(path: "Export")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try file.data.write(to: url, options: .atomic)
        return Export(url: url, skipped: file.skipped)
    }

    private func backupData() async throws -> Data {
        let settings = String(decoding: try app.settings.exported(), as: UTF8.self)
        let snapshot = try await app.store.snapshot(settings: [Self.settingsKey: settings])
        return try await Task.detached { try snapshot.jsonData() }.value
    }

    // MARK: Automatic backups

    func backUpNow() async throws {
        let data = try await backupData()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Int(Date.now.timeIntervalSince1970)
        try data.write(to: folder.appending(path: "Skerry-\(stamp).json"), options: .atomic)
        listBackups()
        for old in backups.dropFirst(Self.keptBackups) { try? FileManager.default.removeItem(at: old.url) }
        listBackups()
    }

    func backUpIfDue() async {
        guard let interval = app.settings.backupInterval.seconds else { return }
        if let last = backups.first?.date, Date.now.timeIntervalSince(last) < interval { return }
        do { try await backUpNow() } catch { app.show("The automatic backup failed: \(app.message(for: error))", symbol: "exclamationmark.triangle") }
    }

    func deleteBackup(_ backup: Backup) {
        try? FileManager.default.removeItem(at: backup.url)
        listBackups()
    }

    private func listBackups() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        backups = files.compactMap { url in
            // The date is in the name, so copying or restoring the folder does not change it.
            guard let stamp = Double(url.deletingPathExtension().lastPathComponent.replacing("Skerry-", with: "")) else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return Backup(url: url, date: Date(timeIntervalSince1970: stamp), byteSize: Int64(size))
        }.sorted { $0.date > $1.date }
    }
}
