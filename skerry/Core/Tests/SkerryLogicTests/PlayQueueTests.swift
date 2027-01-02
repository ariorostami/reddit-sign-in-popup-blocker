import Foundation
import Testing
import SkerryModel
@testable import SkerryLogic

private func queue(_ n: Int = 5, at index: Int = 0) -> PlayQueue {
    PlayQueue((0..<n).map { item("\($0)") }, startingAt: index)
}
private extension PlayQueue {
    var ids: String { entries.map(\.item.ref.id).joined() }
    var now: String? { current?.item.ref.id }
}

@Test func emptyQueue() {
    var q = PlayQueue()
    #expect(q.current == nil && q.currentIndex == nil && q.upNext == nil)
    #expect(q.skipToNext() == nil)
    #expect(q.advanceAfterFinish() == nil)
    #expect(q.skipToPrevious() == nil)
    q.setShuffled(true); q.setShuffled(false); q.clearUpcoming()
    #expect(q.entries.isEmpty)
    #expect(PlayQueue([], startingAt: 3).current == nil)
}

@Test func startIndexIsClamped() {
    #expect(queue(3, at: 9).now == "2")
    #expect(queue(3, at: -1).now == "0")
}

@Test func nextAndPreviousStopAtTheEnds() {
    var q = queue(3)
    #expect(q.skipToPrevious() == nil)
    #expect(q.now == "0")
    #expect(q.upNext?.item.ref.id == "1")
    #expect(q.skipToNext()?.item.ref.id == "1")
    #expect(q.advanceAfterFinish()?.item.ref.id == "2")
    #expect(q.upNext == nil)
    #expect(q.advanceAfterFinish() == nil)
    #expect(q.now == "2")
    #expect(q.skipToPrevious()?.item.ref.id == "1")
}

@Test func repeatModes() {
    var q = queue(2, at: 1)
    q.repeatMode = .all
    #expect(q.upNext?.item.ref.id == "0")
    #expect(q.skipToNext()?.item.ref.id == "0")
    #expect(q.skipToPrevious()?.item.ref.id == "1")
    #expect(q.advanceAfterFinish()?.item.ref.id == "0")
    q.repeatMode = .one
    #expect(q.upNext?.item.ref.id == "0")
    #expect(q.advanceAfterFinish()?.item.ref.id == "0")
    #expect(q.skipToNext()?.item.ref.id == "1") // the person asked to move on
    #expect(q.skipToNext() == nil)
    var single = queue(1)
    single.repeatMode = .all
    #expect(single.advanceAfterFinish()?.item.ref.id == "0")
}

@Test func duplicatesKeepTheirOwnIdentity() {
    var q = PlayQueue([item("a"), item("a"), item("a")], startingAt: 1)
    #expect(Set(q.entries.map(\.id)).count == 3)
    let middle = q.current?.id
    q.remove(q.entries[0].id)
    #expect(q.entries.count == 2 && q.current?.id == middle && q.currentIndex == 0)
}

@Test func insertNextKeepsGivenOrder() {
    var q = queue(3)
    q.insertNext([item("x"), item("y")])
    #expect(q.ids == "0xy12")
    q.insertNext([item("z")])
    #expect(q.ids == "0zxy12")
    q.append([item("e")])
    #expect(q.ids == "0zxy12e")
    #expect(q.now == "0")
}

@Test func addingToAnEmptyQueueWaitsForNext() {
    var q = PlayQueue()
    q.insertNext([item("a"), item("b")])
    #expect(q.current == nil && q.upcoming.count == 2)
    #expect(q.skipToNext()?.item.ref.id == "a")
}

@Test func moveMatchesListSemantics() {
    var q = queue(5, at: 2)
    q.move(fromOffsets: [0], toOffset: 3)
    #expect(q.ids == "12034" && q.now == "2")
    q.move(fromOffsets: [3, 4], toOffset: 0)
    #expect(q.ids == "34120" && q.now == "2")
    q.move(fromOffsets: [0, 2], toOffset: 5)
    #expect(q.ids == "42031")
    q.move(fromOffsets: [1], toOffset: 1)
    #expect(q.ids == "42031")
    q.move(fromOffsets: [99], toOffset: 0)
    #expect(q.ids == "42031")
    q.move(fromOffsets: [0], toOffset: 99)
    #expect(q.ids == "20314")
}

@Test func moveUpcomingIsRelativeToTheCurrentItem() {
    var q = queue(5, at: 1)
    q.moveUpcoming(fromOffsets: [2], toOffset: 0)
    #expect(q.ids == "01423" && q.now == "1")
}

@Test func removeCurrentMovesToTheFollowingItem() {
    var q = queue(3, at: 1)
    q.remove(q.entries[1].id)
    #expect(q.ids == "02" && q.now == "2")
    q.remove(q.entries[1].id) // was last
    #expect(q.ids == "0" && q.current == nil)
    q.remove(UUID())
    #expect(q.ids == "0")
    q = queue(2, at: 1)
    q.repeatMode = .all
    q.remove(q.entries[1].id)
    #expect(q.now == "0")
    q.remove(q.entries[0].id)
    #expect(q.current == nil && q.entries.isEmpty)
}

@Test func removeOthersKeepsCurrent() {
    var q = queue(3, at: 1)
    q.remove(q.entries[0].id); q.remove(q.entries[1].id)
    #expect(q.ids == "1" && q.now == "1")
}

@Test func clearUpcomingAndJump() {
    var q = queue(5, at: 1)
    #expect(q.jump(to: UUID()) == nil && q.now == "1")
    #expect(q.jump(to: q.entries[3].id)?.item.ref.id == "3")
    #expect(q.history.count == 3 && q.upcoming.count == 1)
    q.clearUpcoming()
    #expect(q.ids == "0123" && q.now == "3")
}

