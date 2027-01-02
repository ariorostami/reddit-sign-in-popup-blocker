import Foundation
import Testing
@testable import SkerryLogic

// MARK: ResumePolicy

@Test func resumesWhereLeftOff() {
    #expect(ResumePolicy.start(saved: 200, duration: 1000) == 200)
    #expect(ResumePolicy.start(saved: 200, duration: nil) == 200)
    #expect(ResumePolicy.start(saved: nil, duration: 1000) == 0)
    #expect(ResumePolicy.start(saved: 200, duration: 1000, resumeEnabled: false) == 0)
}

@Test func barelyStartedOrFinishedItemsStartOver() {
    #expect(ResumePolicy.start(saved: 3, duration: 1000) == 0)
    #expect(ResumePolicy.start(saved: 985, duration: 1000) == 0)
    #expect(ResumePolicy.start(saved: 1000, duration: 1000) == 0)
    #expect(ResumePolicy.start(saved: .nan, duration: 1000) == 0)
}

@Test func explicitStartWins() {
    #expect(ResumePolicy.start(saved: 200, duration: 1000, explicit: 42, resumeEnabled: false, trim: Trim(start: 60)) == 42)
    #expect(ResumePolicy.start(saved: 200, duration: 1000, explicit: 0) == 0)
    #expect(ResumePolicy.start(saved: 200, duration: 1000, explicit: 5000) == 200) // past the end, so not usable
    #expect(ResumePolicy.start(saved: nil, duration: 1000, explicit: -5) == 0)
}

@Test func trimsMoveTheStart() {
    let trim = Trim(start: 60, end: 120)
    #expect(ResumePolicy.start(saved: nil, duration: 1000, trim: trim) == 60)
    #expect(ResumePolicy.start(saved: 30, duration: 1000, trim: trim) == 60)
    #expect(ResumePolicy.start(saved: 300, duration: 1000, trim: trim) == 300)
    #expect(ResumePolicy.start(saved: 890, duration: 1000, trim: trim) == 60)
    #expect(ResumePolicy.start(saved: nil, duration: 100, trim: trim) == 0) // trims longer than the item
}

@Test func finishedIsRelativeToLength() {
    #expect(ResumePolicy.isFinished(at: 971, duration: 1000))
    #expect(!ResumePolicy.isFinished(at: 940, duration: 1000))
    #expect(!ResumePolicy.isFinished(at: 50, duration: 60))
    #expect(ResumePolicy.isFinished(at: 58, duration: 60))
    #expect(ResumePolicy.isFinished(at: 870, duration: 1000, trim: Trim(end: 120)))
    #expect(!ResumePolicy.isFinished(at: 10, duration: 0))
    #expect(!ResumePolicy.isFinished(at: 10, duration: nil))
}

// MARK: SleepTimer

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

@Test func sleepTimerCountsDownAndFades() {
    let timer = SleepTimer(after: 600, now: t0)
    #expect(timer.remaining(now: t0) == 600)
    #expect(timer.volume(now: t0 + 500) == 1)
    #expect(timer.volume(now: t0 + 595) == 0.5)
    #expect(!timer.isFinished(now: t0 + 599))
    #expect(timer.isFinished(now: t0 + 600))
    #expect(timer.remaining(now: t0 + 700) == 0 && timer.volume(now: t0 + 700) == 0)
}

@Test func sleepTimerExtends() {
    var timer = SleepTimer(after: 60, now: t0)
    timer.extend(by: 300, now: t0 + 55)
    #expect(timer.remaining(now: t0 + 55) == 305)
    timer.extend(by: 300, now: t0 + 1000) // already over: counts from now
    #expect(timer.remaining(now: t0 + 1000) == 300)
}

@Test func sleepAtEndOfItem() {
    var timer = SleepTimer.endOfItem
    #expect(timer.remaining(now: t0) == nil)
    #expect(timer.remaining(now: t0, itemRemaining: 40) == 40)
    #expect(timer.volume(now: t0, itemRemaining: 4) == 0.4)
    #expect(timer.volume(now: t0) == 1)
    #expect(!timer.isFinished(now: t0) && !timer.isFinished(now: t0, itemRemaining: 1))
    #expect(timer.isFinished(now: t0, itemRemaining: 0))
    timer.extend(by: 300, now: t0, itemRemaining: 40)
    #expect(timer.remaining(now: t0) == 340)
}

// MARK: Format

private let us = Locale(identifier: "en_US")

@Test func clockDurations() {
    #expect(Format.duration(0) == "0:00")
    #expect(Format.duration(59.9) == "0:59")
    #expect(Format.duration(605) == "10:05")
    #expect(Format.duration(3723) == "1:02:03")
    #expect(Format.duration(360_000) == "100:00:00")
    #expect(Format.duration(-3) == "0:00")
    #expect(Format.duration(.nan) == "–:––")
    #expect(Format.duration(.infinity) == "–:––")
    #expect(Format.duration(1e300) == "–:––")
}

@Test func compactCounts() {
    #expect(Format.count(999, locale: us) == "999")
    #expect(Format.count(1234, locale: us) == "1.2K")
    #expect(Format.count(12_345, locale: us) == "12K")
    #expect(Format.count(1_500_000, locale: us) == "1.5M")
}

@Test func relativeDates() {
    #expect(Format.relative(t0 - 3 * 3600, now: t0, locale: us) == "3 hours ago")
    #expect(Format.relative(t0 + 300, now: t0, locale: us) == "in 5 minutes")
}

@Test func fileSizesAndSpokenDurations() {
    #expect(Format.fileSize(12_345_678, locale: us) == "12.3 MB")
    #expect(Format.spokenDuration(3723, locale: us) == "1 hour, 2 minutes, 3 seconds")
    #expect(Format.spokenDuration(120, locale: us) == "2 minutes")
    #expect(Format.spokenDuration(0, locale: us) == "0 seconds")
    #expect(Format.spokenDuration(.nan, locale: us) == nil)
}
