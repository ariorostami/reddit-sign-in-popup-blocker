import Testing
@testable import SkerryModel

@Test func refKeyRoundTrips() {
    let refs = [MediaRef(.peertube, host: "Framatube.org", id: "abc"), MediaRef(.youtube, id: "a|b"),
                .podcast(feed: "https://x.test/feed?a=1|2", guid: "g|1\nz")]
    for r in refs { #expect(MediaRef(key: r.key) == r) }
    #expect(refs[0].host == "framatube.org")
    #expect(refs[2].podcastParts?.feed == "https://x.test/feed?a=1|2")
    #expect(refs[2].podcastParts?.guid == "g|1\nz")
    #expect(MediaRef(key: "nope|x|y") == nil)
    #expect(MediaRef(key: "youtube||") == nil)
}
