import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct TakeoutTests {
    static let csv = "\u{FEFF}Kanaal-ID,Kanaal-URL,Kanaaltitel\r\n"
        + "UCtidepool0123456789_-AB,http://www.youtube.com/channel/UCtidepool0123456789_-AB,\"Tides, Pools & \"\"Rocks\"\"\"\r\n"
        + "\r\n"
        + "UCgranite0123456789_-ABC,http://www.youtube.com/channel/UCgranite0123456789_-ABC,\"Two\r\nlines\"\r\n"
        + "UCtidepool0123456789_-AB,http://www.youtube.com/channel/UCtidepool0123456789_-AB,Again\r\n"
        + "UClantern0123456789_-ABC,http://www.youtube.com/channel/UClantern0123456789_-ABC,\r\n"
        + "garbage,row\r\n"

    @Test func parsesPositionally() throws {
        let library = try Takeout.importCSV(Data(Self.csv.utf8))
        #expect(library.subscriptions == [
            ChannelSummary(ref: ChannelRef(.youtube, id: "UCtidepool0123456789_-AB"), name: "Tides, Pools & \"Rocks\""),
            ChannelSummary(ref: ChannelRef(.youtube, id: "UCgranite0123456789_-ABC"), name: "Two\r\nlines"),
            ChannelSummary(ref: ChannelRef(.youtube, id: "UClantern0123456789_-ABC"), name: "UClantern0123456789_-ABC"),
        ])
        #expect(library.skipped == [Skipped(reason: "Rows without a YouTube channel ID", count: 1)])
    }

    @Test func worksWithoutHeaderOrFinalNewline() throws {
        let library = try Takeout.importCSV(Data("UCtidepool0123456789_-AB,http://x,Tide".utf8))
        #expect(library.subscriptions.map(\.name) == ["Tide"])
        #expect(library.skipped.isEmpty)
    }

    @Test func utf16() throws {
        let data = try #require(Self.csv.data(using: .utf16))
        #expect(try Takeout.importCSV(data).subscriptions.count == 3)
    }

    @Test func archiveWithLocalizedNamesAndOtherFiles() throws {
        let zip = try ZipWriter.archive([
            ZipFile(name: "Takeout/YouTube/kanalen/kanaal.csv", data: Data("Channel ID,Title,Visibility\nUCmyownch0123456789_-ABC,Me,Public\n".utf8)),
            ZipFile(name: "Takeout/YouTube/afspeellijsten/x-videos.csv", data: Data("Video-ID,Tijd\nAb3_xY-90zQ,2026-01-01\n".utf8)),
            ZipFile(name: "Takeout/YouTube/abonnementen/abonnementen.csv", data: Data(Self.csv.utf8)),
            ZipFile(name: "Takeout/YouTube/video.mp4", data: Data([1, 2, 3])),
        ])
        let library = try Takeout.importArchive(zip)
        #expect(library.subscriptions.map(\.ref.id) == ["UCtidepool0123456789_-AB", "UCgranite0123456789_-ABC", "UClantern0123456789_-ABC"])
        #expect(library.skipped.map(\.count) == [1])
    }

    @Test func archiveWithoutSubscriptions() throws {
        let zip = try ZipWriter.archive([ZipFile(name: "a.csv", data: Data("x,y\n".utf8))])
        #expect(throws: TransferError.notABackup) { try Takeout.importArchive(zip) }
    }
}
