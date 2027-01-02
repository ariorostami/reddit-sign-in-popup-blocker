import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

private let searchPath = "archive.org/advancedsearch.php"

private func doc(_ id: String, _ title: String, extra: String = "") -> String {
    #"{"identifier":"\#(id)","title":"\#(title)","mediatype":"movies","downloads":"120","publicdate":"2026-05-01T10:00:00Z","date":"1935-01-01T00:00:00Z","runtime":"11:03","creator":["Gull Pictures","Other"],"collection":["newsreels","movies"],"description":["<p>Old film</p>"]\#(extra)}"#
}

private func results(_ total: Int, _ docs: String...) -> String { #"{"response":{"numFound":\#(total),"start":0,"docs":[\#(docs.joined(separator: ","))]}}"# }

private func source(_ s: FakeServer) -> ArchiveSource { ArchiveSource(http: s, now: { Date(timeIntervalSince1970: 1_800_000_000) }) }

private let film = #"""
{"metadata":{"identifier":"gull_1935","mediatype":"movies","title":"Gull Rock","creator":"Gull Pictures","publicdate":"2010-02-03 10:11:12","date":"1935","runtime":"11:03",
 "collection":"newsreels","subject":"Sea;Birds; Rock","description":["<b>One</b>","Two"],"licenseurl":"http://creativecommons.org/licenses/by-sa/3.0/"},
 "files":[{"name":"gull.mpeg","source":"original","format":"MPEG2","size":"900","length":"663.1","height":"480"},
 {"name":"gull 1#.mp4","source":"derivative","format":"h.264","original":"gull.mpeg","size":"68512128","length":"663.03","height":"480"},
 {"name":"gull_512kb.mp4","source":"derivative","format":"512Kb MPEG4","original":"gull.mpeg","size":"100","length":"11:03","height":"240"},
 {"name":"gull.ogv","source":"derivative","format":"Ogg Video","original":"gull.mpeg"},
 {"name":"gull.mp3","source":"derivative","format":"VBR MP3","original":"gull.mpeg","size":"50","length":"663"},
 {"name":"gull.en.srt","source":"original","format":"SubRip"},
 {"name":"gull.asr.srt","source":"derivative","format":"SubRip","original":"gull.mpeg"},
 {"name":"secret.mp4","source":"original","format":"h.264","private":"true"},
 {"name":"gull_meta.xml","source":"original","format":"Metadata"}]}
"""#

private func album(license: String) -> String {
    #"""
    {"metadata":{"identifier":"reef_lp","mediatype":"audio","title":"Reef","creator":"The Shoals","publicdate":"2020-01-01 00:00:00","collection":["netlabels"]\#(license)},
     "files":[{"name":"disc/10 End.flac","source":"original","format":"Flac","title":"End","track":"10"},
     {"name":"disc/10 End.mp3","source":"derivative","format":"VBR MP3","original":"disc/10 End.flac","length":"01:10","size":"7"},
     {"name":"disc/2 Middle.mp3","source":"original","format":"VBR MP3","title":"Middle","track":"2/10","length":"120.5","size":"8"},
     {"name":"disc/2 Middle_64kb.mp3","source":"derivative","format":"64Kbps MP3","original":"disc/2 Middle.mp3","length":"120.5","size":"4"},
     {"name":"disc/1 Start.mp3","source":"original","format":"VBR MP3","length":"60","size":"6"}]}
    """#
}

@Suite struct ArchiveTests {
    @Test func luceneEscaping() {
        #expect(ArchiveQuery.escape(#"a+b (c) "d" AND NOT x:y\z/w*?"#) == #"a\+b \(c\) \"d\" and not x\:y\\z\/w\*\?"#)
        #expect(ArchiveQuery.escape("ANDES  rock\nor") == "ANDES rock or")
        #expect(ArchiveQuery.phrase(#"The "Best" \ One"#) == #""The \"Best\" \\ One""#)
    }

    @Test func search() async throws {
        let server = FakeServer([searchPath: results(95, doc("gull_1935", "Gull Rock"), doc("x", "Hidden", extra: #","access-restricted-item":"true""#),
            doc("y", "Hidden too", extra: #","subject":["Adult film","vintage"]"#), doc("z", "Also hidden").replacingOccurrences(of: #""newsreels""#, with: #""loggedin""#), "{}")])
        let page = try await source(server).search(SearchQuery(text: "gull: AND (rock)", sort: .mostViewed, age: .week), page: nil)
        #expect(page.items.count == 1 && page.next == "2")
        let m = try #require(page.items.first?.media)
        #expect(m.ref == MediaRef(.archive, id: "gull_1935") && m.title == "Gull Rock" && m.viewCount == 120 && m.duration == 663 && m.kind == .video)
        #expect(m.channel == ChannelSummary(ref: ChannelRef(.archive, id: "creator:Gull Pictures"), name: "Gull Pictures"))
        #expect(m.thumbnailURL?.absoluteString == "https://archive.org/services/img/gull_1935")
        #expect(m.webURL?.absoluteString == "https://archive.org/details/gull_1935")
        #expect(try m.publishedAt == date("2026-05-01T10:00:00Z") && m.summary == "Old film")
        let q = try #require(await server.queries(searchPath).first)
        let lucene = try #require(q["q"])
        #expect(lucene.hasPrefix(#"(gull\: and \(rock\)) AND "#) && lucene.contains("AND mediatype:(movies OR audio OR etree)"))
        #expect(lucene.contains("NOT access-restricted-item:true") && lucene.contains("publicdate:[2027-01-08 TO 2027-01-15]"))
        #expect(q["output"] == "json" && q["page"] == "1" && q["sort[]"] == "downloads desc")
    }

    @Test func lastPageAndBadTokens() async throws {
        let s = source(FakeServer([searchPath: results(31, doc("a", "A"))]))
        #expect(try await s.search(SearchQuery(text: "x"), page: "2").next == nil)
        await #expect(throws: SourceError.self) { _ = try await s.search(SearchQuery(text: "x"), page: "b") }
        await #expect(throws: SourceError.unsupported) { _ = try await s.search(SearchQuery(text: "x", scope: .channels), page: nil) }
        #expect(try await s.search(SearchQuery(text: "  "), page: nil).items.isEmpty)
    }

    @Test func trendingSortsByTheWeek() async throws {
        let server = FakeServer([searchPath: results(1, doc("a", "A"))])
        #expect(try await source(server).trending(page: nil).items.count == 1)
        #expect(await server.queries(searchPath).first?["sort[]"] == "week desc")
    }

    @Test func filmDetail() async throws {
        let server = FakeServer(["archive.org/metadata/gull_1935": film, searchPath: results(2, doc("gull_1935", "Gull Rock"), doc("b", "Other"))])
        let d = try await source(server).detail(MediaRef(.archive, id: "gull_1935"))
        #expect(d.playback.options.map(\.url.absoluteString) == ["https://archive.org/download/gull_1935/gull%201%23.mp4",
            "https://archive.org/download/gull_1935/gull_512kb.mp4", "https://archive.org/download/gull_1935/gull.mp3"])
        #expect(d.playback.options.map(\.label) == ["480p", "240p", "Audio only"])
        #expect(d.playback.options.map(\.isAudioOnly) == [false, false, true])
        #expect(d.item.duration == 663.03 && d.item.kind == .video && d.descriptionText == "One\nTwo" && d.tags == ["Sea", "Birds", "Rock"])
        #expect(d.licenseName == "CC BY-SA 3.0" && d.licenseURL?.absoluteString == "http://creativecommons.org/licenses/by-sa/3.0/")
        #expect(d.downloads.count == 3 && d.downloads[0].byteSize == 68_512_128 && d.downloads[0].fileExtension == "mp4")
        #expect(d.downloads.allSatisfy { $0.permission == .openLicense("CC BY-SA 3.0") })
        #expect(d.captions.map(\.languageCode) == ["en", "und"] && d.captions.map(\.isAutomatic) == [false, true])
        #expect(d.related.map(\.title) == ["Other"])
        #expect(await server.queries(searchPath).first?["q"]?.hasPrefix(#"creator:"Gull Pictures" AND"#) == true)
    }

    @Test func albumTracks() async throws {
        let d = try await source(FakeServer(["archive.org/metadata/reef_lp": album(license: ""), searchPath: results(0)])).detail(MediaRef(.archive, id: "reef_lp"))
        #expect(d.playback.options.map(\.label) == ["1 Start", "Middle", "End"])
        #expect(d.playback.options[2].url.absoluteString == "https://archive.org/download/reef_lp/disc/10%20End.mp3")
        #expect(d.playback.options.allSatisfy(\.isAudioOnly) && d.item.kind == .audio && d.item.duration == 60)
        #expect(d.downloads.isEmpty && d.licenseName == nil)
    }

    @Test func trackNumbersBeatFileNames() {
        let files = [#"{"name":"b.mp3","format":"VBR MP3","title":"First","track":"1"}"#, #"{"name":"a.mp3","format":"VBR MP3","title":"Second","track":"2/2"}"#]
            .compactMap { try? SourceJSON(data: Data($0.utf8)) }
        #expect(ArchiveFiles(files, isAudioItem: true).media.map(\.label) == ["First", "Second"])
    }

    @Test func severalVideosInOneItem() async throws {
        let body = #"""
        {"metadata":{"identifier":"set","mediatype":"movies","title":"Set","collection":"newsreels","licenseurl":"https://creativecommons.org/publicdomain/zero/1.0/"},
         "files":[{"name":"part 10.mp4","format":"h.264","source":"original","height":"480"},{"name":"part 2.avi","format":"Cinepack","source":"original"},
         {"name":"part 2.mp4","format":"h.264","source":"derivative","original":"part 2.avi","height":"480"},{"name":"part 2_512kb.mp4","format":"512Kb MPEG4","source":"derivative","original":"part 2.avi","height":"240"}]}
        """#
        let d = try await source(FakeServer(["archive.org/metadata/set": body, searchPath: results(0)])).detail(MediaRef(.archive, id: "set"))
        #expect(d.playback.options.map(\.label) == ["part 2", "part 10"])
        #expect(d.downloads.map(\.permission) == [.openLicense("CC0 1.0"), .openLicense("CC0 1.0")])
    }

    @Test(arguments: [
        ("https://creativecommons.org/licenses/by/4.0/", "CC BY 4.0"), ("http://creativecommons.org/licenses/publicdomain/", "Public domain"),
        ("http://www.creativecommons.org/licenses/by-nc-nd/3.0/us/", "CC BY-NC-ND 3.0"), ("https://creativecommons.org/publicdomain/mark/1.0/", "Public Domain Mark 1.0"),
        ("https://creativecommons.org/licenses/sampling/1.0/", nil), ("https://creativecommons.org.evil.example/licenses/by/4.0/", nil),
        ("https://example.org/licenses/by/4.0/", nil), ("https://creativecommons.org/", nil), ("https://creativecommons.org/licenses/", nil),
    ] as [(String, String?)]) func openLicences(_ address: String, _ name: String?) throws {
        #expect(OpenLicense.name(try url(address)) == name)
    }

    @Test func refusals() async throws {
        let server = FakeServer([
            "archive.org/metadata/dark": #"{"is_dark":true,"created":1}"#, "archive.org/metadata/none": "{}",
            "archive.org/metadata/locked": #"{"metadata":{"identifier":"locked","mediatype":"movies","title":"L","access-restricted-item":"true"},"files":[]}"#,
            "archive.org/metadata/adult": #"{"metadata":{"identifier":"adult","mediatype":"movies","title":"L","subject":"vintage; porn"},"files":[]}"#,
            "archive.org/metadata/book": #"{"metadata":{"identifier":"book","mediatype":"texts","title":"B"},"files":[]}"#,
        ])
        let s = source(server)
        for id in ["dark", "none"] { await #expect(throws: SourceError.notFound) { _ = try await s.detail(MediaRef(.archive, id: id)) } }
        for id in ["locked", "adult", "book"] { await #expect(throws: SourceError.unsupported) { _ = try await s.detail(MediaRef(.archive, id: id)) } }
    }

    @Test func streamOnlyItemsHaveNoDownloads() async throws {
        let body = album(license: #","licenseurl":"https://creativecommons.org/licenses/by/4.0/""#).replacingOccurrences(of: #"["netlabels"]"#, with: #"["netlabels","stream_only"]"#)
        let d = try await source(FakeServer(["archive.org/metadata/reef_lp": body, searchPath: results(0)])).detail(MediaRef(.archive, id: "reef_lp"))
        #expect(d.downloads.isEmpty && d.playback.options.count == 3)
    }

    @Test func channels() async throws {
        let server = FakeServer(["archive.org/metadata/newsreels": #"{"metadata":{"identifier":"newsreels","mediatype":"collection","title":"Newsreels","description":"<p>Reels</p>"}}"#,
                                 searchPath: results(1, doc("a", "A"))])
        let s = source(server)
        let c = try await s.channel(ChannelRef(.archive, id: "newsreels"))
        #expect(c.summary.name == "Newsreels" && c.descriptionText == "Reels" && c.webURL?.absoluteString == "https://archive.org/details/newsreels")
        #expect(try await s.channel(ChannelRef(.archive, id: "creator:Gull Pictures")).summary.name == "Gull Pictures")
        _ = try await s.latest(ChannelRef(.archive, id: "newsreels"))
        let q = try #require(await server.queries(searchPath).first)
        #expect(q["q"]?.hasPrefix(#"collection:"newsreels" AND"#) == true && q["sort[]"] == "publicdate desc")
    }

    @Test func resolve() async throws {
        let server = FakeServer(["archive.org/metadata/gull_1935": film,
            "archive.org/metadata/newsreels": #"{"metadata":{"identifier":"newsreels","mediatype":"collection","title":"Newsreels"}}"#,
            "archive.org/metadata/book": #"{"metadata":{"identifier":"book","mediatype":"texts","title":"B"}}"#])
        let s = source(server), ref = MediaRef(.archive, id: "gull_1935")
        #expect(try await s.resolve(url("https://archive.org/details/gull_1935?start=61")) == .media(ref, startAt: 61))
        #expect(try await s.resolve(url("https://www.archive.org/details/gull_1935/gull.mp4")) == .media(ref, startAt: nil))
        #expect(try await s.resolve(url("https://archive.org/details/newsreels")) == .channel(ChannelRef(.archive, id: "newsreels")))
        #expect(try await s.resolve(url("https://archive.org/details/book")) == nil)
        #expect(try await s.resolve(url("https://archive.org/details/@someone")) == nil)
        #expect(try await s.resolve(url("https://archive.org/about/")) == nil)
        #expect(try await s.resolve(url("https://example.org/details/gull_1935")) == nil)
    }
}
