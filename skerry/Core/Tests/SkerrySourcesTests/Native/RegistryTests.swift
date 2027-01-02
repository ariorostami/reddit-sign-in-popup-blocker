import Foundation
import Testing
import SkerryModel
@testable import SkerrySources

@Suite struct RegistryTests {
    @Test func resolveTriesEachSource() async throws {
        let server = FakeServer(["api.media.ccc.de/public/events/talk": #"{"guid":"g","title":"Talk"}"#])
        await server.on("archive.org/metadata/broken", status: 500)
        let r = SourceRegistry([PodcastSource(http: server), ArchiveSource(http: server), CCCSource(http: server),
                                PeerTubeSource(http: server, enabledHosts: { [] })])
        #expect(try await r.resolve(url("https://media.ccc.de/v/talk")) == .media(MediaRef(.ccc, id: "g"), startAt: nil))
        #expect(try await r.resolve(url("https://framatube.org/c/harbour")) == .channel(ChannelRef(.peertube, host: "framatube.org", id: "harbour")))
        #expect(try await r.resolve(url("https://example.org/")) == nil)
        await #expect(throws: SourceError.http(500)) { _ = try await r.resolve(url("https://archive.org/details/broken")) }
    }

    @Test func lookup() throws {
        let r = SourceRegistry([CCCSource(http: FakeServer())])
        #expect(r[.ccc]?.id == .ccc && r[.youtube] == nil)
        #expect(try r.source(.ccc).id == .ccc)
        #expect(throws: SourceError.unsupported) { try r.source(.youtube) }
    }
}
