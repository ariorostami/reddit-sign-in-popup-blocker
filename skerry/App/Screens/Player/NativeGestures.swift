import AVFoundation
import MediaPlayer
import SkerryLogic
import SwiftUI
import UIKit

/// The invisible layer over the picture that turns fingers into playback. Every gesture follows its own setting, and none is the only way to do something.
///
/// Anywhere: tap for the controls, double tap to jump, swipe sideways to seek, hold to speed up, pinch to fill.
/// Full screen: swipe up or down on the left for brightness, on the right for volume, and down in the middle to leave.
/// Otherwise: swipe down to shrink the player.
struct NativeGestures: UIViewRepresentable {
    var player: PlayerModel
    var chrome: NativeChrome
    var settings: GestureSettings
    var isImmersive: Bool

    func makeUIView(context: Context) -> NativeGestureView { NativeGestureView(player: player, chrome: chrome) }

    func updateUIView(_ view: NativeGestureView, context: Context) {
        view.settings = settings
        view.isImmersive = isImmersive
    }

    static func dismantleUIView(_ view: NativeGestureView, coordinator: ()) { view.stop() }
}

/// UIKit's recognizers, because SwiftUI cannot decide what a drag means before it begins.
final class NativeGestureView: UIView {
    private enum Pan { case seek(from: Double), brightness(from: Double), volume(from: Double), close }

    var settings = GestureSettings()
    var isImmersive = false { didSet { if isImmersive != oldValue { volume.attach(to: isImmersive ? self : nil) } } }

    private let player: PlayerModel
    private let chrome: NativeChrome
    private let volume = NativeVolume()
    private var panRecognizer: UIPanGestureRecognizer?
    private var pan: Pan?
    private var lastTap: (time: Date, side: Double)?
    private var pendingTap: Task<Void, Never>?
    /// Where a run of double taps started. Nil between runs.
    private var stepOrigin: Double?
    private var isHolding = false

