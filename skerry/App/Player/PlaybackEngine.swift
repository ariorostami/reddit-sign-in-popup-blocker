import SkerryLogic
import SkerryModel
import UIKit

/// What an engine is asked to play.
struct PlaybackRequest: Equatable {
    enum Media: Equatable {
        /// `maxHeight` limits adaptive streams only. `showsVideo` false means listening.
        case stream(URL, maxHeight: Int?, showsVideo: Bool)
        case youTube(videoID: String)
    }
    var media: Media
    var startAt: Double = 0
    var autoplay = true
    var rate = 1.0
    var preservesPitch = true
    /// BCP 47, to have YouTube switch captions on.
    var captionLanguage: String?
}

enum PlaybackEvent: Equatable {
    case playing, paused
    case buffering(Bool)
    case time(Double, duration: Double?)
    case rate(Double)
    /// Speeds the player accepts. Empty means the speed cannot be changed.
    case rates([Double])
    case ended
    case failed(PlaybackFailure)
    /// The system or YouTube refused to start without a tap.
    case needsTap
    case pictureInPicture(Bool)
    case pictureInPicturePossible(Bool)
    /// The user tapped the button that returns from Picture in Picture.
    case restoreInterface
}

struct PlaybackFailure: Equatable {
    var text: ErrorText
    /// The video may still play on YouTube itself.
    var offersYouTube = false
}

/// One way to play media. `PlayerModel` is the only user; the two engines never run at the same time.
@MainActor
protocol PlaybackEngine: AnyObject {
    /// The picture. There is one per engine, and it moves to whichever `PlayerSurface` is on screen.
    var surface: UIView { get }
    var onEvent: ((PlaybackEvent) -> Void)? { get set }
    func load(_ request: PlaybackRequest)
    func play()
    func pause()
    /// `isFinal` is false while the user is still dragging.
    func seek(to seconds: Double, isFinal: Bool)
    func setRate(_ rate: Double)
    /// 0...1, for the sleep timer's fade. The YouTube player has no volume for apps, so it ignores this.
    func setVolume(_ volume: Double)
    func setMuted(_ muted: Bool)
    /// Stops and lets go of the media.
    func stop()
    /// The picture is no longer in any window.
    func surfaceDisappeared()
    func appBecameActive()
    func appEnteredBackground()
}
