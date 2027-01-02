import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore
import Testing
@testable import Skerry

@MainActor
struct AppModelTests {
    private let channel = ChannelSummary(ref: ChannelRef(.peertube, host: "good.example", id: "anna"), name: "Anna")

    @Test func settingsAreKept() throws {
        let test = try TestApp()
        test.app.settings.gridColumns = 3
        test.app.saveSettings()
        let data = try #require(test.defaults.data(forKey: "settings"))
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).gridColumns == 3)
    }

    @Test func onlyReviewedServersAreUsed() throws {
        let test = try TestApp()
        #expect(test.app.peerTubeHosts == ["good.example"])
        #expect(test.app.canUse(.peertube, host: "good.example"))
        #expect(!test.app.canUse(.peertube, host: "other.example"))
        test.app.settings.enabledPeerTubeHosts = ["other.example"]
        #expect(test.app.peerTubeHosts.isEmpty)
    }

    @Test func blockingHidesAndUndoShows() async throws {
        let test = try TestApp(), app = test.app
        let items = [video("1", source: .peertube, host: "good.example", channel: channel), video("2")]
        app.block(channel)
        #expect(await eventually { app.blockedChannels.count == 1 })
        #expect(await app.visible(items, in: .trending).map(\.ref.id) == ["2"])
        #expect(await eventually { app.toast?.action != nil })
        app.toast?.action?()
        #expect(await eventually { app.blockedChannels.isEmpty })
        #expect(await app.visible(items, in: .trending).count == 2)
    }

    @Test func unfollowingCanBeUndone() async throws {
        let test = try TestApp(), app = test.app
        try await app.store.subscribe(to: channel)
        try await app.store.setTrim(start: 7, end: 0, for: channel.ref)
        #expect(await eventually { app.isSubscribed(to: channel.ref) })
        app.unsubscribe(from: channel)
        #expect(await eventually { !app.isSubscribed(to: channel.ref) && app.toast?.action != nil })
        app.toast?.action?()
        #expect(await eventually { app.isSubscribed(to: channel.ref) })
        // The trim comes back a moment after the subscription.
        for _ in 0..<100 where try await app.store.subscription(for: channel.ref)?.trimStart != 7 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(try await app.store.subscription(for: channel.ref)?.trimStart == 7)
    }

    @Test func aLinkThatFailsOffersToTryAgainWhereThatHelps() throws {
        let test = try TestApp(), app = test.app
        var tries = 0
        app.show(SourceError.offline) { tries += 1 }
        #expect(app.toast?.actionTitle == "Try again")
        app.toast?.action?()
        #expect(tries == 1)
        // What was removed stays removed.
        app.show(SourceError.notFound) { tries += 1 }
        #expect(app.toast != nil && app.toast?.action == nil)
        app.show(SourceError.offline)
        #expect(app.toast?.action == nil)
    }

    @Test func watchedStateIsSharedWithLists() async throws {
        let test = try TestApp(), app = test.app, item = video("1")
        app.setWatched(true, [item])
        #expect(await eventually { app.isWatched(item.ref) })
        app.settings.hide.watched = [.trending]
        #expect(await app.visible([item], in: .trending).isEmpty)
    }

    @Test func youTubeWaitsForItsTerms() throws {
        let test = try TestApp(), item = video("abcdefghijk", source: .youtube)
        #expect(!test.app.canUse(.youtube, host: ""))
        test.app.open(item)
        guard case .youTubeTerms(let accept) = test.app.sheet else { Issue.record("no terms"); return }
        #expect(test.player.presentation == .hidden)
        test.app.settings.youTubeTermsAccepted = true
        accept()
        #expect(test.player.presentation == .full)
    }

    @Test func theKeyStaysOutOfSettings() throws {
        let test = try TestApp()
        #expect(test.app.setAPIKey("  secret-key "))
        #expect(test.app.hasAPIKey)
        test.app.saveSettings()
        let saved = test.defaults.data(forKey: "settings").map { String(decoding: $0, as: UTF8.self) }
        #expect(saved?.contains("secret-key") == false)
        #expect(test.app.setAPIKey(""))
        #expect(!test.app.hasAPIKey)
    }

    @Test func sharedLinksCanStartAtATime() throws {
        let app = try TestApp().app
        #expect(app.shareURL(for: video("a", source: .youtube), at: 65)?.absoluteString == "https://example.com/watch?v=a&t=65s")
        #expect(app.shareURL(for: video("a"), at: 65)?.fragment() == "t=65")
        #expect(app.shareURL(for: video("a", source: .local)) == nil)
    }

    @Test func errorsHaveWords() {
        #expect(ErrorText(SourceError.needsAPIKey).fix == .apiKey)
        #expect(ErrorText(SourceError.offline).fix == .retry)
        #expect(!ErrorText(CocoaError(.fileNoSuchFile)).message.isEmpty)
    }

    @Test func pagesSkipEmptyOnesAndRepeats() async {
        let pages: [Int: (items: [MediaItem], next: Int?)] = [0: ([video("1")], 1), 1: ([], 2), 2: ([video("1"), video("2")], nil)]
        let loader = PagedLoader<MediaItem, Int> { pages[$0 ?? 0] ?? ([], nil) }
        await loader.load()
        #expect(loader.items.map(\.ref.id) == ["1"])
        await loader.loadMore()
        #expect(loader.items.map(\.ref.id) == ["1", "2"])
        #expect(!loader.hasMore)
    }

    /// A list that can't be refreshed stays, and says so.
    @Test func aFailedRefreshKeepsTheList() async {
        @MainActor final class Connection { var isOn = true }
        let connection = Connection()
        let loader = PagedLoader<MediaItem, Int> { _ in
            guard connection.isOn else { throw SourceError.offline }
            return ([video("1")], nil)
        }
        await loader.load()
        #expect(loader.isUpToDate)
        connection.isOn = false
        await loader.load()
        #expect(loader.items.map(\.ref.id) == ["1"])
        #expect(loader.refreshError != nil && !loader.isUpToDate)
        connection.isOn = true
        await loader.load()
        #expect(loader.refreshError == nil && loader.isUpToDate)
    }
}