@Test func shuffleKeepsCurrentFirstAndRestoresOrder() {
    var q = queue(8, at: 3)
    var rng = SeededGenerator(7)
    q.setShuffled(true, using: &rng)
    #expect(q.isShuffled && q.now == "3" && q.currentIndex == 0)
    #expect(q.ids != "30124567" && Set(q.ids) == Set("01234567"))
    let before = q
    q.setShuffled(true, using: &rng) // no change when already on
    #expect(q == before)
    q.skipToNext()
    let playing = q.now
    q.setShuffled(false)
    #expect(q.ids == "01234567" && q.now == playing && !q.isShuffled)
}

@Test func editsWhileShuffledSurviveTurningItOff() {
    var q = queue(4, at: 1)
    var rng = SeededGenerator(3)
    q.setShuffled(true, using: &rng)
    q.insertNext([item("x"), item("y")])
    #expect(q.ids.hasPrefix("1xy"))
    q.append([item("z")])
    #expect(q.ids.hasSuffix("z"))
    if let two = q.entries.first(where: { $0.item.ref.id == "2" }) { q.remove(two.id) }
    q.setShuffled(false)
    #expect(q.ids == "01xy3z" && q.now == "1")
}

@Test func clearUpcomingWhileShuffled() {
    var q = queue(5, at: 2)
    var rng = SeededGenerator(1)
    q.setShuffled(true, using: &rng)
    q.skipToNext()
    let kept = Set(q.ids.prefix(2))
    q.clearUpcoming()
    q.setShuffled(false)
    #expect(Set(q.ids) == kept && q.entries.count == 2)
}

@Test func randomEditsKeepTheQueueConsistent() {
    var rng = SeededGenerator(99)
    var q = PlayQueue()
    for step in 0..<3000 {
        let pick = q.entries.randomElement(using: &rng)?.id ?? UUID()
        let before = q.current?.id
        switch Int.random(in: 0..<10, using: &rng) {
        case 0: q.append([item("s\(step)")])
        case 1: q.insertNext([item("s\(step)"), item("t\(step)")])
        case 2, 3: q.remove(pick); if pick != before { #expect(q.current?.id == before) }
        case 4: q.skipToNext()
        case 5: q.skipToPrevious()
        case 6: q.setShuffled(Bool.random(using: &rng), using: &rng); #expect(q.current?.id == before)
        case 7:
            let n = q.entries.count
            if n > 0 { q.move(fromOffsets: [Int.random(in: 0..<n, using: &rng)], toOffset: Int.random(in: 0...n, using: &rng)) }
            #expect(q.current?.id == before)
        case 8: q.jump(to: pick)
        default: q.repeatMode = PlayQueue.Repeat.allCases.randomElement(using: &rng) ?? .off
        }
        #expect(Set(q.entries.map(\.id)).count == q.entries.count)
        #expect(q.current == nil || q.currentIndex != nil)
        #expect(q.history.count + q.upcoming.count + (q.current == nil ? 0 : 1) == q.entries.count)
    }
    let all = Set(q.entries.map(\.id))
    q.setShuffled(false)
    #expect(Set(q.entries.map(\.id)) == all)
}

@Test func relatedItemsFollowTheRules() {
    var q = PlayQueue([item("a")])
    let related = [item("a"), item("seen"), item("long", duration: 4000), item("unknown", duration: nil),
                   item("bad", sensitive: true), item("soon", kind: .upcoming), item("good"), item("also")]
    let added = q.enqueueRelated(from: related, maxDuration: 600, recentlyPlayed: [item("seen").ref])
    #expect(added?.item.ref.id == "good")
    #expect(q.ids == "agood" && q.now == "a")
    #expect(q.enqueueRelated(from: related, maxDuration: nil, recentlyPlayed: []) == nil) // something is already next
    q.skipToNext()
    #expect(q.enqueueRelated(from: related, maxDuration: nil, recentlyPlayed: [])?.item.ref.id == "seen")
    q.skipToNext()
    q.repeatMode = .all
    #expect(q.enqueueRelated(from: related, maxDuration: nil, recentlyPlayed: []) == nil)
    var none = PlayQueue([item("a")])
    #expect(none.enqueueRelated(from: [item("a")], maxDuration: nil, recentlyPlayed: []) == nil)
}

@Test func queueRoundTripsWhileShuffled() throws {
    var q = queue(6, at: 2)
    q.repeatMode = .all
    var rng = SeededGenerator(5)
    q.setShuffled(true, using: &rng)
    var back = try JSONDecoder().decode(PlayQueue.self, from: JSONEncoder().encode(q))
    #expect(back == q)
    back.setShuffled(false)
    #expect(back.ids == "012345")
}

@Test func damagedSavedQueueIsRepaired() throws {
    var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(queue(2))) as? [String: Any])
    object["currentID"] = UUID().uuidString
    object["originalOrder"] = [UUID().uuidString]
    let q = try JSONDecoder().decode(PlayQueue.self, from: JSONSerialization.data(withJSONObject: object))
    #expect(q.ids == "01" && q.current == nil && !q.isShuffled)
}

@Test func savedQueueWithRepeatedIDsDoesNotCrash() throws {
    let e = PlayQueue.Entry(item: item("a"))
    let entry = String(decoding: try JSONEncoder().encode(e), as: UTF8.self)
    let json = "{\"entries\":[\(entry),\(entry)],\"repeatMode\":\"off\",\"originalOrder\":[\"\(e.id)\",\"\(e.id)\"]}"
    var q = try JSONDecoder().decode(PlayQueue.self, from: Data(json.utf8))
    q.setShuffled(true); q.setShuffled(false)
    #expect(q.ids == "a")
}
