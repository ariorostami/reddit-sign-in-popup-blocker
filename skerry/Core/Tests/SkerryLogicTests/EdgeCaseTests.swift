import Foundation
import Testing
import SkerryModel
@testable import SkerryLogic

private let allAutomatic: [SkipCategory: SkipMode] = Dictionary(uniqueKeysWithValues: SkipCategory.allCases.map { ($0, .automatic) })
private func sponsor(_ start: Double, _ end: Double, duration: Double? = nil) -> SkipSegment {
    SkipSegment(id: "\(start)", start: start, end: end, category: .sponsor, source: .community, videoDuration: duration)
}
private extension SkipEngine.Decision {
    var target: Double? { if case .skip(let to, _) = self { to } else { nil } }
    var isOffer: Bool { if case .offer = self { true } else { false } }
}
/// Generous: on a slow machine linear work on these inputs still takes well under a second.
private func quickly(_ body: () throws -> Void) rethrows -> Bool {
    let clock = ContinuousClock()
    return try clock.measure(body) < .seconds(3)
}

// MARK: SkipEngine

@Test func seekingForwardInsideARewoundSegmentStillPlaysIt() {
    var e = SkipEngine(segments: [sponsor(30, 60)], modes: allAutomatic, duration: 600)
    _ = e.decide(at: 30); _ = e.decide(at: 60)
    e.userSeeked(from: 65, to: 35)
    #expect(e.decide(at: 35).isOffer)
    e.userSeeked(from: 35, to: 45)
    #expect(e.decide(at: 45).isOffer)
    e.userSeeked(from: 45, to: 100)
    #expect(e.decide(at: 100) == .none)
}

@Test func timeSavedDropsForAnySkipTheUserGoesBackTo() {
    var e = SkipEngine(segments: [sponsor(10, 20), sponsor(30, 40)], modes: allAutomatic, duration: 600)
    for t in [10.0, 20, 30, 40] { _ = e.decide(at: t) }
    #expect(e.timeSaved == 20)
    e.userSeeked(from: 45, to: 10)
    #expect(e.timeSaved == 10)
}

@Test func segmentsAreCutToTheVideo() {
    var e = SkipEngine(segments: [sponsor(-4, 3), sponsor(590, 601.5, duration: 601.5), sponsor(601, 602)], modes: allAutomatic, duration: 600)
    #expect(e.visibleSegments.map(\.start) == [0, 590])
    #expect(e.visibleSegments.map(\.end) == [3, 600])
    #expect(e.decide(at: 590).target == 600)
    #expect(e.timeSaved == 10)
}

@Test func playingAgainFromTheStartAfterSkippingToTheEndStillSkips() {
    var e = SkipEngine(segments: [sponsor(20, 40)], modes: allAutomatic, trim: Trim(end: 20), duration: 100)
    #expect(e.decide(at: 80).target == 100) // the item ends here and no later time is reported
    #expect(e.decide(at: 0) == .none)
    #expect(e.decide(at: 20).target == 40)
}

/// Players report 0 or NaN until they have loaded the item.
@Test(arguments: [0, -1, Double.nan, .infinity]) func unusableDurationsCountAsUnknown(_ duration: Double) {
    var e = SkipEngine(segments: [sponsor(30, 60, duration: 600)], modes: allAutomatic, trim: Trim(start: 10, end: 5), duration: duration)
    #expect(e.visibleSegments.map(\.end) == [10, 60])
    #expect(e.decide(at: 0).target == 10)
    #expect(ResumePolicy.start(saved: 200, duration: duration) == 200)
    #expect(ResumePolicy.start(saved: 200, duration: duration, explicit: 42) == 42)
    #expect(ResumePolicy.start(saved: nil, duration: duration, trim: Trim(start: 10)) == 10)
    #expect(!ResumePolicy.isFinished(at: 200, duration: duration))
    #expect(TextSegment.split("1:23", duration: duration) == [.timestamp("1:23", seconds: 83)])
    #expect(TimedComments.extract(from: [comment("a", "1:23 fog")], duration: duration).count == 1)
}

