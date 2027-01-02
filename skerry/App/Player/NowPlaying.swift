import MediaPlayer
import UIKit

/// The lock screen, Control Center and headset buttons, for natively played media only.
@MainActor
final class NowPlaying {
    enum Command: Sendable { case play, pause, toggle, next, previous, skip(Double), seek(Double), rate(Double) }

    struct Info: Equatable {
        var title = "", channel = ""
        var duration: Double?
        var position = 0.0, rate = 1.0
        var isPlaying = false, isAudio = false
    }

    var onCommand: ((Command) -> Void)?
    private var targets: [(MPRemoteCommand, Any)] = []
    private var artwork: MPMediaItemArtwork?
    private var info = Info()

    /// Takes over the lock screen. `skipsItems` shows previous and next buttons instead of jumps in time.
    func activate(skipsItems: Bool, step: Int) {
        deactivate()
        let center = MPRemoteCommandCenter.shared()
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .toggle }
        add(center.changePlaybackPositionCommand) { ($0 as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) } }
        center.changePlaybackRateCommand.supportedPlaybackRates = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
        add(center.changePlaybackRateCommand) { ($0 as? MPChangePlaybackRateCommandEvent).map { .rate(Double($0.playbackRate)) } }
        if skipsItems {
            add(center.nextTrackCommand) { _ in .next }
            add(center.previousTrackCommand) { _ in .previous }
        } else {
            for (command, sign) in [(center.skipForwardCommand, 1.0), (center.skipBackwardCommand, -1.0)] {
                command.preferredIntervals = [NSNumber(value: step)]
                add(command) { ($0 as? MPSkipIntervalCommandEvent).map { .skip($0.interval * sign) } }
            }
        }
    }

    func deactivate() {
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets = []
        artwork = nil
        info = Info()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func update(_ new: Info) {
        guard !targets.isEmpty, new != info else { return }
        info = new
        publish()
    }

    func setArtwork(_ image: UIImage?) {
        guard !targets.isEmpty else { return }
        artwork = image.map(Self.artwork)
        publish()
    }

    private func publish() {
        var d: [String: Any] = [
            MPMediaItemPropertyTitle: info.title, MPMediaItemPropertyArtist: info.channel,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.position,
            MPNowPlayingInfoPropertyPlaybackRate: info.isPlaying ? info.rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: info.rate,
            MPNowPlayingInfoPropertyMediaType: (info.isAudio ? MPNowPlayingInfoMediaType.audio : .video).rawValue,
        ]
        if let duration = info.duration { d[MPMediaItemPropertyPlaybackDuration] = duration } else { d[MPNowPlayingInfoPropertyIsLiveStream] = true }
        if let artwork { d[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = d
    }

    private func add(_ command: MPRemoteCommand, _ make: @escaping @Sendable (MPRemoteCommandEvent) -> Command?) {
        command.isEnabled = true
        targets.append((command, Self.register(command, make) { [weak self] command in
            Task { @MainActor in self?.onCommand?(command) }
        }))
    }

    /// The system does not promise to call handlers on the main thread, so they are made outside the main actor and hop to it.
    nonisolated private static func register(_ command: MPRemoteCommand, _ make: @escaping @Sendable (MPRemoteCommandEvent) -> Command?,
                                             _ send: @escaping @Sendable (Command) -> Void) -> Any {
        command.addTarget { event in
            guard let command = make(event) else { return .commandFailed }
            send(command)
            return .success
        }
    }

    /// The system asks for the image on a thread of its own.
    nonisolated private static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { @Sendable _ in image }
    }
}
