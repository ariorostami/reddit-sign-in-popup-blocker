import Foundation
import Testing
@testable import SkerryLogic

private func summary(_ c: [TimedComment]) -> [String] { c.map { "\(Int($0.time)) \($0.text)" } }

@Test func extractsFromComments() {
    let found = TimedComments.extract(from: [
        comment("a", "1:23 the gull steals the chip"), comment("b", "Love the view at 0:10"), comment("c", "no time here"),
        comment("d", "0:05 - setting off\n2:00 – the light\nbye"), comment("e", "0:30"), comment("f", "59:00 too late"),
        comment("g", "compare 0:40 and 0:50")], duration: 600)
    #expect(summary(found) == ["5 setting off", "10 Love the view at", "40 compare 0:40 and 0:50", "50 compare 0:40 and 0:50",
                               "83 the gull steals the chip", "120 the light"])
    #expect(found.allSatisfy { $0.author == "Mara" && $0.position == .scrolling && $0.authorID == "mara@video.example" })
    #expect(Set(found.map(\.id)).count == found.count)
    #expect(found[0].commentID == "d")
}

@Test func bareTimestampLineUsesTheRestOfTheComment() {
    #expect(summary(TimedComments.extract(from: [comment("a", "2:00\nwhat a wave")], duration: nil)) == ["120 what a wave"])
    #expect(summary(TimedComments.extract(from: [comment("a", "1:00 1:00 twice")], duration: nil)) == ["60 1:00 1:00 twice"])
}

@Test func longCommentsAreShortened() {
    let found = TimedComments.extract(from: [comment("a", "0:01 " + String(repeating: "é", count: 300))], duration: nil, maxLength: 20)
    #expect(found.first?.text.count == 20 && found.first?.text.hasSuffix("…") == true)
}

@Test func readsXML() throws {
    let xml = """
    <?xml version="1.0" encoding="UTF-8"?><i><chatserver>chat.example</chatserver>
    <d p="12.5,1,25,16777215,1700000000,0,abcd,1">first &amp; \u{1}best</d>
    <d p="3,5,36,16711680,0,0,x,2">top</d><d p="4.25,4,18,255">bottom</d>
    <d p="5,7,25,255">[0,0,"1-1"]</d><d p="oops">bad</d><d p="6,1,25,255"></d><d>none</d></i>
    """
    let file = try TimedComments.importFile(Data(xml.utf8))
    #expect(summary(file.comments) == ["3 top", "4 bottom", "12 first & best"])
    #expect(file.comments.map(\.position) == [.top, .bottom, .scrolling])
    #expect(file.comments.map(\.color) == [0xFF0000, 0x0000FF, 0xFFFFFF])
    #expect(file.comments[0].scale > 1 && file.comments[1].scale < 1 && file.comments[2].scale == 1)
    #expect(file.skipped == 4)
}

@Test func readsJSON() throws {
    let json = """
    {"comments":[{"time":"1:05","text":"b","author":"Ines","position":"top","color":"#ff8000"},{"time":2.5,"text":"a"},
     {"time":-1,"text":"x"},{"text":"x"},{"time":3,"text":" "},{"time":4,"text":"c","position":"sideways","color":"red"},7]}
    """
    let file = try TimedComments.importFile(Data(json.utf8))
    #expect(summary(file.comments) == ["2 a", "4 c", "65 b"])
    #expect(file.comments[2].author == "Ines" && file.comments[2].position == .top && file.comments[2].color == 0xFF8000)
    #expect(file.comments[1].position == .scrolling && file.comments[1].color == nil)
    #expect(file.skipped == 4)
    #expect(try TimedComments.importFile(Data("[{\"time\":1,\"text\":\"a\"}]".utf8)).comments.count == 1)
}

@Test func unreadableFilesThrow() {
    for text in ["", "hello", "{\"a\":1}", "<i><d p=\"1,1,25,0\">cut", "<html></html>"] {
        #expect(throws: TimedCommentFileError.self, "\(text)") { try TimedComments.importFile(Data(text.utf8)) }
    }
}

// MARK: Layout

private func bullet(_ t: Double, _ id: String, _ position: TimedComment.Position = .scrolling, length: Int = 10) -> TimedComment {
    TimedComment(id: id, time: t, text: String(repeating: "x", count: length), position: position)
}
private func layout(_ comments: [TimedComment], width: Double = 400, lanes: Int = 3, max: Int? = nil) -> BulletLayout {
    BulletLayout(comments, configuration: .init(width: width, lanes: lanes, scrollDuration: 8, fixedDuration: 4, gap: 10, maxOnScreen: max)) {
        Double($0.text.count) * 10
    }
}
private let random: [TimedComment] = {
    var rng = SeededGenerator(21)
    return (0..<1500).map { i in
        bullet(Double.random(in: 0..<300, using: &rng), "\(i)", [.scrolling, .scrolling, .scrolling, .top, .bottom][Int.random(in: 0..<5, using: &rng)],
               length: Int.random(in: 1...70, using: &rng))
    }
}()