    init(player: PlayerModel, chrome: NativeChrome) {
        self.player = player
        self.chrome = chrome
        super.init(frame: .zero)
        isAccessibilityElement = false
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(panned))
        panRecognizer.maximumNumberOfTouches = 1
        addGestureRecognizer(panRecognizer)
        self.panRecognizer = panRecognizer
        addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(held)))
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinched)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used: the view is only made in code.") }

    /// The view goes away, possibly in the middle of a gesture.
    func stop() {
        pendingTap?.cancel()
        volume.attach(to: nil)
        endHolding()
    }

    // MARK: Taps

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard !chrome.isLocked else { chrome.show(); return }
        let side: Double = recognizer.location(in: self).x < bounds.midX ? -1 : 1
        guard settings.doubleTapToSeek, canPlay else { chrome.toggle(); return }
        let now = Date.now
        // Once a run has begun, single taps keep it going.
        if let last = lastTap, last.side == side, now.timeIntervalSince(last.time) < (stepOrigin == nil ? 0.3 : 0.8) {
            pendingTap?.cancel()
            lastTap = (now, side)
            step(side)
            return
        }
        stepOrigin = nil
        lastTap = (now, side)
        pendingTap?.cancel()
        pendingTap = Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.3))
            if !Task.isCancelled { self?.chrome.toggle() }
        }
    }

    private func step(_ side: Double) {
        let origin = stepOrigin ?? player.position
        stepOrigin = origin
        if side < 0 { player.skipBackward() } else { player.skipForward() }
        // What really happened, which is less than a full step near either end.
        chrome.show(.step(side * abs(player.position - origin)))
    }

    private var canPlay: Bool { player.failure == nil && player.selectedStream != nil }

    // MARK: Drags

    /// Decides what a drag means, and lets it go when that is switched off.
    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard !chrome.isLocked else { return recognizer is UITapGestureRecognizer }
        switch recognizer {
        case is UILongPressGestureRecognizer: return settings.longPressToSpeedUp && player.isPlaying && !player.isLive
        case is UIPinchGestureRecognizer: return settings.pinchToFill && player.showsVideo
        case let recognizer as UIPanGestureRecognizer where recognizer === panRecognizer:
            pan = meaning(of: recognizer)
            return pan != nil
        default: return super.gestureRecognizerShouldBegin(recognizer)
        }
    }

    private func meaning(of recognizer: UIPanGestureRecognizer) -> Pan? {
        let speed = recognizer.velocity(in: self), place = recognizer.location(in: self)
        if abs(speed.x) > abs(speed.y) {
            guard settings.swipeToSeek, canPlay, !player.isLive, let duration = player.duration, duration > 0 else { return nil }
            return .seek(from: player.position)
        }
        if isImmersive {
            // The edges belong to the system: Control Centre, notifications and the Home Screen.
            guard place.y > 32, place.y < bounds.height - 32 else { return nil }
            if place.x < bounds.width / 3, settings.brightness, let screen { return .brightness(from: Double(screen.brightness)) }
            if place.x > bounds.width * 2 / 3, settings.volume, let level = volume.level { return .volume(from: level) }
        }
        return settings.swipeDownToClose && speed.y > 0 ? .close : nil
    }

    private var screen: UIScreen? { window?.windowScene?.screen }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        guard let pan else { return }
        let moved = recognizer.translation(in: self)
        switch recognizer.state {
        case .began, .changed: drag(pan, by: moved)
        default:
            if case .seek(let origin) = pan {
                chrome.endScrub(at: recognizer.state == .ended ? nil : origin, in: player)
                chrome.hideHint()
            }
            volume.isInUse = false
            self.pan = nil
        }
    }

    private func drag(_ pan: Pan, by moved: CGPoint) {
        /// The whole range takes a little less than the height of the picture.
        func level(from start: Double) -> Double { min(max(start - Double(moved.y / max(bounds.height * 0.75, 1)), 0), 1) }
        switch pan {
        case .seek(let origin):
            guard let duration = player.duration else { return }
            // Two minutes across the picture, or the whole of something shorter. For long ways there is the progress line.
            let span = min(duration, 120)
            let time = min(max(origin + Double(moved.x / max(bounds.width, 1)) * span, 0), duration)
            chrome.moveScrub(to: time, in: player)
            chrome.show(.seek(to: time, by: time - origin), stays: true)
        case .brightness(let start):
            let new = level(from: start)
            screen?.brightness = CGFloat(new)
            chrome.show(.brightness(new))
        case .volume(let start):
            let new = level(from: start)
            volume.isInUse = true
            volume.set(new)
            chrome.show(.volume(new))
        case .close:
            guard moved.y > 70 else { return }
            self.pan = nil
            if player.isFullscreen { player.setFullscreen(false) } else { player.minimize() }
        }
    }

    // MARK: Hold and pinch

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            isHolding = true
            player.setTemporaryRate(settings.longPressSpeed)
            chrome.show(.speed(settings.longPressSpeed), stays: true)
        case .ended, .cancelled, .failed: endHolding()
        default: break
        }
    }

    private func endHolding() {
        guard isHolding else { return }
        isHolding = false
        player.setTemporaryRate(nil)
        chrome.hideHint()
    }

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard recognizer.state == .changed else { return }
        let fills = recognizer.scale > 1.15 ? true : recognizer.scale < 0.87 ? false : player.fillsScreen
        guard fills != player.fillsScreen else { return }
        player.fillsScreen = fills
        recognizer.scale = 1
        chrome.show(.fills(fills))
    }
}

/// The device's volume. Apps may only change it through the system's own slider, so one is kept out of sight while the picture fills the screen.
/// Where the system offers no slider, as in the simulator, the swipe does nothing.
@MainActor
private final class NativeVolume {
    private var view: MPVolumeView?

    func attach(to parent: UIView?) {
        view?.removeFromSuperview()
        view = nil
        guard let parent else { return }
        let view = MPVolumeView(frame: CGRect(x: -400, y: -400, width: 100, height: 30))
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        parent.addSubview(view)
        self.view = view
    }

    /// While the slider counts as visible, the system leaves the volume display to the app. Otherwise the volume buttons show it as always.
    var isInUse = false { didSet { view?.isHidden = !isInUse } }

    private var slider: UISlider? { view?.subviews.lazy.compactMap { $0 as? UISlider }.first }

    /// 0...1. Nil when it cannot be changed.
    var level: Double? { slider == nil ? nil : Double(AVAudioSession.sharedInstance().outputVolume) }

    func set(_ level: Double) {
        slider?.setValue(Float(level), animated: false)
        slider?.sendActions(for: .valueChanged)
    }
}
