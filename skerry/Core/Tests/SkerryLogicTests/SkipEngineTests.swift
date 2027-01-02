import Foundation
import Testing
@testable import SkerryLogic

private func seg(_ start: Double, _ end: Double, _ category: SkipCategory = .sponsor, action: SkipAction = .skip,
                 source: SkipSource = .community, duration: Double? = nil, id: String? = nil) -> SkipSegment {
    SkipSegment(id: id ?? "\(category)-\(start)-\(end)", start: start, end: end, category: category, action: action, source: source, videoDuration: duration)
}
private let auto: [SkipCategory: SkipMode] = Dictionary(uniqueKeysWithValues: SkipCategory.allCases.map { ($0, .automatic) })
private func engine(_ segments: [SkipSegment], _ modes: [SkipCategory: SkipMode] = auto, trim: Trim = Trim(), duration: Double? = 600) -> SkipEngine {
    SkipEngine(segments: segments, modes: modes, trim: trim, duration: duration)
}
private extension SkipEngine.Decision {
    var target: Double? { if case .skip(let to, _) = self { to } else { nil } }
    var offered: SkipSpan? { if case .offer(let span) = self { span } else { nil } }
}

@Test func automaticSegmentSkipsOnce() {
    var e = engine([seg(30, 60)])
    #expect(e.decide(at: 29.9) == .none)
    #expect(e.decide(at: 30).target == 60)
    #expect(e.decide(at: 30.2) == .none) // the seek is still running
    #expect(e.decide(at: 60) == .none)
    #expect(e.timeSaved == 30)
}

@Test func modesDecideWhatHappens() {
    var e = engine([seg(10, 20, .sponsor), seg(30, 40, .intro), seg(50, 60, .filler), seg(70, 80, .outro)],
                   [.sponsor: .button, .intro: .showOnly, .filler: .off])
    #expect(e.decide(at: 12).offered?.end == 20)
    #expect(e.decide(at: 12.5).offered?.segments.map(\.category) == [.sponsor])
    #expect(e.decide(at: 35) == .none)
    #expect(e.decide(at: 55) == .none)
    #expect(e.decide(at: 75) == .none) // a category without a mode is off
    #expect(e.visibleSegments.map(\.category) == [.sponsor, .intro])
}

@Test func overlappingAndTouchingSegmentsMerge() {
    var e = engine([seg(20, 35, .selfpromo), seg(10, 25), seg(35.2, 50, .interaction), seg(52, 60)])
    #expect(e.decide(at: 10).target == 50)
    #expect(e.decide(at: 50) == .none)
    #expect(e.decide(at: 52).target == 60)
}

@Test func containedSegmentDoesNotShortenTheSpan() {
    var e = engine([seg(10, 50), seg(15, 20, .intro)])
    #expect(e.decide(at: 11).target == 50)
}

@Test func buttonSegmentsDoNotJoinAutomaticOnes() {
    var e = engine([seg(10, 30), seg(25, 40, .intro)], [.sponsor: .automatic, .intro: .button])
    #expect(e.decide(at: 10).target == 30)
    #expect(e.decide(at: 30).offered?.end == 40)
}

@Test func rewindingIntoASkippedSegmentPlaysIt() {
    var e = engine([seg(30, 60)])
    _ = e.decide(at: 30)
    _ = e.decide(at: 60.1)
    e.userSeeked(from: 65, to: 45)
    #expect(e.timeSaved == 15)
    #expect(e.decide(at: 44.6).offered?.end == 60) // a seek may land slightly early; still a button, not a skip
    #expect(e.decide(at: 50).offered?.end == 60)
    #expect(e.decide(at: 60) == .none)
    e.userSeeked(from: 70, to: 20)
    #expect(e.decide(at: 20) == .none)
    #expect(e.decide(at: 30).target == 60) // played up to it again, so it skips again
}

@Test func earlyLandingBeforeTheSegmentDoesNotSkip() {
    var e = engine([seg(30, 60)])
    e.userSeeked(from: 70, to: 30.5)
    #expect(e.decide(at: 29.7) == .none)
    #expect(e.decide(at: 30.1).offered != nil)
}

@Test func undoIsARewindToTheStart() {
    var e = engine([seg(30, 60)])
    _ = e.decide(at: 30)
    e.userSeeked(from: 60, to: 30)
    #expect(e.decide(at: 30).offered != nil)
    #expect(e.timeSaved == 0)
}

