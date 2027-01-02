import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct URLListTests {
    @Test func findsLinksInText() throws {
        let text = "\u{FEFF}# my list\r\nhttps://youtu.be/Ab3_xY-90zQ\r\n- [Talk](https://media.ccc.de/v/demo2026-7-open_harbours), and\n"
            + "www.youtube.com/@tidepool\nhttps://example.org/a_(b)\nhttps://youtu.be/Ab3_xY-90zQ\nmail@www.example\nftp://x.example/a <https://example.org/q?a=1&b=2>."
        #expect(try URLList.parse(Data(text.utf8)).map(\.absoluteString) == [
            "https://youtu.be/Ab3_xY-90zQ", "https://media.ccc.de/v/demo2026-7-open_harbours", "https://www.youtube.com/@tidepool",
            "https://example.org/a_(b)", "https://example.org/q?a=1&b=2",
        ])
    }

    /// A Markdown link often shows its own address, and lists are often separated by commas.
    @Test func separatesLinksThatTouch() throws {
        #expect(try URLList.parse(text: "[https://youtu.be/Ab3_xY-90zQ](https://youtu.be/Ab3_xY-90zQ)").map(\.absoluteString) == ["https://youtu.be/Ab3_xY-90zQ"])
        #expect(try URLList.parse(text: "[https://example.org/a](https://example.org/b)").map(\.path) == ["/a", "/b"])
        #expect(try URLList.parse(text: "[https://example.org]").map(\.absoluteString) == ["https://example.org"])
        #expect(try URLList.parse(text: "https://example.org/a,https://example.org/b;http://example.org/c").map(\.path) == ["/a", "/b", "/c"])
        #expect(try URLList.parse(text: "https://example.org/a?x[]=1,2").map(\.absoluteString.removingPercentEncoding) == ["https://example.org/a?x[]=1,2"])
    }

    @Test(.timeLimit(.minutes(1))) func longRunOfPunctuationIsQuick() throws {
        let start = ContinuousClock.now
        #expect(try URLList.parse(text: "https://example.org/a" + String(repeating: ")", count: 30_000)).map(\.path) == ["/a"])
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func refusesBinary() {
        #expect(throws: TransferError.self) { try URLList.parse(Data([0xC3, 0x28, 0xFF])) }
    }
}

