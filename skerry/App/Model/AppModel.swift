import Foundation
import Observation
import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import SwiftUI

/// The app's shared state and everything screens can ask for. Get it with `@Environment(AppModel.self) private var app`.
/// Lives as long as the process.
@MainActor @Observable
final class AppModel {
    // MARK: Parts

    @ObservationIgnored let store: LibraryStore
    @ObservationIgnored let registry: SourceRegistry
    @ObservationIgnored let http: HTTPSFirstClient
    @ObservationIgnored let images: ImageLoader
    @ObservationIgnored let player: PlayerModel
    @ObservationIgnored let downloads: DownloadManager
    @ObservationIgnored let localFiles: LocalFiles
    @ObservationIgnored let network: NetworkStatus
    @ObservationIgnored private(set) var feed: FeedRefresher!
    @ObservationIgnored private(set) var transfer: LibraryTransfer!
    /// Ask these only when the matching consent setting is on.
    @ObservationIgnored let sponsorBlock: SponsorBlockClient
    @ObservationIgnored let dislikes: DislikeClient
    @ObservationIgnored let deArrow: DeArrowClient
    /// PeerTube servers this build may contact (design rule 7).
    @ObservationIgnored let reviewedHosts: Set<String>
    @ObservationIgnored let usesSystem: Bool

    @ObservationIgnored private let live: LiveConfig
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var settingsSave: Task<Void, Never>?
    @ObservationIgnored private var toastTimer: Task<Void, Never>?

    // MARK: State

    /// Every setting. Assign to a property or bind to it (`@Bindable var app = app`, then `$app.settings.autoplayNext`); saving is automatic.
    var settings: AppSettings { didSet { if settings != oldValue { settingsChanged(from: oldValue) } } }
    /// Blocks, keyword rules and hide options, compiled.
    private(set) var filter = ContentFilter(FilterRules())
    private(set) var blockedChannels: [BlockedChannel] = []
    private(set) var blockedAuthors: [BlockedAuthor] = []
    private(set) var filterRules: [StoredFilterRule] = []
    private(set) var subscribedRefs: Set<ChannelRef> = []
    private(set) var hasAPIKey = false
    var hasOnboarded: Bool { didSet { defaults.set(hasOnboarded, forKey: Self.onboardedKey) } }

    private var revisions: [LibraryChange: Int] = [:]
    private var progress: [MediaRef: WatchProgress] = [:]

    // MARK: Routing

    var tab: AppTab
    var paths: [AppTab: NavigationPath] = [:]
    var sheet: Sheet?
    /// Runs once the current sheet has closed. Use it for anything that presents something else, which iOS refuses while a sheet is closing.
    @ObservationIgnored var afterSheet: (@MainActor () -> Void)?
    private(set) var toast: Toast?
    /// True while a link is being looked up.
    private(set) var isResolving = false

    private static let settingsKey = "settings"
    private static let onboardedKey = "hasOnboarded"
    private static let apiKeyName = "youtube-api-key"
    private static let sponsorBlockIDName = "sponsorblock-user-id"

