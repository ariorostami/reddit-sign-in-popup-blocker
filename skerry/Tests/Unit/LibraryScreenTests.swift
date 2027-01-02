import Foundation
import SkerryModel
import SkerryStore
import Testing
@testable import Skerry

/// The parts of the library's screens that are arithmetic.
@MainActor
struct LibraryScreenTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }
    /// A Tuesday, 22:13 UTC.
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    /// Entries 2 and 5 are hidden by a filter while the user drags the others.
    @Test func movingKeepsHiddenEntriesInPlace() {
        #expect(order([1, 2, 3, 4, 5], shown: [4, 1, 3], moved: [4]) == [4, 1, 2, 3, 5])
        #expect(order([1, 2, 3, 4, 5], shown: [3, 4, 1], moved: [1]) == [2, 3, 4, 5, 1])
        #expect(order([1, 2, 3, 4, 5], shown: [3, 4, 1], moved: [3, 4]) == [3, 4, 1, 2, 5])
    }

    private func order(_ full: [Int64], shown: [Int64], moved: [Int64]) -> [Int64] {
        var order = full
        for move in PlaylistView.moves(of: moved, in: shown, full: full) {
            order.removeAll { $0 == move.entry }
            order.insert(move.entry, at: move.place)
        }
        return order
    }

    @Test func historyIsSplitByDay() {
        let hours = [1.0, 20, 23, 50]
        let entries = hours.map { HistoryEntry(item: video("\($0)"), lastPlayed: now.addingTimeInterval(-$0 * 3600), playCount: 1) }
        #expect(HistoryDay.days(entries, byDay: true, calendar: calendar).map(\.entries.count) == [2, 1, 1])
        #expect(HistoryDay.days(entries, byDay: false).map(\.entries.count) == [4])
        #expect(HistoryDay.days([], byDay: false).isEmpty)
    }

    @Test func rangesCoverWholeDays() throws {
        let midnight = calendar.startOfDay(for: now), day = 86_400.0
        let any = HistoryRange.any.span(from: now, to: now, now: now, calendar: calendar)
        #expect(any.from == nil && any.to == nil)
        #expect(HistoryRange.week.span(from: now, to: now, now: now, calendar: calendar).from == midnight - 6 * day)
        let custom = HistoryRange.custom.span(from: now - 2 * day, to: now, now: now, calendar: calendar)
        #expect(custom.from == midnight - 2 * day && custom.to == midnight + day)
    }

    @Test func sharedFilesGetSafeNames() {
        #expect(NamedCopies.fileName(title: "A/B: the sea", type: "mp4").hasSuffix(".mp4"))
        #expect(!NamedCopies.fileName(title: "A/B: the sea", type: "mp4").contains("/"))
        #expect(!NamedCopies.fileName(title: "", type: "mp3").hasPrefix("."))
    }
}
