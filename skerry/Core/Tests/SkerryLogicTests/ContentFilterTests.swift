import Foundation
import Testing
import SkerryModel
@testable import SkerryLogic

private func keywords(_ patterns: String..., scopes: Set<FilterScope> = Set(FilterScope.allCases)) -> ContentFilter {
    ContentFilter(FilterRules(keywords: patterns.map { KeywordRule($0, scopes: scopes) }))
}

@Test func sensitiveItemsAreAlwaysHidden() {
    let filter = ContentFilter(FilterRules())
    for scope in FilterScope.allCases {
        #expect(filter.explain(item("a", sensitive: true), in: scope) == .sensitive)
        #expect(filter.apply([item("a", sensitive: true), item("b")], in: scope).map(\.ref.id) == ["b"])
    }
    #expect(filter.apply([SearchResult.media(item("a", sensitive: true))]).isEmpty)
}

@Test func keywordsIgnoreCaseAndAccents() {
    let filter = keywords("cafe")
    #expect(filter.explain(item("1", "Le CAFÉ du port"), in: .feed) == .keyword("cafe"))
    #expect(keywords("CAFÉ").explain(item("1", "a cafe again"), in: .feed) == .keyword("CAFÉ"))
    #expect(filter.explain(item("1", "Le thé du port"), in: .feed) == nil)
}

@Test func keywordsAlsoMatchTheChannelName() {
    #expect(keywords("light").explain(item("1", "Fog"), in: .search) == .keyword("light"))
}

@Test func keywordFields() {
    func filter(_ field: KeywordRule.Field) -> ContentFilter { ContentFilter(FilterRules(keywords: [KeywordRule("light", fields: [field])])) }
    let byTitle = item("1", "Light on the water", name: "Reef"), byChannel = item("2", "Fog", name: "Harbour Light")
    #expect(filter(.title).apply([byTitle, byChannel], in: .feed).map(\.ref.id) == ["2"])
    #expect(filter(.channel).apply([byTitle, byChannel], in: .feed).map(\.ref.id) == ["1"])
    #expect(filter(.title).explain(comment("3", "light")) == nil)
    #expect(filter(.comment).explain(comment("3", "light")) == .keyword("light"))
}

@Test func blankKeywordsMatchNothing() {
    #expect(keywords("", "   ", "//").explain(item("1"), in: .feed) == nil)
}

@Test func regexKeywords() {
    let filter = keywords("/^ep\\. \\d+/")
    #expect(filter.explain(item("1", "EP. 42 Fog"), in: .feed) == .keyword("/^ep\\. \\d+/"))
    #expect(filter.explain(item("1", "About ep. 42"), in: .feed) == nil)
    #expect(filter.invalidPatterns.isEmpty)
}

@Test func invalidRegexIsReportedAndOthersStillWork() {
    let filter = keywords("/(fog/", "tide")
    #expect(filter.invalidPatterns == ["/(fog/"])
    #expect(filter.explain(item("1", "Tide"), in: .feed) == .keyword("tide"))
    #expect(!ContentFilter.isValidPattern("/(fog/"))
    #expect(ContentFilter.isValidPattern("/fog/"))
    #expect(ContentFilter.isValidPattern("(fog"))
}

@Test func slowRegexIsStoppedAndReported() {
    let filter = keywords("/(a+)+$/")
    let bad = item("1", String(repeating: "a", count: 60) + "!")
    let start = Date()
    #expect(filter.apply(Array(repeating: bad, count: 200), in: .feed).count == 200)
    #expect(Date().timeIntervalSince(start) < 2)
    #expect(filter.slowPatterns == ["/(a+)+$/"])
}

@Test func regexOnlyReadsTheStartOfVeryLongText() {
    let long = String(repeating: "x", count: 5000) + "fog"
    #expect(keywords("/fog/").explain(item("1", long), in: .feed) == nil)
}

@Test func keywordScopes() {
    let filter = keywords("tide", scopes: [.feed])
    #expect(filter.explain(item("1"), in: .feed) != nil)
    #expect(filter.explain(item("1"), in: .search) == nil)
}

@Test func blockedChannelsAreHiddenEverywhere() {
    let filter = ContentFilter(FilterRules(blockedChannels: [ChannelRef(.peertube, host: "video.example", id: "harbour")]))
    for scope in FilterScope.allCases { #expect(filter.explain(item("1"), in: scope) == .blockedChannel("Harbour Light")) }
    #expect(filter.explain(item("1", channel: "other"), in: .feed) == nil)
    #expect(filter.explain(item("1", channel: nil), in: .feed) == nil)
    let results: [SearchResult] = [
        .channel(ChannelInfo(summary: ChannelSummary(ref: ChannelRef(.peertube, host: "video.example", id: "harbour"), name: "Harbour Light"))),
        .channel(ChannelInfo(summary: ChannelSummary(ref: ChannelRef(.peertube, host: "video.example", id: "reef"), name: "Reef")))]
    #expect(filter.apply(results).map(\.id) == ["c:peertube|video.example|reef"])
    #expect(keywords("reef").apply(results).count == 1)
}

@Test func hiddenKindsRespectScope() {
    let filter = ContentFilter(FilterRules(hide: HideOptions(shorts: [.feed], upcoming: [.search], live: [.trending], watched: [.feed])))
    #expect(filter.explain(item("1", kind: .short), in: .feed) == .short)
    #expect(filter.explain(item("1", kind: .short), in: .channel) == nil)
    #expect(filter.explain(item("1", kind: .upcoming), in: .search) == .upcoming)
    #expect(filter.explain(item("1", kind: .live), in: .trending) == .live)
    #expect(filter.explain(item("1"), in: .feed) { $0.id == "1" } == .watched)
    #expect(filter.explain(item("1"), in: .search) { _ in true } == nil)
    #expect(filter.apply([item("1"), item("2")], in: .feed) { $0.id == "1" }.map(\.ref.id) == ["2"])
}

@Test func commentRules() {
    let filter = ContentFilter(FilterRules(keywords: [KeywordRule("spam", scopes: [.comments]), KeywordRule("tide", scopes: [.feed])],
                                           blockedAuthorIDs: ["bo@video.example"], minimumCommentLikes: 2))
    #expect(filter.explain(comment("1", "Buy SPAM", likes: 9)) == .keyword("spam"))
    #expect(filter.explain(comment("2", "hi", author: "Bo", likes: 9)) == .blockedAuthor("Bo"))
    #expect(filter.explain(comment("3", "hi", likes: 1)) == .tooFewLikes)
    #expect(filter.explain(comment("4", "tide", likes: nil)) == nil) // like count unknown
    #expect(filter.apply([comment("1", "spam"), comment("5", "fine", likes: 2)]).map(\.id) == ["5"])
    let byName = ContentFilter(FilterRules(keywords: [KeywordRule("bot", scopes: [.comments])]))
    #expect(byName.explain(comment("6", "hi", author: "PromoBot")) == .keyword("bot"))
}

@Test func filterRulesRoundTrip() throws {
    let rules = FilterRules(keywords: [KeywordRule("/x/", scopes: [.feed])], blockedChannels: [ChannelRef(.ccc, id: "c1")],
                            blockedAuthorIDs: ["a"], hide: HideOptions(shorts: [.feed]), minimumCommentLikes: 3)
    #expect(try JSONDecoder().decode(FilterRules.self, from: JSONEncoder().encode(rules)) == rules)
}