@Test func scrollingBulletCrossesTheScreen() throws {
    let l = layout([bullet(5, "a")])
    let b = try #require(l.bullets.first)
    #expect(b.width == 100 && b.lane == 0 && b.start == 5 && b.end == 13)
    #expect(l.x(of: b, at: 5) == 400)
    #expect(l.x(of: b, at: 9) == 150)
    #expect(l.x(of: b, at: 13) == -100)
    #expect(l.visible(at: 4.9).isEmpty && l.visible(at: 5).count == 1 && l.visible(at: 12.9).count == 1 && l.visible(at: 13).isEmpty)
}

@Test func fixedBulletsAreCentredFromTheirEdge() {
    let l = layout([bullet(0, "a", .top), bullet(0, "b", .top), bullet(0, "c", .bottom), bullet(0, "d", .bottom), bullet(4, "e", .bottom)])
    #expect(l.bullets.map(\.comment.id) == ["a", "b", "c", "e"]) // no lane left for d
    #expect(l.bullets.map(\.lane) == [0, 1, 2, 2])
    #expect(l.x(of: l.bullets[0], at: 1) == 150 && l.x(of: l.bullets[0], at: 3) == 150)
}

@Test func laneIsReusedOnceTheTailIsIn() {
    // 100 pt wide at 62.5 pt/s: the tail and the gap are inside after 1.76 s.
    #expect(layout([bullet(0, "a"), bullet(1.7, "b")]).bullets.map(\.lane) == [0, 1])
    #expect(layout([bullet(0, "a"), bullet(1.8, "b")]).bullets.map(\.lane) == [0, 0])
}

@Test func fastBulletDoesNotCatchASlowOne() {
    // The long one is faster and would run into the short one before it leaves.
    #expect(layout([bullet(0, "a", length: 2), bullet(1.8, "b", length: 60)]).bullets.map(\.lane) == [0, 1])
}

@Test func nothingEverOverlaps() {
    let l = layout(random, lanes: 6)
    #expect(l.bullets.count > 200 && l.bullets.count < random.count)
    #expect(Set(l.bullets.map(\.comment.position)).count == 3)
    for step in 0..<3100 {
        let t = Double(step) * 0.1
        let rows = Dictionary(grouping: l.visible(at: t), by: \.lane)
        for (lane, row) in rows {
            #expect((0..<6).contains(lane))
            let spans = row.map { (l.x(of: $0, at: t), l.x(of: $0, at: t) + $0.width) }.sorted { $0.0 < $1.0 }
            for (a, b) in zip(spans, spans.dropFirst()) { #expect(a.1 + 10 <= b.0 + 1e-6, "lane \(lane) at \(t)") }
        }
    }
}

@Test func visibleIsAPureFunctionOfTime() {
    let l = layout(random, lanes: 6), same = layout(random.reversed(), lanes: 6)
    #expect(l.bullets == same.bullets) // input order does not matter
    for t in [250.0, 3, 120.5, 120.5, 0, 299, 305, 400, -1] {
        #expect(l.visible(at: t) == l.bullets.filter { $0.start <= t && t < $0.end })
    }
}

@Test func screenLimit() {
    let l = layout(random, lanes: 10, max: 4)
    #expect(stride(from: 0.0, to: 310, by: 0.25).allSatisfy { l.visible(at: $0).count <= 4 })
    #expect(stride(from: 0.0, to: 310, by: 0.25).contains { l.visible(at: $0).count == 4 })
    #expect(layout([bullet(0, "a")], max: 0).bullets.isEmpty)
}

@Test func impossibleSizesGiveNothing() {
    #expect(layout([bullet(0, "a")], width: 0).bullets.isEmpty)
    #expect(layout([bullet(0, "a")], lanes: 0).bullets.isEmpty)
    #expect(layout([]).visible(at: 1).isEmpty)
    #expect(layout([bullet(.nan, "a")]).bullets.isEmpty)
    let odd = BulletLayout([bullet(0, "a")], configuration: .init(width: 100, lanes: 1)) { _ in .nan }
    #expect(odd.bullets.isEmpty)
}