    init(_ services: AppServices) {
        store = services.store
        registry = SourceRegistry(services.sources)
        http = (services.http as? HTTPSFirstClient) ?? HTTPSFirstClient(services.http)
        live = services.live
        secrets = services.secrets
        defaults = services.defaults
        usesSystem = services.usesSystem
        reviewedHosts = services.reviewedHosts
        sponsorBlock = SponsorBlockClient(http: services.http, userAgent: "Skerry/\(Config.version)")
        dislikes = DislikeClient(http: services.http)
        deArrow = DeArrowClient(http: services.http)

        let localFolder = services.folder.appending(path: "Local", directoryHint: .isDirectory)
        localFiles = LocalFiles(folder: localFolder)
        var generators = services.imageGenerators
        generators[LocalFiles.artworkScheme] = LocalFiles.artworkGenerator(folder: localFolder)
        images = ImageLoader(generators: generators)
        downloads = DownloadManager(store: services.store, folder: services.folder.appending(path: "Media", directoryHint: .isDirectory),
                                    transport: services.downloads, https: http)
        network = NetworkStatus(isMonitoring: services.usesSystem)
        player = PlayerModel(native: services.nativeEngine, youTube: services.youTubeEngine)

        let saved = services.defaults.data(forKey: Self.settingsKey).flatMap { try? JSONDecoder().decode(AppSettings.self, from: $0) } ?? AppSettings()
        settings = saved
        tab = saved.startTab
        hasOnboarded = services.defaults.bool(forKey: Self.onboardedKey)
        let key = services.secrets.secret(Self.apiKeyName)
        hasAPIKey = key != nil
        services.live.set(apiKey: key)

        feed = FeedRefresher(app: self, defaults: services.defaults, usesSystem: services.usesSystem)
        transfer = LibraryTransfer(app: self, folder: services.folder.appending(path: "Backups", directoryHint: .isDirectory))
        player.attach(to: self)
        downloads.allowsCellular = { [weak self] in self?.settings.downloadOnCellular ?? false }
        applySettings()
        rebuildFilter()
    }

    /// Starts everything that runs for the life of the app. Call once.
    func start() {
        // Subscribed before the first read, so that no change slips between the two.
        let changes = store.changes
        Task {
            for change in LibraryChange.allCases { await libraryChanged(change) }
            for await change in changes { await libraryChanged(change) }
        }
        Task { await downloads.run() }
        Task { await player.restoreQueue() }
    }

    // MARK: Library

    /// Grows whenever one of `changes` happens. Use it to reload: `.task(id: app.revision(.playlists)) { … }`.
    /// Leave `.positions` out of lists: it changes every few seconds during playback. `app.progress(of:)` is live without it.
    func revision(_ changes: LibraryChange...) -> Int { changes.reduce(0) { $0 + revisions[$1, default: 0] } }

    /// Runs `work` on the library and shows a message when it fails. Returns nil then.
    @discardableResult
    func withStore<T: Sendable>(_ work: @Sendable (LibraryStore) async throws -> T) async -> T? {
        do { return try await work(store) } catch is CancellationError { return nil } catch { show(error); return nil }
    }

    private func libraryChanged(_ change: LibraryChange) async {
        switch change {
        case .filters:
            let channels = try? await store.blockedChannels(), authors = try? await store.blockedAuthors(), rules = try? await store.filterRules()
            // All at once, so that nothing is listed as blocked while it still shows.
            (blockedChannels, blockedAuthors, filterRules) = (channels ?? blockedChannels, authors ?? blockedAuthors, rules ?? filterRules)
            rebuildFilter()
            await player.reloadSegments()
        case .subscriptions:
            if let all = try? await store.subscriptions() { subscribedRefs = Set(all.map(\.channel.ref)) }
        case .downloads: await downloads.reload()
        case .positions, .feed, .history, .playlists: break
        }
        revisions[change, default: 0] += 1
    }

    // MARK: Settings

