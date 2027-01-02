import Foundation
import SkerryModel

/// The service numbers NewPipe and PipePipe store beside every address.
struct NewPipeService {
    enum Outcome<Value> {
        case found(Value)
        /// Belongs to a known source, but needs a request to identify.
        case link(URL)
        case skip(String)
    }

    /// Names of the plugins in a PipePipe backup, by service number.
    var pluginNames: [Int: String] = [:]

    func channel(service: Int, url: String?) -> Outcome<ChannelRef> {
        let url = url ?? ""
        switch service {
        case 0:
            if let ref = SourceLinks.youTubeChannel(url) { return .found(ref) }
            if let link = SourceLinks.youTubeNamedChannel(url) { return .link(link) }
            return .skip("YouTube channels with an address that can't be read")
        case 2:
            if let ref = SourceLinks.cccConference(url) { return .found(ref) }
            return .skip("media.ccc.de channels with an address that can't be read")
        case 3:
            if let ref = SourceLinks.peerTubeChannel(url) { return .found(ref) }
            if SourceLinks.isPeerTubeAccount(url) { return .skip("PeerTube accounts can't be followed, only their channels") }
            return .skip("PeerTube channels with an address that can't be read")
        default:
            return .skip(name(of: service).map { "\($0) channels are not supported" } ?? "Channels from service number \(service) are not supported")
        }
    }

    func item(service: Int, url: String?) -> Outcome<MediaRef> {
        let url = url ?? ""
        let ref: MediaRef?
        switch service {
        case 0: ref = SourceLinks.youTubeVideo(url)
        case 2: ref = SourceLinks.cccEvent(url)
        case 3: ref = SourceLinks.peerTubeVideo(url)
        default:
            return .skip(name(of: service).map { "\($0) items are not supported" } ?? "Items from service number \(service) are not supported")
        }
        if let ref { return .found(ref) }
        return .skip("\(name(of: service) ?? "") items with an address that can't be read")
    }

    private func name(of service: Int) -> String? {
        switch service {
        case 0: "YouTube"
        case 1: "SoundCloud"
        case 2: "media.ccc.de"
        case 3: "PeerTube"
        case 4: "Bandcamp"
        case 5: "BiliBili"
        case 6: "NicoNico"
        default: pluginNames[service].nonBlank
        }
    }
}
