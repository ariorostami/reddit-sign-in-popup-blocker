import Foundation
import Testing
import SkerryModel
@testable import SkerryStore

@Suite struct DownloadTests {
    @Test func lifecycle() async throws {
        let store = try await makeStore()
        let d = try await store.addDownload(video("1", "Ferry timetable"), option: openOption, fileName: "1-720p.mp4", at: day(1))
        #expect(d.state == .queued && d.byteSize == 5_000 && d.receivedBytes == 0 && d.option.permission == .openLicense("CC BY 4.0"))
        #expect(try await store.download(d.id) == d)
        try await store.setDownloadState(.downloading, for: d.id)
        try await store.setDownloadProgress(received: 100, byteSize: nil, for: d.id)
        #expect(try await store.download(d.id)?.byteSize == 5_000)
        try await store.setDownloadProgress(received: 200, byteSize: 6_000, for: d.id)
        try await store.setDownloadState(.failed("Connection lost"), for: d.id)
        let failed = try #require(try await store.download(d.id))
        #expect(failed.state == .failed("Connection lost") && failed.receivedBytes == 200 && failed.byteSize == 6_000)
        #expect(try await store.removeDownload(d.id)?.fileName == "1-720p.mp4")
        #expect(try await store.removeDownload(d.id) == nil)
        await #expect(throws: LibraryError.notFound) { try await store.setDownloadState(.paused, for: d.id) }
    }

    @Test func queriesByStateSearchAndItem() async throws {
        let store = try await makeStore()
        let a = try await store.addDownload(video("1", "Ferry timetable"), option: openOption, fileName: "a.mp4", at: day(1))
        let b = try await store.addDownload(video("2", "Lock keeper"), option: openOption, fileName: "b.mp4", at: day(2))
        try await store.setDownloadState(.finished, for: b.id)
        #expect(try await store.downloads().map(\.id) == [b.id, a.id])
        #expect(try await store.downloads(in: [.queued, .downloading]).map(\.id) == [a.id])
        #expect(try await store.downloads(in: []).isEmpty)
        #expect(try await store.downloads(search: "lock").map(\.id) == [b.id])
        #expect(try await store.downloads(for: video("1").ref).map(\.id) == [a.id])
    }

    @Test func youtubeIsNeverDownloadable() async throws {
        let store = try await makeStore()
        await #expect(throws: LibraryError.downloadNotPermitted) {
            try await store.addDownload(video("abc", in: orbit), option: openOption, fileName: "x.mp4")
        }
    }

    @Test func sensitiveItemsAreRefusedButAnOldFileStaysRemovable() async throws {
        let store = try await makeStore()
        await #expect(throws: LibraryError.downloadNotPermitted) {
            try await store.addDownload(video("1", sensitive: true), option: openOption, fileName: "1.mp4")
        }
        let d = try await store.addDownload(video("2"), option: openOption, fileName: "2.mp4")
        try await store.save([video("2", sensitive: true)])
        await #expect(throws: LibraryError.downloadNotPermitted) {
            try await store.addDownload(video("2"), option: openOption, fileName: "2b.mp4")
        }
        #expect(try await store.downloads().map(\.id) == [d.id])
    }

    @Test(arguments: ["", "/etc/passwd", "../x.mp4", "a/../../x.mp4", ".", "a//b"])
    func fileNameMustStayInsideTheFolder(name: String) async throws {
        let store = try await makeStore()
        await #expect(throws: LibraryError.self) { try await store.addDownload(video("1"), option: openOption, fileName: name) }
    }
}

@Suite struct FilterStorageTests {
    @Test func blockedChannels() async throws {
        let store = try await makeStore()
        try await store.block(tidepool, at: day(1))
        try await store.block(tidepool, at: day(2))
        try await store.block(orbit, at: day(3))
        #expect(try await store.blockedChannels() == [BlockedChannel(channel: orbit, blockedAt: day(3)), BlockedChannel(channel: tidepool, blockedAt: day(1))])
        try await store.unblock(tidepool.ref)
        #expect(try await store.blockedChannels().count == 1)
    }

    @Test func blockedAuthors() async throws {
        let store = try await makeStore()
        try await store.block(BlockedAuthor(source: .peertube, authorID: "gull@tidepool.example", name: "Gull", blockedAt: day(1)))
        try await store.block(BlockedAuthor(source: .ccc, authorID: "gull@tidepool.example", name: "Gull", blockedAt: day(2)))
        #expect(try await store.blockedAuthors().count == 2)
        try await store.unblockAuthor("gull@tidepool.example", source: .ccc)
        #expect(try await store.blockedAuthors().map(\.source) == [.peertube])
    }

    @Test func rules() async throws {
        let store = try await makeStore()
        var rule = StoredFilterRule(pattern: "^unbox", isRegex: true, field: .title, scopes: [.feed, .search])
        let second = StoredFilterRule(pattern: "first!", isRegex: false, field: .comment, scopes: [.comments])
        try await store.save(rule)
        try await store.save(second)
        #expect(try await store.filterRules() == [rule, second])
        rule.pattern = "unboxing"; rule.isEnabled = false
        try await store.save(rule)
        #expect(try await store.filterRules() == [rule, second])
        try await store.deleteFilterRule(rule.id)
        #expect(try await store.filterRules() == [second])
    }

    @Test func userSegments() async throws {
        let store = try await makeStore()
        let ref = video("1").ref
        var s = UserSegment(media: ref, start: 30, end: 45, label: "Jingle")
        let early = UserSegment(media: ref, start: 0, end: 5, label: "")
        try await store.save(s)
        try await store.save(early)
        #expect(try await store.segments(for: ref) == [early, s])
        s.end = 50
        try await store.save(s)
        #expect(try await store.segments(for: ref).last?.end == 50)
        try await store.deleteSegment(early.id)
        #expect(try await store.segments(for: ref) == [s])
        #expect(try await store.segments(for: video("2").ref).isEmpty)
        await #expect(throws: LibraryError.self) { try await store.save(UserSegment(media: ref, start: 9, end: 9, label: "")) }
    }

    @Test func queue() async throws {
        let store = try await makeStore()
        #expect(try await store.loadQueue() == SavedQueue(items: [], currentIndex: nil))
        let q = SavedQueue(items: [video("1"), video("2"), video("1")], currentIndex: 2)
        try await store.saveQueue(q)
        #expect(try await store.loadQueue() == q)
        try await store.saveQueue(SavedQueue(items: [video("2")], currentIndex: 7))
        #expect(try await store.loadQueue() == SavedQueue(items: [video("2")], currentIndex: nil), "an index outside the queue means nothing is current")
        try await store.clearHistory()
        #expect(try await store.loadQueue().items.count == 1, "clean-up spares queued items")
    }
}
