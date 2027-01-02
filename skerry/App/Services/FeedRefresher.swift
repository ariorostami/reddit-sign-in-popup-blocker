import BackgroundTasks
import Foundation
import Observation
import SkerryLogic
import SkerryModel
import SkerryStore
import UserNotifications

/// Checks subscribed channels for new items.
@MainActor @Observable
final class FeedRefresher {
    private(set) var isRefreshing = false
    private(set) var checked = 0
    private(set) var total = 0
    /// Channels that could not be checked in the last run.
    private(set) var failed = 0
    private(set) var lastRefresh: Date?

    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let usesSystem: Bool
    private static let lastRefreshKey = "feed.lastRefresh"
    private static let concurrentChecks = 4

    init(app: AppModel, defaults: UserDefaults, usesSystem: Bool) {
        self.app = app; self.defaults = defaults; self.usesSystem = usesSystem
        lastRefresh = defaults.object(forKey: Self.lastRefreshKey) as? Date
    }

    /// Pull to refresh: every channel, and a failure is not held against a channel.
    func refreshAll() async { await refresh(manual: true) }

    /// Only channels whose interval has passed. Called when the app opens and in the background.
    func refreshDue() async {
        guard app.settings.refreshInterval.seconds != nil else { return }
        await refresh(manual: false)
    }

    /// One channel, right after subscribing to it.
    func refresh(_ channel: ChannelRef) async { _ = await check(channel, manual: true) }

    private func refresh(manual: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let due = ((try? await app.store.dueChannels(at: manual ? .distantFuture : .now)) ?? []).filter { app.canUse($0.channel.ref.source, host: $0.channel.ref.host) }
        (checked, total, failed) = (0, due.count, 0)
        var fresh: [MediaItem] = []
        // Small batches: the system may end a background run at any moment, and what is saved stays saved.
        await withTaskGroup(of: [MediaItem]?.self) { group in
            var waiting = due.makeIterator()
            func addNext() {
                guard !Task.isCancelled, let next = waiting.next() else { return }
                group.addTask { [self] in
                    guard let new = await check(next.channel.ref, manual: manual) else { return nil }
                    return next.notify ? new : []
                }
            }
            for _ in 0..<Self.concurrentChecks { addNext() }
            for await result in group {
                checked += 1
                if let result { fresh += result } else { failed += 1 }
                addNext()
            }
        }
        guard !Task.isCancelled else { return }
        lastRefresh = .now
        defaults.set(Date.now, forKey: Self.lastRefreshKey)
        if !manual { await announce(fresh) }
    }

    /// Returns what is new, or nil when the check failed.
    private func check(_ channel: ChannelRef, manual: Bool) async -> [MediaItem]? {
        guard let source = app.registry[channel.source] else { return nil }
        let interval = app.settings.refreshInterval.seconds ?? 3600
        do {
            let items = try await source.latest(channel)
            return try await app.store.saveFeed(items, for: channel, nextCheckIn: interval)
        } catch is CancellationError {
            return nil
        } catch {
            if !manual {
                let wait: Double? = if case SourceError.rateLimited(let after) = error { after } else { nil }
                // Being offline says nothing about the channel.
                if (error as? SourceError) != .offline { try? await app.store.recordFeedFailure(for: channel, retryAfter: wait, nextCheckIn: interval) }
            }
            return nil
        }
    }

    // MARK: Notifications

    /// Asks for permission. Returns false when the user said no, now or earlier.
    func requestPermission() async -> Bool {
        guard usesSystem else { return true }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    private func announce(_ items: [MediaItem]) async {
        guard usesSystem, app.settings.notifyNewItems else { return }
        // Blocks and keyword rules are not part of the library's own checks.
        let items = app.filter.apply(items, in: .feed)
        for request in Self.requests(for: items) { try? await UNUserNotificationCenter.current().add(request) }
    }

    /// One notification per item, or a single summary when there are many.
    nonisolated static func requests(for items: [MediaItem]) -> [UNNotificationRequest] {
        func request(_ id: String, _ title: String, _ body: String, _ media: String?) -> UNNotificationRequest {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.threadIdentifier = "feed"
            if let media { content.userInfo = ["media": media] }
            return UNNotificationRequest(identifier: id, content: content, trigger: nil)
        }
        if items.count > 5 {
            let names = Set(items.compactMap(\.channel?.name)).sorted()
            return [request("feed-summary", "\(items.count) new items", "From \(names.formatted(.list(type: .and)))", nil)]
        }
        return items.map { request($0.id, $0.channel?.name ?? "New in your feed", $0.title, $0.ref.key) }
    }

    // MARK: Background

    /// Asks the system for the next background run. The system decides when, and whether, it happens.
    func scheduleBackgroundRun() {
        guard usesSystem else { return }
        guard let interval = app.settings.refreshInterval.seconds else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Config.refreshTaskID)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Config.refreshTaskID)
        request.earliestBeginDate = .now.addingTimeInterval(interval)
        // Fails in the simulator and when the user turned Background App Refresh off; the feed then refreshes when the app opens.
        try? BGTaskScheduler.shared.submit(request)
    }
}
