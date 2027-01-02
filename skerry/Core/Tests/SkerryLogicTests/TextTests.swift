import Foundation
import Testing
@testable import SkerryLogic

private func times(_ text: String) -> [Double] { Timestamps.find(in: text).map(\.seconds) }

@Test func findsTimestamps() {
    #expect(times("1:23") == [83])
    #expect(times("see 1:02:03!") == [3723])
    #expect(times("(0:05) and 12:34, then 90:15-91:00") == [5, 754, 5415, 5460])
    #expect(times("1:23: the best bit") == [83])
    #expect(times("1:23から見て") == [83])
}

@Test func ignoresThingsThatOnlyLookLikeTimestamps() {
    for text in ["16:9", "1:234", "1:2:3", "12:75", "1:99:00", "12:30pm", "v1:23", "1:23:4", "1:02:03:04", "1234:56", "a::12:10", "2026-04-01T10:20:30Z"] {
        #expect(times(text) == [], "\(text)")
    }
}

@Test func splitsLinksAndTimestamps() {
    let s = TextSegment.split("Start 1:23, see (https://skerry.example/a_(b)?t=1:10). Or www.reef.example!")
    #expect(s == [.text("Start "), .timestamp("1:23", seconds: 83), .text(", see ("),
                  .link("https://skerry.example/a_(b)?t=1:10", URL(string: "https://skerry.example/a_(b)?t=1:10")!),
                  .text("). Or "), .link("www.reef.example", URL(string: "https://www.reef.example")!), .text("!")])
}

@Test func timestampsPastTheEndStayText() {
    #expect(TextSegment.split("9:59 or 10:01", duration: 600) == [.timestamp("9:59", seconds: 599), .text(" or 10:01")])
}

@Test func onlyWebLinksAreLinked() {
    #expect(TextSegment.split("javascript:alert(1) ftp://x.example https:// me@www.reef.example") ==
            [.text("javascript:alert(1) ftp://x.example https:// me@www.reef.example")])
    #expect(TextSegment.split("") == [])
}

@Test func splittingLosesNothing() {
    for text in ["a\nhttps://x.example/é 0:10。https://y.example/b、c 1:00:00", "「https://x.example」", "👩‍🚀 1:11 👩‍🚀https://z.example/👩‍🚀."] {
        #expect(TextSegment.split(text).map(\.string).joined() == text)
    }
}