@Test func savedTrimsAreCheckedWhenUsed() throws {
    let trim = try JSONDecoder().decode(Trim.self, from: Data(#"{"start":-20,"end":-5}"#.utf8))
    #expect(ResumePolicy.start(saved: nil, duration: 100, trim: trim) == 0)
    #expect(ResumePolicy.isFinished(at: 99, duration: 100, trim: trim))
}

// MARK: SleepTimer

@Test func sleepTimerIgnoresAnUnusableItemLength() {
    let timer = SleepTimer.endOfItem, now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(timer.volume(now: now, itemRemaining: .nan) == 1)
    #expect(timer.remaining(now: now, itemRemaining: .infinity) == nil)
    #expect(!timer.isFinished(now: now, itemRemaining: .nan))
}

// MARK: ContentFilter

@Test func channelRulesNeedAChannel() {
    let filter = ContentFilter(FilterRules(keywords: [KeywordRule("/^(?!Harbour)/", fields: [.channel])]))
    #expect(filter.explain(item("1", name: "Reef"), in: .feed) != nil)
    #expect(filter.explain(item("1"), in: .feed) == nil)
    #expect(filter.explain(item("1", channel: nil), in: .feed) == nil)
}

@Test func regexInputIsCappedByCodePointsNotCharacters() {
    let stacked = "e" + String(repeating: "\u{301}", count: 50_000) + "fog" // three characters and a half megabyte's worth of accents
    #expect(ContentFilter(FilterRules(keywords: [KeywordRule("/fog/")])).explain(item("1", stacked), in: .feed) == nil)
}

@Test func regexMatchesEitherSpellingOfAnAccent() {
    let composed = "caf\u{e9}", decomposed = "cafe\u{301}" // file names often hold the second
    for (pattern, title) in [(composed, decomposed), (decomposed, composed)] {
        #expect(ContentFilter(FilterRules(keywords: [KeywordRule("/\(pattern)$/")])).explain(item("1", title), in: .feed) != nil)
    }
}

// MARK: Subtitles

@Test func arrowsInDialogueAreText() throws {
    let s = try Subtitles(parsing: "1\n00:00:01,000 --> 00:00:02,000\nTurn left --> then right\nand stop\n\n2\n00:00:03,000 --> 00:00:04,000\nend")
    #expect(s.cues.map(\.text) == ["Turn left --> then right\nand stop", "end"])
    #expect(s.skippedCues == 0)
}

@Test func onlyPlainDigitsAreTimes() throws {
    let s = try Subtitles(parsing: "WEBVTT\n\n00:01.000 --> 00:1e300\nx\n\n0x1:00.000 --> 00:03.000\ny")
    #expect(s.cues.isEmpty && s.skippedCues == 2)
}

@Test func hostileMarkupIsReadQuickly() throws {
    let tags = "WEBVTT\n\n00:01.000 --> 00:02.000\n" + String(repeating: "<a", count: 100_000)
    #expect(try quickly { _ = try Subtitles(parsing: tags) })
    let braces = "WEBVTT\n\n00:01.000 --> 00:02.000\n" + String(repeating: "{\\", count: 100_000)
    #expect(try quickly { _ = try Subtitles(parsing: braces) })
}

// MARK: Text and timed comments

@Test func hostileTextIsSplitQuickly() {
    let brackets = "https://reef.example/" + String(repeating: ")", count: 50_000)
    #expect(quickly { _ = TextSegment.split(brackets) })
    #expect(TextSegment.split("https://reef.example/a))))").first?.string == "https://reef.example/a")
    let list = comment("a", (0..<3000).map { "\($0 / 60):\($0 % 60 < 10 ? "0" : "")\($0 % 60)" }.joined(separator: "\n") + "\nfog")
    #expect(quickly { _ = TimedComments.extract(from: [list], duration: nil) })
}

@Test(arguments: [("3:14 :)", ":)"), ("3:14 (wow)", "(wow)"), ("3:14 - wow", "wow"), ("3:14: wow", "wow"), ("(3:14) wow", "wow"), ("- 3:14 wow", "wow"),
                  ("[3:14] | wow", "wow"), ("3:14 -> wow", "wow"), ("ha :) 3:14", "ha :)"), ("wow (3:14)", "wow"), ("wow: 3:14", "wow"), ("wow - 3:14", "wow"),
                  ("wow 3:14 :)", "wow 3:14 :)")])
func onlySeparatorsNextToATimestampGo(_ line: String, _ text: String) {
    #expect(TimedComments.extract(from: [comment("a", line)], duration: nil).map(\.text) == [text])
}

@Test func anyMaximumLengthIsSafe() {
    #expect(TimedComments.extract(from: [comment("a", "0:01 fog")], duration: nil, maxLength: 0).map(\.text) == ["…"])
}

@Test func xmlOddities() throws {
    let file = try TimedComments.importFile(Data(#"<i><d p="1,1,nan,255"><![CDATA[a < b]]></d><d p="2,1,25,255">c</d></i>"#.utf8))
    #expect(file.comments.map(\.text) == ["a < b", "c"])
    #expect(file.comments.map(\.scale) == [1, 1])
}

@Test func jsonMayStartWithAByteOrderMark() throws {
    #expect(try TimedComments.importFile(Data([0xEF, 0xBB, 0xBF]) + Data(#"[{"time":1,"text":"a"}]"#.utf8)).comments.count == 1)
    #expect(try AppSettings().importing(Data([0xEF, 0xBB, 0xBF]) + Data(#"{"format":"skerry-settings","appearance":"dark"}"#.utf8)).settings.appearance == .dark)
}

// MARK: PlayQueue

@Test func shuffleRestoresTheOrderWhateverWasEdited() {
    var rng = SeededGenerator(4)
    for _ in 0..<200 {
        var plain = PlayQueue((0..<6).map { item("\($0)") }, startingAt: Int.random(in: 0..<6, using: &rng))
        var shuffled = plain
        shuffled.setShuffled(true, using: &rng)
        for id in plain.entries.map(\.id).shuffled(using: &rng).prefix(3) where id != plain.currentID { plain.remove(id); shuffled.remove(id) }
        let extra = [item("x")]
        plain.append(extra); shuffled.append(extra)
        shuffled.move(fromOffsets: [0], toOffset: shuffled.entries.count)
        shuffled.setShuffled(false)
        #expect(shuffled.entries.map(\.item) == plain.entries.map(\.item) && shuffled.currentID == plain.currentID)
    }
}