    private func settingsChanged(from old: AppSettings) {
        applySettings()
        if old.hide != settings.hide || old.commentMinimumLikes != settings.commentMinimumLikes { rebuildFilter() }
        if old.refreshInterval != settings.refreshInterval { feed.scheduleBackgroundRun() }
        if !settings.visibleTabs.contains(tab) { tab = settings.startTab }
        player.settingsChanged(from: old)
        settingsSave?.cancel()
        settingsSave = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { saveSettings() }
        }
    }

    private func applySettings() {
        live.set(hosts: peerTubeHosts)
        live.set(blocksAds: settings.blockYouTubeAds)
        Theme.usesTrueBlack = settings.appearance == .black
    }

    /// Writes settings now. Called when the app leaves the screen.
    func saveSettings() {
        settingsSave?.cancel()
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
    }

    /// Reviewed PeerTube servers the user has left on.
    var peerTubeHosts: [String] { reviewedHosts.filter { settings.enabledPeerTubeHosts?.contains($0) ?? true }.sorted() }

    private func rebuildFilter() {
        filter = ContentFilter(Self.rules(channels: blockedChannels, authors: blockedAuthors, keywords: filterRules, settings: settings))
    }

    static func rules(channels: [BlockedChannel], authors: [BlockedAuthor], keywords: [StoredFilterRule], settings: AppSettings) -> FilterRules {
        FilterRules(
            keywords: keywords.filter(\.isEnabled).compactMap { rule in
                guard let field = KeywordRule.Field(rawValue: rule.field.rawValue) else { return nil }
                return KeywordRule(rule.isRegex ? "/\(rule.pattern)/" : rule.pattern, fields: [field],
                                   scopes: Set(rule.scopes.compactMap { FilterScope(rawValue: $0.rawValue) }))
            },
            blockedChannels: Set(channels.map(\.channel.ref)), blockedAuthorIDs: Set(authors.map(\.authorID)),
            hide: settings.hide, minimumCommentLikes: settings.commentMinimumLikes)
    }

    // MARK: Sources

    /// Sources in this build, in display order. `.local` is not one: My Files has its own screen.
    var allowedSources: Set<SourceID> { Set(registry.sources.keys) }
    var availableSources: [SourceID] { SourceID.allCases.filter { registry[$0] != nil } }
    /// Sources to offer in Explore and Search.
    var enabledSources: [SourceID] { availableSources.filter(settings.enabledSources.contains) }

    /// False for a source that is off or not in this build, and for PeerTube servers that are not reviewed.
    func canUse(_ source: SourceID, host: String) -> Bool {
        guard registry[source] != nil, settings.enabledSources.contains(source) else { return false }
        if source == .peertube { return reviewedHosts.contains(host) }
        return source != .youtube || settings.youTubeTermsAccepted
    }

    func source(_ id: SourceID) throws -> any MediaSource { try registry.source(id) }

    /// Details of any item, including the user's own files. Never returns a sensitive item.
    func detail(_ ref: MediaRef) async throws -> MediaDetail {
        if ref.source == .local {
            guard let detail = localFiles.detail(for: ref) else { throw SourceError.notFound }
            return detail
        }
        let detail = try await registry.source(ref.source).detail(ref)
        guard !detail.item.isSensitive else { throw SourceError.unsupported }
        return detail
    }

    /// Stores or, with nil, deletes the YouTube Data API key. False when the Keychain refused.
    @discardableResult
    func setAPIKey(_ key: String?) -> Bool {
        let key = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = key?.isEmpty == false ? key : nil
        guard secrets.setSecret(value, for: Self.apiKeyName) else { return false }
        live.set(apiKey: value)
        hasAPIKey = value != nil
        return true
    }

    /// Made on first use. SponsorBlock treats it like a password.
    var sponsorBlockUserID: String {
        if let id = secrets.secret(Self.sponsorBlockIDName) { return id }
        let id = SponsorBlockClient.makeUserID()
        secrets.setSecret(id, for: Self.sponsorBlockIDName)
        return id
    }

    var hasSponsorBlockUserID: Bool { secrets.secret(Self.sponsorBlockIDName) != nil }

    /// Forgets the id. The next vote or submission makes a new one, which nobody can connect with the old. False when the Keychain refused.
    @discardableResult
    func resetSponsorBlockUserID() -> Bool { secrets.setSecret(nil, for: Self.sponsorBlockIDName) }

    /// Forgets all progress in lists that are open, after it was deleted from the library.
    func forgetProgress() { progress = [:] }

    /// Runs `action` at once, or after the user agrees to YouTube's terms when `source` is YouTube and they have not yet.
    func afterTerms(for source: SourceID, _ action: @escaping @MainActor () -> Void) {
        if source == .youtube, !settings.youTubeTermsAccepted { sheet = .youTubeTerms(onAccept: action) } else { action() }
    }

    // MARK: Watched state

    /// Progress of an item, for the waterline. Call `loadProgress` for the items first; `MediaCollection` and `visible` do.
    func progress(of ref: MediaRef) -> WatchProgress? { progress[ref] }
    func isWatched(_ ref: MediaRef) -> Bool { progress[ref]?.isWatched ?? false }

    func loadProgress(for refs: [MediaRef]) async {
        guard !refs.isEmpty, let found = try? await store.positions(for: refs) else { return }
        for ref in refs where progress[ref] != found[ref] { progress[ref] = found[ref] }
    }

    /// Called by the player so that lists follow along.
    func note(_ new: WatchProgress?, for ref: MediaRef) { if progress[ref] != new { progress[ref] = new } }

    /// Removes what the user's filters hide. Use it on every list that comes from a source.
    func visible(_ items: [MediaItem], in scope: FilterScope) async -> [MediaItem] {
        await loadProgress(for: items.map(\.ref))
        return filter.apply(items, in: scope, isWatched: isWatched)
    }

    func visible(_ results: [SearchResult]) async -> [SearchResult] {
        await loadProgress(for: results.compactMap { if case .media(let item) = $0 { item.ref } else { nil } })
        return filter.apply(results, isWatched: isWatched)
    }

    func setWatched(_ watched: Bool, _ items: [MediaItem]) {
        Task {
            let before = progress
            guard await withStore({ store in
                for item in items {
                    if watched { try await store.savePosition(0, duration: nil, finished: true, for: item.ref) } else { try await store.clearPosition(for: item.ref) }
                }
                return true
            }) != nil else { return }
            for item in items { note(watched ? WatchProgress(position: 0, duration: nil, isFinished: true, updatedAt: .now) : nil, for: item.ref) }
            show(watched ? "Marked as watched" : "Marked as not watched", symbol: watched ? "checkmark.circle" : "circle", undo: { [self] in
                Task {
                    await withStore { store in
                        for item in items {
                            if let old = before[item.ref] {
                                try await store.savePosition(old.position, duration: old.duration, finished: old.isFinished, for: item.ref)
                            } else { try await store.clearPosition(for: item.ref) }
                        }
                    }
                    for item in items { note(before[item.ref], for: item.ref) }
                }
            })
        }
    }

    // MARK: Playing

    /// Plays `item`. With `list`, the whole list becomes the queue and playback goes on from `item`.
    func open(_ item: MediaItem, in list: [MediaItem] = [], startAt: Double? = nil) {
        guard item.kind != .upcoming else {
            show("This hasn't started yet", symbol: "calendar")
            return
        }
        afterTerms(for: item.ref.source) { [self] in
            let playable = list.filter { $0.kind != .upcoming || $0.ref == item.ref }
            if let index = playable.firstIndex(where: { $0.ref == item.ref }) {
                player.play(playable, startingAt: index, at: startAt)
            } else {
                player.play([item], at: startAt)
            }
        }
    }

    /// For a reference without an item, such as a notification or a link.
    func open(_ ref: MediaRef, startAt: Double? = nil) {
        afterTerms(for: ref.source) { [self] in
            Task {
                isResolving = true
                defer { isResolving = false }
                do {
                    let detail = try await detail(ref)
                    player.play([detail.item], at: startAt, detail: detail)
                } catch is CancellationError {} catch { show(error) { [self] in open(ref, startAt: startAt) } }
            }
        }
    }

    func playNext(_ items: [MediaItem]) {
        player.insertNext(items)
        show(items.count == 1 ? "Plays next" : "\(items.count) items play next", symbol: "text.line.first.and.arrowtriangle.forward")
    }

    func playLast(_ items: [MediaItem]) {
        player.append(items)
        show(items.count == 1 ? "Added to the queue" : "\(items.count) items added to the queue", symbol: "text.line.last.and.arrowtriangle.forward")
    }

    // MARK: Channels

    func isSubscribed(to ref: ChannelRef) -> Bool { subscribedRefs.contains(ref) }

    func subscribe(to channel: ChannelSummary) {
        afterTerms(for: channel.ref.source) { [self] in
            Task {
                guard let channel = await lasting(channel), await withStore({ try await $0.subscribe(to: channel) }) != nil else { return }
                show("Following \(channel.name)", symbol: "checkmark.circle")
                await feed.refresh(channel.ref)
            }
        }
    }

    func unsubscribe(from channel: ChannelSummary) {
        Task {
            guard let channel = await lasting(channel) else { return }
            let old = (try? await store.subscription(for: channel.ref)) ?? nil
            let groups = (try? await store.groupIDs(containing: channel.ref)) ?? []
            guard await withStore({ try await $0.unsubscribe(from: channel.ref) }) == true else { return }
            show("No longer following \(channel.name)", symbol: "minus.circle", undo: { [self] in
                Task {
                    await withStore { store in
                        try await store.subscribe(to: channel)
                        for group in groups { try await store.addToGroup(group, channels: [channel.ref]) }
                        guard let old else { return }
                        try await store.setNotify(old.notify, for: channel.ref)
                        try await store.setTrim(start: old.trimStart, end: old.trimEnd, for: channel.ref)
                        try await store.setPlaybackSpeed(old.playbackSpeed, for: channel.ref)
                    }
                    await feed.refresh(channel.ref)
                }
            })
        }
    }

    func block(_ channel: ChannelSummary) {
        Task {
            guard let channel = await lasting(channel), await withStore({ try await $0.block(channel) }) != nil else { return }
            show("\(channel.name) is blocked", symbol: "hand.raised", undo: { [self] in
                Task { await withStore { try await $0.unblock(channel.ref) } }
            })
        }
    }

    /// Hides a commenter everywhere.
    func block(author comment: Comment, on source: SourceID) {
        Task {
            let author = BlockedAuthor(source: source, authorID: comment.authorID, name: comment.authorName)
            guard await withStore({ try await $0.block(author) }) != nil else { return }
            show("\(comment.authorName) is blocked", symbol: "hand.raised", undo: { [self] in
                Task { await withStore { try await $0.unblockAuthor(author.authorID, source: source) } }
            })
        }
    }

    /// YouTube sometimes gives only a handle, which can change hands. The library keeps the permanent id, so it is looked up first.
    private func lasting(_ channel: ChannelSummary) async -> ChannelSummary? {
        guard channel.ref.source == .youtube, channel.ref.id.hasPrefix("@") else { return channel }
        do { return try await registry.source(.youtube).channel(channel.ref).summary } catch { show(error); return nil }
    }

    // MARK: Sharing and reporting

    /// For `ShareLink`. Nil for the user's own files. `time` adds a start time where the source supports one.
    func shareURL(for item: MediaItem, at time: Double? = nil) -> URL? {
        guard item.ref.source != .local, let url = item.webURL else { return nil }
        guard let time, time >= 1, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        let seconds = Int(time)
        switch item.ref.source {
        case .youtube: parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "t", value: "\(seconds)s")]
        case .peertube: parts.queryItems = (parts.queryItems ?? []) + [URLQueryItem(name: "start", value: "\(seconds)s")]
        case .ccc: parts.fragment = "t=\(seconds)"
        case .podcast, .archive, .local: return url
        }
        return parts.url ?? url
    }

    func report(_ target: ReportTarget) { sheet = .report(target) }

    func openInBrowser(_ url: URL) { UIApplication.shared.open(url) }

    // MARK: Links

    /// Opens an address inside Skerry when a source knows it. Otherwise `fallsBackToBrowser` decides between the browser and a message.
    func openLink(_ url: URL, fallsBackToBrowser: Bool = true) {
        if let inner = Self.innerLink(url) { return openLink(inner, fallsBackToBrowser: false) }
        guard url.scheme == "https" || url.scheme == "http" else {
            if fallsBackToBrowser { openInBrowser(url) }
            return
        }
        afterTerms(for: YouTubeURL.isYouTube(url) && Config.hasYouTube ? .youtube : .podcast) { [self] in
            Task {
                isResolving = true
                defer { isResolving = false }
                do {
                    if let link = try await registry.resolve(url) { navigate(to: link) } else if fallsBackToBrowser { openInBrowser(url) } else {
                        show("No source in Skerry recognises this link", symbol: "link", actionTitle: "Open in browser") { [self] in openInBrowser(url) }
                    }
                } catch is CancellationError {} catch {
                    if fallsBackToBrowser { openInBrowser(url) } else { show(error) { [self] in openLink(url, fallsBackToBrowser: false) } }
                }
            }
        }
    }

    /// `skerry://open?url=https…`
    private static func innerLink(_ url: URL) -> URL? {
        guard url.scheme == "skerry", let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "url" })?.value,
              let inner = URL(string: value), inner.scheme == "https" || inner.scheme == "http" else { return nil }
        return inner
    }

    func navigate(to link: ResolvedLink) {
        switch link {
        case .media(let ref, let time): open(ref, startAt: time)
        case .channel(let ref): go(to: .channel(ref))
        case .playlist(let name, let items): go(to: .remotePlaylist(name: name, items: items))
        }
    }

    /// Links saved by the share extension since the last look.
    func openInbox() {
        let links = LinkInbox.take()
        if links.count == 1 { openLink(links[0], fallsBackToBrowser: false) } else if !links.isEmpty { sheet = .inbox(links) }
    }

    // MARK: Navigation

    /// Pushes a screen onto the current tab, or onto `tab`. Closes sheets and shrinks the player so that it can be seen.
    func go(to route: Route, in tab: AppTab? = nil) {
        if let tab, settings.visibleTabs.contains(tab) { self.tab = tab }
        sheet = nil
        player.minimize()
        paths[self.tab, default: NavigationPath()].append(route)
    }

    func path(for tab: AppTab) -> Binding<NavigationPath> {
        Binding { self.paths[tab] ?? NavigationPath() } set: { self.paths[tab] = $0 }
    }

    // MARK: Messages

    /// Shows a short message. Write it as a plain statement without a full stop.
    func show(_ text: String, symbol: String = "checkmark.circle", undo: (@MainActor () -> Void)? = nil) {
        present(Toast(text: text, symbol: symbol, actionTitle: undo == nil ? nil : "Undo", action: undo))
    }

    func show(_ text: String, symbol: String, actionTitle: String, action: @escaping @MainActor () -> Void) {
        present(Toast(text: text, symbol: symbol, actionTitle: actionTitle, action: action))
    }

    /// With `retry`, the message offers to try again where that can help: after a link there is nothing on screen to tap once more.
    func show(_ error: any Error, retry: (@MainActor () -> Void)? = nil) {
        let text = ErrorText(error)
        if text.fix == .apiKey {
            show(text.title, symbol: text.symbol, actionTitle: "Set up") { [self] in go(to: .settings(.youTube), in: .settings) }
        } else {
            let retry = text.fix == .retry ? retry : nil
            present(Toast(text: "\(text.title). \(text.message)", symbol: text.symbol, actionTitle: retry == nil ? nil : "Try again", action: retry))
        }
    }

    func message(for error: any Error) -> String { ErrorText(error).message }

    func dismissToast() {
        toastTimer?.cancel()
        toast = nil
    }

    private func present(_ new: Toast) {
        toast = new
        AccessibilityNotification.Announcement(new.text).post()
        toastTimer?.cancel()
        let time = Duration.seconds(new.action == nil ? 3 : 6) + .milliseconds(new.text.count * 30)
        toastTimer = Task {
            try? await Task.sleep(for: time)
            if !Task.isCancelled, toast?.id == new.id { toast = nil }
        }
    }

    // MARK: App life cycle

    func becameActive() {
        player.becameActive()
        openInbox()
        Task {
            await feed.refreshDue()
            await transfer.backUpIfDue()
        }
    }

    func enteredBackground() {
        player.enteredBackground()
        saveSettings()
        feed.scheduleBackgroundRun()
    }
}
