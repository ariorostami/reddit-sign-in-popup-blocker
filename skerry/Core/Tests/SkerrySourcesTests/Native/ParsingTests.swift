import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct ParsingTests {
    @Test func jsonIsTolerant() throws {
        let j = try SourceJSON(data: Data(#"""
        {"a":"12","b":12,"c":12.7,"d":"664.03","e":true,"f":null,"one":"x","many":["x",3,null,{"no":1}],"list":[{"n":1},7,{"n":2}],
         "u":"https://example.org/a b.mp4","p":"/thumb/é.jpg","bad":"javascript:alert(1)","big":5650889123}
        """#.utf8))
        #expect(j["a"].int == 12)
        #expect(j["b"].string == "12")
        #expect(j["c"].int == 12)
        #expect(j["d"].double == 664.03)
        #expect(j["e"].bool == true)
        #expect(j["f"].string == nil)
        #expect(j["missing"]["deeper"].int == nil)
        #expect(j["one"].strings == ["x"])
        #expect(j["many"].strings == ["x", "3"])
        #expect(j["list"].array.compactMap { $0["n"].int } == [1, 2])
        #expect(j["u"].url()?.absoluteString == "https://example.org/a%20b.mp4")
        #expect(j["p"].url(relativeTo: try url("https://h.example"))?.absoluteString == "https://h.example/thumb/%C3%A9.jpg")
        #expect(j["bad"].url() == nil)
        #expect(j["big"].int == 5_650_889_123)
    }

    @Test func brokenJSONThrows() {
        #expect(throws: SourceError.self) { try SourceJSON(data: Data("<html>".utf8)) }
    }

    @Test func hugeNumbersDoNotTrap() throws {
        let j = try SourceJSON(data: Data(#"{"a":1e300,"b":"1e300","c":"nan"}"#.utf8))
        #expect(j["a"].int == nil)
        #expect(j["b"].int == nil)
        #expect(j["c"].double == nil)
    }

    @Test(arguments: [
        ("<p>One &amp; two</p><p>Three<br>four<br/>five</p>", "One & two\n\nThree\nfour\nfive"),
        ("plain\n\ntext with a < b and <3", "plain\n\ntext with a < b and <3"),
        ("caf&eacute; &#233; &#xE9; &hellip; &unknown; &", "café é é … &unknown; &"),
        ("<ul><li>a</li><li>b</li></ul>", "• a\n• b"),
        ("x<script>var a = '<p>';</script>y<style>p{}</style><!-- hidden > -->z", "xyz"),
        ("<a href=\"https://e.example/?a=1&amp;b=2\">link</a>", "link"),
        ("a\n  b <b>c</b>\n<p>d</p>", "a b c\n\nd"),
        ("&amp;lt;not a tag&amp;gt;", "&lt;not a tag&gt;"),
        ("&#0;&#x110000;ok", "ok"),
        ("unclosed <b", "unclosed"),
    ]) func html(_ input: String, _ expected: String) {
        #expect(HTMLText.plain(input) == expected)
    }

    @Test(arguments: [
        ("2021-08-09T17:24:17.780Z", 1628529857.78),
        ("2026-09-19T10:00:00.000+02:00", 1789804800),
        ("1935-01-01T00:00:00Z", -1104537600),
        ("2013-04-05", 1365120000),
        ("1970", 0),
        ("2013-04-05 10:20:30", 1365157230),
        ("Tue, 08 Aug 2023 09:00:00 GMT", 1691485200),
        ("Tue, 8 Aug 2023 09:00 +0200", 1691478000),
        ("08 Aug 23 05:00:00 EDT", 1691485200),
        ("Tue, 08 August 2023 09:00:00 Z", 1691485200),
    ]) func dates(_ text: String, _ expected: Double) throws {
        let d = try #require(DateText.parse(text))
        #expect(abs(d.timeIntervalSince1970 - expected) < 0.001)
    }

    @Test(arguments: ["", "yesterday", "2023-13-01", "Tue, 40 Aug 2023 09:00:00 GMT", "99999999999999999999", "2023-02-", "12"])
    func badDates(_ text: String) { #expect(DateText.parse(text) == nil) }

    @Test(arguments: [("1079", 1079.0), ("17:59", 1079), ("1:02:03", 3723), ("664.03", 664.03), (" 00:00:05 ", 5)])
    func durations(_ text: String, _ expected: Double) { #expect(DurationText.parse(text) == expected) }

    @Test(arguments: ["", "abc", "1:2:3:4", "-5", "0", "1:xx", "nan", "inf"])
    func badDurations(_ text: String) { #expect(DurationText.parse(text) == nil) }

    @Test(arguments: [("90", 90.0), ("90s", 90), ("1m30s", 90), ("1h2m3s", 3723), ("2m", 120), ("1:30", 90)])
    func startTimes(_ text: String, _ expected: Double) { #expect(DurationText.parseStart(text) == expected) }

    @Test func pathsAreEncodedOnce() throws {
        #expect(try SourceURL.make("h.example", ["api", "a/b c", "50%#?ü"], [("q", "a&b+c é")]).absoluteString
            == "https://h.example/api/a%2Fb%20c/50%25%23%3F%C3%BC?q=a%26b%2Bc%20%C3%A9")
    }
}
