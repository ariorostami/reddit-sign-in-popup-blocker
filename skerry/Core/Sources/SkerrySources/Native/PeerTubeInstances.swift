public struct PeerTubeInstance: Identifiable, Hashable, Sendable {
    public var name: String
    public var host: String
    public var summary: String
    public var id: String { host }
    public init(name: String, host: String, summary: String) {
        self.name = name; self.host = host; self.summary = summary
    }
}

/// The only PeerTube servers Skerry contacts (design rule 7).
///
/// NEEDS OWNER REVIEW before release: check each server's terms, moderation and sensitive-content policy,
/// that it is still online, and that the one-line descriptions are accurate.
public enum PeerTubeInstances {
    public static let all: [PeerTubeInstance] = [
        PeerTubeInstance(name: "Framatube", host: "framatube.org", summary: "Framasoft's own films and talks about free software and digital commons."),
        PeerTubeInstance(name: "TILvids", host: "tilvids.com", summary: "English-language educational and how-to videos."),
        PeerTubeInstance(name: "Blender Video", host: "video.blender.org", summary: "Blender open films, tutorials and conference talks."),
        PeerTubeInstance(name: "Diode Zone", host: "diode.zone", summary: "Electronics, hardware and maker projects."),
        PeerTubeInstance(name: "MakerTube", host: "makertube.net", summary: "Making, crafts, art and DIY."),
        PeerTubeInstance(name: "Spectra Video", host: "spectra.video", summary: "General community server with independent creators."),
    ]

    private static let hosts = Set(all.map(\.host))

    public static func isReviewed(_ host: String) -> Bool { hosts.contains(host.lowercased()) }
}
