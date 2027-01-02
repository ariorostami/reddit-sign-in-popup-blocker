import AVFoundation
import Observation
import SkerryLogic
import SkerryModel
import SwiftUI

/// What the native player's own controls are doing: shown or not, locked, what a gesture is changing, which sheet is open.
@MainActor @Observable
final class NativeChrome {
    enum Sheet: String, Identifiable {
        case speed, streams, captions, comments, sleep
        var id: String { rawValue }
    }

    /// What a gesture or key just changed, shown for a moment over the picture.
    enum Hint: Equatable {
        case seek(to: Double, by: Double)
        /// Seconds jumped by double taps so far; negative goes back.
        case step(Double)
        case speed(Double)
        /// 0...1
        case brightness(Double), volume(Double)
        case fills(Bool), muted(Bool)
    }

    private(set) var isVisible = true
    private(set) var isLocked = false
    private(set) var hint: Hint?
    /// The time under the finger. Nil when nobody is dragging.
    private(set) var scrub: Double?
    var sheet: Sheet?
    /// Name of the subtitle file the user picked for this item.
    var importedCaptions: String?
    var isLoadingComments = false
    /// Keeps the controls from hiding by themselves, for example while paused or with VoiceOver.
    var staysVisible = false {
        didSet { if staysVisible { show() } else if oldValue { hideSoon() } }
    }

    @ObservationIgnored private var hiding: Task<Void, Never>?
    @ObservationIgnored private var hintEnd: Task<Void, Never>?
    @ObservationIgnored private var lastSeek = Date.distantPast
    @ObservationIgnored private var afterSheet: (@MainActor () -> Void)?

    // MARK: Showing and hiding

    func show() {
        if !isVisible { isVisible = true }
        hideSoon()
    }

    func toggle() {
        if isVisible { hiding?.cancel(); isVisible = false } else { show() }
    }

    func setLocked(_ on: Bool) {
        isLocked = on
        show()
    }

    private func hideSoon() {
        hiding?.cancel()
        guard !staysVisible else { return }
        hiding = Task {
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { isVisible = false }
        }
    }

    /// Shows `new`, and takes it away after a moment unless `stays` is set.
    func show(_ new: Hint, stays: Bool = false) {
        hint = new
        hintEnd?.cancel()
        guard !stays else { return }
        hintEnd = Task {
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { hint = nil }
        }
    }

    func hideHint() {
        hintEnd?.cancel()
        hint = nil
    }

    // MARK: Scrubbing

    /// The picture follows a few times a second; asking for every pixel would only slow it down.
    func moveScrub(to time: Double, in player: PlayerModel) {
        scrub = time
        guard Date.now.timeIntervalSince(lastSeek) > 0.15 else { return }
        lastSeek = .now
        player.seek(to: time, isFinal: false)
    }

    /// Goes to the time under the finger, or to `time` when the drag was called off.
    func endScrub(at time: Double? = nil, in player: PlayerModel) {
        guard let scrub else { return }
        self.scrub = nil
        player.seek(to: time ?? scrub)
    }

    // MARK: Life cycle

    /// Closes the sheet and then does something that leaves the player, such as opening a settings page.
    func leaveSheet(then action: @escaping @MainActor () -> Void) {
        afterSheet = action
        sheet = nil
    }

    func sheetClosed() {
        let action = afterSheet
        afterSheet = nil
        action?()
    }

    func itemChanged() {
        importedCaptions = nil
        scrub = nil
    }

    func stop(_ player: PlayerModel) {
        hiding?.cancel()
        endScrub(in: player)
        if player.isRateTemporary { player.setTemporaryRate(nil) }
    }
}

// MARK: - What the native screen works out from the player

extension PlayerModel {
    /// The system player behind the native picture, for facts the model does not publish: the exact time, what is buffered and the size of the picture.
    /// Read only; everything that changes playback goes through the model.
    var nativePlayer: AVPlayer? { (surface?.layer as? AVPlayerLayer)?.player }

    /// How far playback can go on without the network.
    var nativeBufferedEnd: Double? {
        guard let current = nativePlayer?.currentItem else { return nil }
        let now = current.currentTime()
        let range = current.loadedTimeRanges.map { $0.timeRangeValue }.first { $0.containsTime(now) }
        return range.map { $0.end.seconds }.flatMap { $0.isFinite ? $0 : nil }
    }

    /// The newest moment of a live stream.
    var nativeLiveEdge: Double? {
        nativePlayer?.currentItem?.seekableTimeRanges.last.map { $0.timeRangeValue.end.seconds }.flatMap { $0.isFinite ? $0 : nil }
    }

    /// Width over height of the picture, once known.
    var nativePictureRatio: Double? {
        guard let size = nativePlayer?.currentItem?.presentationSize, size.width > 0, size.height > 0 else { return nil }
        return size.width / size.height
    }

    // The next and previous buttons walk through the tracks of an album before they leave it.

    private func nativeTrack(_ step: Int) -> StreamOption? {
        guard streamsAreTracks, let at = streams.firstIndex(where: { $0 == selectedStream }), streams.indices.contains(at + step) else { return nil }
        return streams[at + step]
    }
    var nativeHasNext: Bool { hasNext || nativeTrack(1) != nil }
    func nativeNext() { if let track = nativeTrack(1) { select(track) } else { next() } }
    func nativePrevious() { if position <= 3, let track = nativeTrack(-1) { select(track) } else { previous() } }

    /// Whether there is a picture to switch off, or one to bring back.
    var nativeCanListen: Bool { item?.kind != .audio && streams.contains { !$0.isAudioOnly } }
    func nativeToggleListening() {
        if showsVideo {
            // The phone is about to be put away, so give up the landscape screen.
            setFullscreen(false)
            setAudioOnly(true)
        } else if isAudioOnly {
            setAudioOnly(false)
        } else if let video = streams.first(where: { !$0.isAudioOnly }) {
            select(video)
        }
    }

    func nativeChapter(at time: Double) -> Chapter? { chapters.last { $0.start <= time + 0.5 } }
}

enum NativeText {
    /// "1.25×"
    static func speed(_ rate: Double) -> String { rate.formatted(.number.precision(.fractionLength(0...2))) + "×" }
    static func spokenSpeed(_ rate: Double) -> String { rate.formatted(.number.precision(.fractionLength(0...2))) + " times" }
}
