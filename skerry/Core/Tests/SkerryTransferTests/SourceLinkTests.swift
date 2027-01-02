import Foundation
import SkerryModel
import Testing
@testable import SkerryTransfer

@Suite struct SourceLinkTests {
    static let channelID = "UCtidepool0123456789_-AB"

    @Test(arguments: [
        "https://www.youtube.com/watch?v=Ab3_xY-90zQ&t=90", "https://youtu.be/Ab3_xY-90zQ?si=abc", "http://m.youtube.com/shorts/Ab3_xY-90zQ",
        "https://music.youtube.com/watch?list=PL1&v=Ab3_xY-90zQ", "https://www.youtube-nocookie.com/embed/Ab3_xY-90zQ", "https://youtube.com/live/Ab3_xY-90zQ",
    ]) func youTubeVideos(_ string: String) {
        #expect(SourceLinks.youTubeVideo(string) == MediaRef(.youtube, id: "Ab3_xY-90zQ"))
    }

    @Test(arguments: [
        "https://www.youtube.com/watch?v=short", "https://example.org/watch?v=Ab3_xY-90zQ", "https://youtu.be/", "", "not a url",
        "https://www.youtube.com/playlist?list=PL1", "ftp://youtu.be/Ab3_xY-90zQ", "https://notyoutube.com/watch?v=Ab3_xY-90zQ",
    ]) func notYouTubeVideos(_ string: String) {
        #expect(SourceLinks.youTubeVideo(string) == nil)
    }

    @Test func youTubeChannels() {
        let expected = ChannelRef(.youtube, id: Self.channelID)
        #expect(SourceLinks.youTubeChannel("http://www.youtube.com/channel/\(Self.channelID)") == expected)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/channel/\(Self.channelID)/videos") == expected)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/feeds/videos.xml?channel_id=\(Self.channelID)") == expected)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/feeds/videos.xml?playlist_id=UULF\(Self.channelID.dropFirst(2))") == expected)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/feeds/videos.xml?playlist_id=UU\(Self.channelID.dropFirst(2))") == expected)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/@tidepool") == nil)
        #expect(SourceLinks.youTubeChannel("https://www.youtube.com/channel/UCshort") == nil)
    }

    @Test func peerTube() {
        let uuid = "23d6717f-0cce-4288-ac48-caf75dd47692"
        let expected = MediaRef(.peertube, host: "tube.example.org", id: uuid)
        #expect(SourceLinks.peerTubeVideo("https://Tube.Example.org/videos/watch/\(uuid.uppercased())") == expected)
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/w/5qF1kLp71wZJ4sLqhYEAkd") == expected)
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/videos/embed/\(uuid)") == expected)
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/w/p/5qF1kLp71wZJ4sLqhYEAkd") == nil)
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/w/0OIl") == nil)
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/w/ZZZZZZZZZZZZZZZZZZZZZZ") == nil) // more than 128 bits
        #expect(SourceLinks.peerTubeVideo("https://tube.example.org/w/111111f1VHL46CkVnr7KeU")?.id == "00000000-0cce-4288-ac48-caf75dd47692")

        let channel = ChannelRef(.peertube, host: "tube.example.org", id: "harbour_films")
        #expect(SourceLinks.peerTubeChannel("https://tube.example.org/video-channels/harbour_films") == channel)
        #expect(SourceLinks.peerTubeChannel("https://tube.example.org/c/harbour_films/videos") == channel)
        #expect(SourceLinks.peerTubeChannel("https://other.example.net/c/harbour_films@tube.example.org") == channel)
        #expect(SourceLinks.peerTubeChannel("https://tube.example.org/accounts/harbour") == nil)
        // "|" separates the parts of a stored key, so it must not get into a host.
        #expect(SourceLinks.peerTubeChannel("https://tube.example.org/c/a@other.example%7Cb") == nil)
    }

    @Test func ccc() {
        #expect(SourceLinks.cccEvent("https://media.ccc.de/v/demo2026-7-open_harbours") == MediaRef(.ccc, id: "demo2026-7-open_harbours"))
        #expect(SourceLinks.cccEvent("https://api.media.ccc.de/public/events/0c5f1f0e-1111-5222-8333-944444444444") == MediaRef(.ccc, id: "0c5f1f0e-1111-5222-8333-944444444444"))
        #expect(SourceLinks.cccConference("https://media.ccc.de/c/demo2026") == ChannelRef(.ccc, id: "demo2026"))
        #expect(SourceLinks.cccConference("https://api.media.ccc.de/public/conferences/demo2026") == ChannelRef(.ccc, id: "demo2026"))
        #expect(SourceLinks.cccConference("https://example.org/c/demo2026") == nil)
    }
}
