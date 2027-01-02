import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct YTExtrasTests {
    let userID = String(repeating: "a", count: 36)

    @Test(arguments: [
        ("", "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"),
        ("abc", "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"),
        ("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq", "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"),
        (String(repeating: "a", count: 55), "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318"),
        (String(repeating: "a", count: 64), "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb"),
        (String(repeating: "a", count: 119), "31eba51c313a5c08226adf18d4a359cfdfd8d2e816b13f4af952f7ea6584dcfb"),
        (String(repeating: "a", count: 1_000), "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3"),
    ])
    func sha256(_ input: String, _ hex: String) { #expect(YTSHA256.hex(input) == hex) }

    @Test func segmentsSendOnlyAPrefixAndKeepOnlyTheExactVideo() async throws {
        let http = YTMockHTTP { _ in (200, """
        [{"videoID":"otherVideo0","segments":[{"segment":[1,2],"UUID":"x","category":"sponsor","actionType":"skip"}]},
        {"videoID":"\(ytVideo)","segments":[
          {"segment":[40.5,61.0],"UUID":"b","category":"intro","actionType":"mute","locked":0,"votes":0,"videoDuration":0,"description":""},
          {"segment":[12.5,40.0],"UUID":"a","category":"sponsor","actionType":"skip","locked":1,"votes":3,"videoDuration":612,"description":""},
          {"segment":[70,70],"UUID":"p","category":"poi_highlight","actionType":"poi","votes":1,"videoDuration":612},
          {"segment":[80,90],"UUID":"c","category":"chapter","actionType":"chapter","description":"The reef"},
          {"segment":[1,5],"UUID":"n","category":"brand_new_thing","actionType":"skip"},
          {"segment":[9,5],"UUID":"m","category":"sponsor","actionType":"skip"}]}]
        """) }
        let segments = try await SponsorBlockClient(http: http).segments(videoID: ytVideo, categories: [.sponsor, .intro, .highlight, .chapter])
        #expect(segments.map(\.id) == ["a", "b", "p", "c"])
        #expect(segments[0] == SponsorBlockSegment(id: "a", category: .sponsor, action: .skip, start: 12.5, end: 40, votes: 3, isLocked: true, videoDuration: 612))
        #expect(segments[1].videoDuration == nil)
        #expect(segments[3].title == "The reef")
        let r = http.requests[0]
        #expect(r.url.path == "/api/skipSegments/" + YTSHA256.hex(ytVideo).prefix(5))
        #expect(!r.url.absoluteString.contains(ytVideo))
        let categories = try JSONDecoder().decode([String].self, from: Data((r.ytQuery("categories") ?? "").utf8))
        #expect(Set(categories) == ["sponsor", "intro", "poi_highlight", "chapter"])
        let actions = try JSONDecoder().decode([String].self, from: Data((r.ytQuery("actionTypes") ?? "").utf8))
        #expect(Set(actions) == ["skip", "mute", "full", "poi", "chapter"])
    }

    @Test func noneIsNotAnError() async throws {
        let none = YTMockHTTP { _ in (404, "Not Found") }
        #expect(try await SponsorBlockClient(http: none).segments(videoID: ytVideo, categories: [.sponsor]).isEmpty)
        #expect(try await DislikeClient(http: none).estimate(videoID: ytVideo) == nil)
        #expect(try await DeArrowClient(http: none).title(videoID: ytVideo) == nil)
        let unused = YTMockHTTP { _ in (500, "") }
        #expect(try await SponsorBlockClient(http: unused).segments(videoID: ytVideo, categories: []).isEmpty)
        #expect(unused.requests.isEmpty)
        await #expect(throws: SourceError.http(500)) { try await SponsorBlockClient(http: unused).segments(videoID: ytVideo, categories: [.sponsor]) }
        await #expect(throws: SourceError.self) { try await DislikeClient(http: unused).estimate(videoID: "bad") }
    }

    @Test func staleSegments() {
        var s = SponsorBlockSegment(id: "a", category: .sponsor, action: .skip, start: 1, end: 2, videoDuration: 612)
        #expect(s.fits(duration: 612.8))
        #expect(!s.fits(duration: 640))
        s.videoDuration = nil
        #expect(s.fits(duration: 640))
    }

    @Test func categories() {
        #expect(SponsorBlockCategory.allCases.count == 12)
        #expect(SponsorBlockCategory.sponsor.colorHex == "#00d400")
        #expect(SponsorBlockCategory.filler.colorHex == "#7300ff")
        #expect(SponsorBlockCategory.highlight.rawValue == "poi_highlight")
        #expect(SponsorBlockCategory.musicOfftopic.actions == [.skip])
        #expect(Set(SponsorBlockCategory.allCases.map(\.displayName)).count == 12)
    }

    @Test func vote() async throws {
        let http = YTMockHTTP { _ in (200, "") }
        let client = SponsorBlockClient(http: http)
        try await client.vote(.up, segmentID: "u+1", userID: userID)
        try await client.vote(.down, segmentID: "u", userID: userID)
        try await client.vote(.undo, segmentID: "u", userID: userID)
        #expect(http.requests.map(\.method) == ["POST", "POST", "POST"])
        #expect(http.requests.map { $0.ytQuery("type") } == ["1", "0", "20"])
        #expect(http.requests[0].ytQuery("UUID") == "u+1")
        #expect(http.requests[0].ytQuery("userID") == userID)
        await #expect(throws: SponsorBlockError.rejected("vote locked")) {
            try await SponsorBlockClient(http: YTMockHTTP { _ in (403, "vote locked") }).vote(.up, segmentID: "u", userID: userID)
        }
    }

    @Test func submit() async throws {
        let http = YTMockHTTP { _ in (200, "[{\"UUID\":\"new1\",\"category\":\"sponsor\",\"segment\":[12.5,40]}]") }
        let draft = SponsorBlockDraft(start: 12.5, end: 40, category: .sponsor)
        let ids = try await SponsorBlockClient(http: http, userAgent: "Skerry/1.0").submit([draft], videoID: ytVideo, videoDuration: 612, userID: userID)
        #expect(ids == ["new1"])
        let r = http.requests[0]
        #expect(r.headers["Content-Type"] == "application/json")
        let sent = try #require(r.body)
        let body = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(body["videoID"] as? String == ytVideo)
        #expect(body["userAgent"] as? String == "Skerry/1.0")
        #expect(body["service"] as? String == "YouTube")
        let segment = try #require((body["segments"] as? [[String: Any]])?.first)
        #expect(segment["segment"] as? [Double] == [12.5, 40])
        #expect(segment["actionType"] as? String == "skip")
    }

    @Test func submitErrorsAndValidation() async {
        let draft = SponsorBlockDraft(start: 1, end: 2, category: .sponsor)
        func send(_ status: Int, _ d: SponsorBlockDraft, user: String? = nil) async throws {
            _ = try await SponsorBlockClient(http: YTMockHTTP { _ in (status, "why") }).submit([d], videoID: ytVideo, videoDuration: 60, userID: user ?? userID)
        }
        await #expect(throws: SponsorBlockError.rejected("why")) { try await send(403, draft) }
        await #expect(throws: SponsorBlockError.rejected("why")) { try await send(400, draft) }
        await #expect(throws: SponsorBlockError.duplicate) { try await send(409, draft) }
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) { try await send(429, draft) }
        for bad in [SponsorBlockDraft(start: 5, end: 5, category: .sponsor), SponsorBlockDraft(start: 5, end: 90, category: .sponsor),
                    SponsorBlockDraft(start: 1, end: 2, category: .musicOfftopic, action: .mute), SponsorBlockDraft(start: .nan, end: 2, category: .sponsor)] {
            await #expect(throws: SponsorBlockError.invalidDraft) { try await send(200, bad) }
        }
        await #expect(throws: SponsorBlockError.invalidDraft) { try await send(200, draft, user: "short") }
    }

    @Test func userIDs() {
        let a = SponsorBlockClient.makeUserID()
        #expect(a.count == 36 && a != SponsorBlockClient.makeUserID())
        #expect(a.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    @Test func dislikes() async throws {
        let http = YTMockHTTP { _ in (200, "{\"id\":\"\(ytVideo)\",\"dateCreated\":\"2026-04-09T21:44:20.5103Z\",\"likes\":318,\"dislikes\":57,\"rating\":4.3,\"viewCount\":3762,\"deleted\":false}") }
        #expect(try await DislikeClient(http: http).estimate(videoID: ytVideo) == DislikeEstimate(likes: 318, dislikes: 57))
        #expect(http.requests[0].url.absoluteString == "https://returnyoutubedislikeapi.com/votes?videoId=\(ytVideo)")
    }

    static func branding(_ titles: String) -> YTMockHTTP {
        YTMockHTTP { _ in (200, "{\"otherVideo0\":{\"titles\":[{\"title\":\"Wrong\",\"votes\":9,\"locked\":true}]},\"\(ytVideo)\":{\"titles\":[\(titles)],\"thumbnails\":[],\"randomTime\":0.3,\"videoDuration\":null}}") }
    }

    @Test func deArrowTitles() async throws {
        let http = Self.branding("{\"title\":\">iPhone mount built for a >USB drill, 3 > 2\",\"original\":false,\"votes\":2,\"locked\":false,\"UUID\":\"t\"}")
        #expect(try await DeArrowClient(http: http).title(videoID: ytVideo) == "iPhone mount built for a USB drill, 3 > 2")
        #expect(http.requests[0].url.path == "/api/branding/" + YTSHA256.hex(ytVideo).prefix(4))
        #expect(!http.requests[0].url.absoluteString.contains(ytVideo))
        let doubtful = "{\"title\":\"Nope\",\"original\":false,\"votes\":-1,\"locked\":false}"
        #expect(try await DeArrowClient(http: Self.branding(doubtful)).title(videoID: ytVideo) == nil)
        #expect(try await DeArrowClient(http: Self.branding(doubtful.replacingOccurrences(of: "\"locked\":false", with: "\"locked\":true"))).title(videoID: ytVideo) == "Nope")
        #expect(try await DeArrowClient(http: Self.branding("{\"title\":\"Same\",\"original\":true,\"votes\":5,\"locked\":false}")).title(videoID: ytVideo) == nil)
        #expect(try await DeArrowClient(http: Self.branding("")).title(videoID: ytVideo) == nil)
    }
}
