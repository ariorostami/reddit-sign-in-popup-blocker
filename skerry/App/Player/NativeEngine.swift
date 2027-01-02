import AVKit
import SkerryLogic
import SkerryModel
import UIKit

/// Plays PeerTube, media.ccc.de, podcasts, the Internet Archive and the user's files with AVPlayer.
@MainActor
final class NativeEngine: NSObject, PlaybackEngine {
    private final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        // Guaranteed by `layerClass`.
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    var surface: UIView { layerView }
    var onEvent: ((PlaybackEvent) -> Void)?

    private let player = AVPlayer()
    private let layerView = LayerView()
    private var pip: AVPictureInPictureController?
    private var request: PlaybackRequest?
    private var playerObservations: [NSKeyValueObservation] = []
    private var pipObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var itemTokens: [any NSObjectProtocol] = []
    private var sessionTokens: [any NSObjectProtocol] = []
    private var timeObserver: Any?
    /// What the user wants, which differs from the player's state while it loads or after an interruption.
    private var wantsToPlay = false
    private var wasInterrupted = false
    /// Set until the item is ready for its first seek.
    private var pendingStart: Double?
    private var behavior = BackgroundBehavior.pip

    override init() {
        super.init()
        layerView.backgroundColor = .black
        layerView.isAccessibilityElement = false
        layerView.playerLayer.player = player
        layerView.playerLayer.videoGravity = .resizeAspect
        player.allowsExternalPlayback = true
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: layerView.playerLayer)
            pip?.delegate = self
            pipObservation = pip?.observe(\.isPictureInPicturePossible, options: [.initial]) { @Sendable [weak self] _, _ in
                Task { @MainActor in if let self { self.onEvent?(.pictureInPicturePossible(self.pip?.isPictureInPicturePossible ?? false)) } }
            }
        }
        setBackgroundBehavior(.pip)
        observePlayer()
        observeSession()
    }

    // MARK: PlaybackEngine

    func load(_ request: PlaybackRequest) {
        guard case .stream(let url, let maxHeight, let showsVideo) = request.media else { return }
        self.request = request
        wantsToPlay = request.autoplay
        pendingStart = request.startAt
        setCategory(showsVideo: showsVideo)

        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = request.preservesPitch ? .timeDomain : .varispeed
        if let maxHeight { item.preferredMaximumResolution = CGSize(width: Double(maxHeight) * 16 / 9, height: Double(maxHeight)) }
        // Nobody sees the picture while listening, so take the smallest variant.
        if !showsVideo { item.preferredPeakBitRate = 200_000 }
        observe(item)
        player.defaultRate = Float(request.rate)
        player.replaceCurrentItem(with: item)
        setBackgroundBehavior(behavior)
        onEvent?(.buffering(true))
    }

    func play() {
        wantsToPlay = true
        do { try AVAudioSession.sharedInstance().setActive(true) } catch {
            // Another app, usually a phone call, holds the audio. The user can try again afterwards.
            wantsToPlay = false
            onEvent?(.paused)
            return
        }
        if pendingStart == nil { player.play() }
    }

    func pause() {
        wantsToPlay = false
        player.pause()
        onEvent?(.paused)
    }

    func seek(to seconds: Double, isFinal: Bool) {
        if pendingStart != nil { pendingStart = seconds; return }
        // While dragging, the nearest key frame is good enough and much faster.
        let slack = isFinal ? CMTime(seconds: 0.1, preferredTimescale: 600) : CMTime(seconds: 2, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: slack, toleranceAfter: slack)
    }

    func setRate(_ rate: Double) {
        player.defaultRate = Float(rate)
        if player.timeControlStatus != .paused { player.rate = Float(rate) }
        onEvent?(.rate(rate))
    }

    func setVolume(_ volume: Double) { player.volume = Float(volume) }
    func setMuted(_ muted: Bool) { player.isMuted = muted }

    func stop() {
        wantsToPlay = false
        request = nil
        pendingStart = nil
        pip?.stopPictureInPicture()
        player.pause()
        player.replaceCurrentItem(with: nil)
        forgetItem()
        // Lets music from other apps come back.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func surfaceDisappeared() {}
    func appBecameActive() {}
    func appEnteredBackground() {}

    // MARK: Only here

    /// What happens to a video when the app leaves the screen. Sound-only items always go on.
    /// The layer stays attached in every case: taking it away races with the system starting Picture in Picture.
    func setBackgroundBehavior(_ new: BackgroundBehavior) {
        behavior = new
        let isListening = if case .stream(_, _, showsVideo: false) = request?.media { true } else { false }
        pip?.canStartPictureInPictureAutomaticallyFromInline = new == .pip && !isListening
        player.audiovisualBackgroundPlaybackPolicy = new == .stop && !isListening ? .pauses : .continuesIfPossible
    }

    func setPreservesPitch(_ on: Bool) { player.currentItem?.audioTimePitchAlgorithm = on ? .timeDomain : .varispeed }

    /// Fills the screen and crops, instead of showing bars.
    var fillsSurface: Bool {
        get { layerView.playerLayer.videoGravity == .resizeAspectFill }
        set { layerView.playerLayer.videoGravity = newValue ? .resizeAspectFill : .resizeAspect }
    }

    /// Higher than wide. False until the size is known.
    var isUpright: Bool { (player.currentItem?.presentationSize).map { $0.height > $0.width } ?? false }

    /// Only ever called for a tap on the button.
    func togglePictureInPicture() {
        guard let pip else { return }
        if pip.isPictureInPictureActive { pip.stopPictureInPicture() } else { pip.startPictureInPicture() }
    }

    // MARK: Audio session

    private func setCategory(showsVideo: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: showsVideo ? .moviePlayback : .default, policy: showsVideo ? .longFormVideo : .longFormAudio)
        } catch {
            // The long-form policies are refused on some routes. Plain playback always works.
            try? session.setCategory(.playback, mode: .default)
        }
    }

    private func observeSession() {
        let center = NotificationCenter.default
        sessionTokens = [
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = AVAudioSession.InterruptionOptions(rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                let resumes = options.contains(.shouldResume)
                MainActor.assumeIsolated { self?.interrupted(type, resumes: resumes) }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
                // Headphones were pulled out: don't go on through the speaker.
                guard reason == .oldDeviceUnavailable else { return }
                MainActor.assumeIsolated { self?.pause() }
            },
            center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reloadAfterReset() }
            },
        ]
    }

    private func interrupted(_ type: AVAudioSession.InterruptionType?, resumes: Bool) {
        switch type {
        case .began:
            wasInterrupted = wantsToPlay
            pause()
        case .ended:
            if wasInterrupted, resumes { play() }
            wasInterrupted = false
        default: break
        }
    }

    private func reloadAfterReset() {
        guard var request else { return }
        request.startAt = player.currentTime().seconds.isFinite ? player.currentTime().seconds : request.startAt
        request.autoplay = false
        load(request)
    }

    // MARK: Watching the player

    private func observePlayer() {
        playerObservations = [
            player.observe(\.timeControlStatus) { @Sendable [weak self] _, _ in Task { @MainActor in self?.statusChanged() } },
        ]
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            let seconds = time.seconds
            MainActor.assumeIsolated { self?.tick(seconds) }
        }
    }

    private func observe(_ item: AVPlayerItem) {
        forgetItem()
        itemObservation = item.observe(\.status) { @Sendable [weak self] _, _ in Task { @MainActor in self?.itemStatusChanged() } }
        let center = NotificationCenter.default
        itemTokens = [
            center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.wantsToPlay = false
                    self?.onEvent?(.ended)
                }
            },
            center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { [weak self] note in
                let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
                MainActor.assumeIsolated { self?.fail(error) }
            },
        ]
    }

    private func forgetItem() {
        itemObservation = nil
        itemTokens.forEach(NotificationCenter.default.removeObserver)
        itemTokens = []
    }

    private func tick(_ seconds: Double) {
        guard pendingStart == nil, player.currentItem != nil, seconds.isFinite else { return }
        onEvent?(.time(max(seconds, 0), duration: length))
    }

    private var length: Double? {
        guard let seconds = player.currentItem?.duration.seconds, seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    private func statusChanged() {
        switch player.timeControlStatus {
        case .playing:
            onEvent?(.buffering(false))
            onEvent?(.playing)
        case .waitingToPlayAtSpecifiedRate: onEvent?(.buffering(true))
        case .paused: if pendingStart == nil { onEvent?(.paused) }
        @unknown default: break
        }
    }

    private func itemStatusChanged() {
        guard let item = player.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            guard let start = pendingStart else { return }
            onEvent?(.rates([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]))
            let target = start > 0 ? CMTime(seconds: start, preferredTimescale: 600) : .zero
            Task {
                // Starting only after the seek keeps the first seconds from being heard.
                if start > 0 { _ = await player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .positiveInfinity) }
                guard player.currentItem === item else { return }
                pendingStart = nil
                onEvent?(.time(start, duration: length))
                if wantsToPlay { play() } else {
                    onEvent?(.buffering(false))
                    onEvent?(.paused)
                }
            }
        case .failed: fail(item.error as NSError?)
        default: break
        }
    }

    private func fail(_ error: NSError?) {
        wantsToPlay = false
        let offline = error?.domain == NSURLErrorDomain && [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut].contains(error?.code)
        let text = offline ? ErrorText(SourceError.offline)
            : ErrorText(title: "This can't be played", message: error?.localizedDescription ?? "The file may be damaged or in a format iOS doesn't support.")
        onEvent?(.failed(PlaybackFailure(text: text)))
    }
}

// The system calls these on the main thread, which the protocol does not say.
extension NativeEngine: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) { onEvent?(.pictureInPicture(true)) }
    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { onEvent?(.pictureInPicture(false)) }
    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) { onEvent?(.pictureInPicture(false)) }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        onEvent?(.restoreInterface)
        completionHandler(true)
    }
}