@Test func seekingForwardIntoASegmentSkipsTheRest() {
    var e = engine([seg(30, 60)])
    e.userSeeked(from: 5, to: 40)
    #expect(e.decide(at: 40).target == 60)
    #expect(e.timeSaved == 20)
}

@Test func inaccurateSeekDoesNotLoop() {
    var e = engine([seg(30, 32)])
    #expect(e.decide(at: 30).target == 32)
    for t in stride(from: 28.0, to: 34, by: 0.25) { #expect(e.decide(at: t) == .none) }
}

@Test func acceptingAnOfferCountsTime() {
    var e = engine([seg(10, 20)], [.sponsor: .button])
    #expect(e.acceptOffer(at: 5) == nil)
    #expect(e.acceptOffer(at: 12) == 20)
    #expect(e.timeSaved == 8)
    #expect(e.decide(at: 12.2) == .none)
    #expect(e.decide(at: 20) == .none)
}

@Test func lastMomentOfASegmentIsNotSkipped() {
    var e = engine([seg(10, 20)])
    #expect(e.decide(at: 19.8) == .none)
    #expect(e.timeSaved == 0)
}

@Test func staleCommunitySegmentsAreIgnored() {
    let segments = [seg(10, 20, duration: 603), seg(30, 40, duration: 601.5), seg(50, 60, duration: 0), seg(70, 80),
                    seg(90, 95, .custom, source: .user, duration: 900)]
    var e = engine(segments)
    #expect(e.decide(at: 10) == .none)
    for t in [30.0, 50, 70, 90] { #expect(e.decide(at: t).target != nil) }
    var unknown = engine(segments, duration: nil)
    #expect(unknown.decide(at: 10).target == 20)
    unknown.duration = 600 // learned after the player loaded
    unknown.userSeeked(from: 20, to: 0)
    #expect(unknown.decide(at: 10) == .none)
}

@Test func wholeVideoAndHighlightAreNeverSkipped() {
    var e = engine([seg(0, 0, .sponsor, action: .full), seg(120, 120, .highlight, action: .poi), seg(0, 500, .exclusiveAccess, action: .full)])
    #expect(e.decide(at: 0) == .none)
    #expect(e.decide(at: 120) == .none)
    #expect(e.highlight == 120)
    #expect(engine([seg(120, 120, .highlight, action: .poi)], [:]).highlight == nil)
    #expect(engine([seg(120, 120, .highlight, action: .poi, duration: 900)]).highlight == nil)
}

@Test func nonsenseSegmentsAreDropped() {
    let e = engine([seg(20, 10), seg(5, 5), seg(.nan, 10), seg(5, .infinity), seg(-4, 3)])
    #expect(e.visibleSegments.map(\.end) == [3])
}

@Test func muteSegments() {
    let e = engine([seg(10, 20, action: .mute), seg(30, 40, .intro, action: .mute)], [.sponsor: .automatic, .intro: .button])
    var copy = e
    #expect(copy.decide(at: 12) == .none)
    #expect(e.isMuted(at: 12) && !e.isMuted(at: 20) && !e.isMuted(at: 35))
}

@Test func trims() {
    var e = engine([], [:], trim: Trim(start: 15, end: 20), duration: 100)
    #expect(e.decide(at: 0).target == 15)
    #expect(e.decide(at: 15) == .none)
    #expect(e.decide(at: 80).target == 100)
    e = engine([seg(14, 30)], trim: Trim(start: 15), duration: 100)
    #expect(e.decide(at: 0).target == 30)
    e = engine([], [:], trim: Trim(start: 15, end: 20), duration: nil)
    #expect(e.decide(at: 0).target == 15)
    #expect(e.decide(at: 99) == .none)
    e.duration = 100
    #expect(e.decide(at: 99).target == 100)
}

@Test func trimsLongerThanTheItemAreIgnored() {
    var e = engine([], [:], trim: Trim(start: 30, end: 30), duration: 50)
    #expect(e.decide(at: 0) == .none)
    #expect(Trim(start: -5, end: .nan) == Trim())
}

@Test func restartSkipsTheIntroAgain() {
    var e = engine([seg(0, 10, .intro)])
    #expect(e.decide(at: 0).target == 10)
    e.restart()
    #expect(e.decide(at: 0).target == 10)
    #expect(e.timeSaved == 20)
}

@Test func skipTypesKeepTheirServiceNames() {
    #expect(SkipCategory(rawValue: "music_offtopic") == .offTopicMusic)
    #expect(SkipCategory(rawValue: "poi_highlight") == .highlight)
    #expect(SkipCategory(rawValue: "exclusive_access") == .exclusiveAccess)
}