@Suite struct ImportDetectorTests {
    @Test func detectsEveryFormat() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9)
        let backup = try ZipWriter.archive([ZipFile(name: "newpipe.db", data: db)])
        let takeout = try ZipWriter.archive([ZipFile(name: "Takeout/subs.csv", data: Data(TakeoutTests.csv.utf8))])
        #expect(try ImportDetector.detect(data: backup, fileName: "x.zip") == .newPipeBackup)
        #expect(try ImportDetector.detect(data: takeout, fileName: "x.zip") == .takeoutArchive)
        #expect(try ImportDetector.detect(data: db, fileName: "newpipe.db") == .newPipeDatabase)
        #expect(try ImportDetector.detect(data: Data(NewPipeSubscriptionTests.json.utf8), fileName: "a.json") == .newPipeSubscriptions)
        #expect(try ImportDetector.detect(data: Data(OPMLTests.opml.utf8), fileName: "a.xml") == .opml)
        #expect(try ImportDetector.detect(data: Data(TakeoutTests.csv.utf8), fileName: "a.txt") == .takeoutCSV)
        #expect(try ImportDetector.detect(data: Data("https://youtu.be/Ab3_xY-90zQ".utf8), fileName: "a.csv") == .urlList)
    }

    /// Older podcast apps write Latin-1 and say so in the XML declaration.
    @Test func acceptsOPMLInOtherEncodings() throws {
        let opml = "<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?>\n<opml version=\"1.0\"><body><outline text=\"Kl\u{e4}nge\" xmlUrl=\"https://feeds.example.org/k\"/></body></opml>"
        let data = try #require(opml.data(using: .isoLatin1))
        #expect(try ImportDetector.detect(data: data, fileName: "a.opml") == .opml)
        #expect(try importLibrary(data: data, fileName: "a.opml").subscriptions.map(\.name) == ["Kl\u{e4}nge"])
        let wide = try #require(opml.replacingOccurrences(of: "ISO-8859-1", with: "UTF-16").data(using: .utf16))
        #expect(try importLibrary(data: wide, fileName: "a.opml").subscriptions.map(\.name) == ["Kl\u{e4}nge"])
    }

    @Test func acceptsListStartingWithABracketedLink() throws {
        #expect(try importLibrary(data: Data("\n<https://youtu.be/Ab3_xY-90zQ>\n".utf8), fileName: "a.txt").links.map(\.absoluteString) == ["https://youtu.be/Ab3_xY-90zQ"])
    }

    @Test func explainsWhatItCannotRead() throws {
        #expect(throws: TransferError.empty) { try ImportDetector.detect(data: Data(), fileName: "a.json") }
        #expect(throws: TransferError.empty) { try ImportDetector.detect(data: Data(" \n".utf8), fileName: "a.txt") }
        #expect(throws: TransferError.unrecognized) { try ImportDetector.detect(data: Data("{\"a\":[]}".utf8), fileName: "a.json") }
        #expect(throws: TransferError.unrecognized) { try ImportDetector.detect(data: Data("<html></html>".utf8), fileName: "a.html") }
        #expect(throws: TransferError.unrecognized) { try ImportDetector.detect(data: Data([0xFF, 0xD8, 0xFF, 0xE0]), fileName: "a.jpg") }
        #expect(throws: TransferError.unrecognized) { try ImportDetector.detect(data: Data("dear diary".utf8), fileName: "a.txt") }
        #expect(throws: TransferError.notABackup) { try ImportDetector.detect(data: try ZipWriter.archive([ZipFile(name: "a.png", data: Data())]), fileName: "a.zip") }
        #expect(throws: TransferError.self) { try ImportDetector.detect(data: Data("{\"subscriptions\":[".utf8), fileName: "a.json") }
    }

    @Test func importsThroughTheSingleEntryPoint() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9 + NewPipeBackupTests.rows)
        #expect(try importLibrary(data: try ZipWriter.archive([ZipFile(name: "newpipe.db", data: db)]), fileName: "NewPipe.zip").history.count == 2)
        #expect(try importLibrary(data: db, fileName: "newpipe.db").history.count == 2)
        #expect(try importLibrary(data: Data(OPMLTests.opml.utf8), fileName: "a.opml").subscriptions.count == 4)
        #expect(try importLibrary(data: Data(TakeoutTests.csv.utf8), fileName: "a.csv").subscriptions.count == 3)
        #expect(try importLibrary(data: Data(NewPipeSubscriptionTests.json.utf8), fileName: "a.json").subscriptions.count == 4)
        #expect(try importLibrary(data: Data("https://youtu.be/Ab3_xY-90zQ".utf8), fileName: "a.txt").links.count == 1)
    }

    @Test func emptyLibraryIsAnErrorButSkippedItemsAreNot() throws {
        #expect(throws: TransferError.nothingToImport) { try importLibrary(data: Data("{\"subscriptions\":[]}".utf8), fileName: "a.json") }
        let onlySkipped = Data("{\"subscriptions\":[{\"service_id\":4,\"url\":\"https://x.example\",\"name\":\"x\"}]}".utf8)
        #expect(try importLibrary(data: onlySkipped, fileName: "a.json").skipped.count == 1)
    }

    @Test func everyErrorHasAMessage() {
        let errors: [TransferError] = [.empty, .unrecognized, .tooLarge(limitBytes: 50_000_000), .damagedArchive("x"), .encryptedArchive, .unsupportedArchive("x"),
                                       .damagedDatabase("x"), .notABackup, .damagedFile("x"), .nothingToImport, .storage("x")]
        for error in errors { #expect(error.errorDescription?.hasSuffix(".") == true) }
        #expect(TransferError.tooLarge(limitBytes: 50_000_000).errorDescription?.contains("50 MB") == true)
    }

    @Test func removesDisallowedSourcesAndCountsThem() throws {
        let db = try TestDatabase.make(TestDatabase.newPipe9 + NewPipeBackupTests.rows + "INSERT INTO playlists VALUES (1,'Later',0,-1,-1),(2,'Cameras',1,12,-1);")
        let library = try NewPipeBackup.importDatabase(db)
            .keeping(otherwise: "From a PeerTube site Skerry doesn't include") { source, host in source != .peertube || host == "allowed.example" }
        #expect(library.subscriptions.map(\.ref) == [NewPipeBackupTests.tide])
        #expect(library.groups.map(\.members) == [[NewPipeBackupTests.tide], [NewPipeBackupTests.tide]])
        #expect(library.history.map(\.item.ref.source) == [.youtube])
        #expect(library.positions.count == 1)
        #expect(library.playlists.map(\.items.count) == [2, 1])
        // One channel and one video, however many lists they were in.
        #expect(library.skipped.contains(Skipped(reason: "From a PeerTube site Skerry doesn't include", count: 2)))
    }
}
