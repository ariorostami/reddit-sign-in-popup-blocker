import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore
import Testing
@testable import Skerry

@MainActor
struct PlayerModelTests {
    private func playing(_ items: [MediaItem], settings: AppSettings = AppSettings(), streams: [StreamOption]? = nil) async throws -> TestApp {
        let test = try TestApp(details: items.map { detail($0, streams: streams) }, settings: settings)
        test.app.open(items[0], in: items)
        let engine = items[0].ref.source == .youtube ? test.youTube : test.native
        #expect(await eventually { !engine.requests.isEmpty })
        engine.onEvent?(.playing)
        return test
    }

    @Test func playsAndRecordsHistory() async throws {
        let test = try await playing([video("1")])
        #expect(test.player.isPlaying)
        #expect(test.player.tier == .native)
        #expect(test.player.presentation == .full)
        for _ in 0..<100 where try await test.app.store.history().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(try await test.app.store.history().map(\.item.ref.id) == ["1"])
    }

    @Test func pausedHistoryKeepsNothing() async throws {
        var settings = AppSettings()
        settings.historyPaused = true
        let test = try await playing([video("1")], settings: settings)
        test.native.onEvent?(.time(50, duration: 100))
        test.player.pause()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await test.app.store.history().isEmpty)
        #expect(try await test.app.store.position(for: video("1").ref) == nil)
    }

    @Test func resumesWhereItStopped() async throws {
        let item = video("1")
        let test = try await playing([item, video("2")])
        test.native.onEvent?(.time(50, duration: 100))
        test.player.pause()
        for _ in 0..<100 where try await test.app.store.position(for: item.ref) == nil { try await Task.sleep(for: .milliseconds(10)) }
        test.player.next()
        #expect(await eventually { test.native.requests.count == 2 })
        test.native.onEvent?(.playing)
        test.player.previous()
        #expect(await eventually { test.native.requests.count == 3 })
        #expect(abs((test.native.requests.last?.startAt ?? 0) - 50) <= 5)
    }

    @Test func goesOnToTheNextItem() async throws {
        let test = try await playing([video("1"), video("2")])
        test.native.onEvent?(.ended)
        #expect(await eventually { test.native.requests.count == 2 })
        #expect(test.player.item?.ref.id == "2")
        test.native.onEvent?(.playing)
        test.native.onEvent?(.ended)
        #expect(test.player.hasEnded)
    }

    @Test func staysWhenAutoplayIsOff() async throws {
        var settings = AppSettings()
        settings.autoplayNext = false
        let test = try await playing([video("1"), video("2")], settings: settings)
        test.native.onEvent?(.ended)
        #expect(test.player.hasEnded)
        #expect(test.player.item?.ref.id == "1")
    }

    @Test func skipsTheUsersOwnSegment() async throws {
        var settings = AppSettings()
        settings.skipModes[.custom] = .automatic
        let item = video("1")
        let test = try await playing([item], settings: settings)
        try await test.app.store.save(UserSegment(media: item.ref, start: 20, end: 30, label: ""))
        await test.player.reloadSegments()
        test.native.onEvent?(.time(19.5, duration: 100))
        test.native.onEvent?(.time(20.2, duration: 100))
        #expect(test.native.seeks.last == 30)
        #expect(test.player.timeSaved > 9)
    }

    @Test func youTubePausesWhenMinimised() async throws {
        var settings = AppSettings()
        settings.youTubeTermsAccepted = true
        let test = try await playing([video("abcdefghijk", source: .youtube)], settings: settings)
        #expect(test.player.tier == .youTube)
        #expect(test.native.requests.isEmpty)
        test.player.minimize()
        #expect(test.player.presentation == .mini)
        #expect(!test.player.isPlaying)
        #expect(test.player.continuesInFullPlayer)
        #expect(test.youTube.calls.contains("pause"))
    }

    /// Nothing may cover YouTube's player while it plays, so it waits for the sheet to close.
    @Test func youTubeWaitsUnderASheet() async throws {
        var settings = AppSettings()
        settings.youTubeTermsAccepted = true
        let test = try await playing([video("abcdefghijk", source: .youtube)], settings: settings)
        test.youTube.onEvent?(.playing)
        test.player.sheetCovers(true)
        #expect(!test.player.isPlaying)
        test.player.sheetCovers(false)
        #expect(test.player.isPlaying)
        test.player.pause()
        test.player.sheetCovers(true)
        test.player.sheetCovers(false)
        #expect(!test.player.isPlaying, "What the user paused stays paused")
    }

    @Test func triesAnotherFileBeforeGivingUp() async throws {
        let streams = ["a", "b"].enumerated().map { StreamOption(url: URL(string: "https://example.com/\($1).mp4")!, label: $1, height: 720 - $0 * 240) }
        let test = try await playing([video("1")], streams: streams)
        let problem = PlaybackFailure(text: ErrorText(SourceError.badData("x")))
        test.native.onEvent?(.failed(problem))
        #expect(await eventually { test.native.requests.count == 2 })
        #expect(test.player.failure == nil)
        test.native.onEvent?(.failed(problem))
        #expect(test.player.failure == problem)
    }

    @Test func seekingHoldsTheClock() async throws {
        let test = try await playing([video("1")])
        test.native.onEvent?(.time(10, duration: 100))
        test.player.seek(to: 60)
        test.native.onEvent?(.time(10.5, duration: 100))
        #expect(test.player.position == 60)
        test.native.onEvent?(.time(60.2, duration: 100))
        #expect(test.player.position == 60.2)
    }

    @Test func picksQuality() {
        func stream(_ height: Int?, audio: Bool = false) -> StreamOption {
            StreamOption(url: URL(string: "https://example.com/\(height ?? 0)\(audio)")!, label: "", height: height, isAudioOnly: audio)
        }
        let all = [stream(1080), stream(720), stream(360), stream(nil, audio: true)]
        #expect(PlayerModel.choose(from: all, maxHeight: nil, audioOnly: false)?.height == 1080)
        #expect(PlayerModel.choose(from: all, maxHeight: 800, audioOnly: false)?.height == 720)
        #expect(PlayerModel.choose(from: all, maxHeight: 100, audioOnly: false)?.height == 360)
        #expect(PlayerModel.choose(from: all, maxHeight: nil, audioOnly: true)?.isAudioOnly == true)
    }
}
