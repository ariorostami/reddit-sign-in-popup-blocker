import Foundation
import Observation
import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import UIKit

/// The player, for both tiers. Screens read its state and call its methods; which engine plays is its own business.
/// Get it with `@Environment(PlayerModel.self) private var player`.
@MainActor @Observable
final class PlayerModel {
    enum Presentation { case hidden, mini, full }
    enum Tier { case native, youTube }

    // MARK: What is playing

    private(set) var queue = PlayQueue()
    /// The current item, completed with whatever its source knows. Nil when nothing is loaded.
    private(set) var item: MediaItem?
    /// Description, comments flag, downloads and so on. Nil until loaded; see `detailError`.
    private(set) var detail: MediaDetail?
    private(set) var isLoadingDetail = false
    private(set) var detailError: ErrorText?
    /// Nil before something was played. `.youTube` decides which player screen and which features to show.
    private(set) var tier: Tier?
    /// Why playback stopped. Offer `retry()`, and `openOnYouTube()` when `offersYouTube` is set.
    private(set) var failure: PlaybackFailure?

    // MARK: Transport

    private(set) var isPlaying = false
    private(set) var isBuffering = false
    /// Changes four times a second. Read it in small views only, so that large ones are not redrawn each time.
    private(set) var position = 0.0
    private(set) var duration: Double?
    private(set) var rate = 1.0
    /// What the speed menu may offer. Hide the menu when it is empty.
    private(set) var availableRates: [Double] = []
    private(set) var hasEnded = false
    /// The user has to tap play, because starting by itself was refused.
    private(set) var needsTap = false
    private(set) var isMuted = false
    private(set) var isPictureInPictureActive = false
    private var isPictureInPicturePossible = false

    // MARK: Streams

    /// Every stream of a native item: qualities, or tracks when `streamsAreTracks`.
    private(set) var streams: [StreamOption] = []
    private(set) var selectedStream: StreamOption?
    /// True while the saved copy plays.
    private(set) var isPlayingDownload = false
    /// Listening without the picture. Native tier only.
    private(set) var isAudioOnly = false
    /// Crops the picture to fill the screen. Native tier only.
    var fillsScreen = false { didSet { (native as? NativeEngine)?.fillsSurface = fillsScreen } }

    // MARK: Chapters, segments, subtitles, comments

    private(set) var chapters: [Chapter] = []
    /// The skip button to show right now. On tap call `acceptSkip()`.
    private(set) var skipOffer: SkipSpan?
    /// Community segments as received, for voting. Empty unless SponsorBlock is on and the item is on YouTube.
    private(set) var communitySegments: [SponsorBlockSegment] = []
    private(set) var userSegments: [UserSegment] = []
    private var skipper = SkipEngine(segments: [], modes: [:])
    private(set) var selectedCaption: CaptionTrack?
    private var subtitles: Subtitles?
    /// Seconds to show subtitles later (positive) or earlier.
    var subtitleOffset = 0.0
    /// Comments to draw over the video. Native tier only. Filled by `loadTimedComments` or `importTimedComments`.
    private(set) var timedComments: [TimedComment] = []

    // MARK: Opt-in extras for YouTube

    /// An estimate by Return YouTube Dislike. Label it as one.
    private(set) var dislikeEstimate: DislikeEstimate?
    /// A community title. Show it next to the original, never instead of it.
    private(set) var deArrowTitle: String?

    // MARK: Sleep timer

    private(set) var sleepTimer: SleepTimer?
    /// Seconds left. Nil without a timer, or while waiting for the end of an item of unknown length.
    private(set) var sleepRemaining: Double?

    // MARK: Presentation

    private(set) var presentation = Presentation.hidden
    /// Landscape over the whole screen. Native tier only; YouTube's player has its own button for this.
    private(set) var isFullscreen = false
    /// True while the full player is on screen, including its closing animation. Set by `RootView`.
    var isFullPlayerVisible = false

    // MARK: Private parts

    @ObservationIgnored private let native: any PlaybackEngine
    @ObservationIgnored private let youTube: any PlaybackEngine
    /// Lives as long as this model; see `attach`.
    @ObservationIgnored private var app: AppModel!
    @ObservationIgnored private var nowPlaying: NowPlaying?
    /// Goes up with every new item. Work that started for an earlier one compares it and stops.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var extras: Task<Void, Never>?
    @ObservationIgnored private var sleepTick: Task<Void, Never>?
    @ObservationIgnored private var channel: ChannelSubscription?
    /// Chosen by hand and kept for the following items.
    @ObservationIgnored private var sessionRate: Double?
    /// Set when playback began at an address's own start time, which automatic skips must not override.
    @ObservationIgnored private var explicitStart: Double?
    /// Where a seek of ours is heading, to tell it apart from the user dragging YouTube's own bar.
    @ObservationIgnored private var seekTarget: Double?
    @ObservationIgnored private var seekStarted = Date.distantPast
    @ObservationIgnored private var hasRecorded = false
    @ObservationIgnored private var isScrubbing = false
    @ObservationIgnored private var scrubStart: Double?
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var triedStreams: Set<URL> = []
    @ObservationIgnored private var playedRefs: Set<MediaRef> = []
    @ObservationIgnored private var resumesOnExpand = false
    @ObservationIgnored private var resumesAfterSheet = false
    /// A queue restored at launch, which loads on the first tap.
    @ObservationIgnored private var isDormant = false
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init(native: any PlaybackEngine, youTube: any PlaybackEngine) {
        self.native = native; self.youTube = youTube
        native.onEvent = { [weak self] event in
            // Known before anything plays, and only told when it changes.
            if case .pictureInPicturePossible = event { self?.handle(event) } else if self?.tier == .native { self?.handle(event) }
        }
        youTube.onEvent = { [weak self] event in if self?.tier == .youTube { self?.handle(event) } }
    }

    /// Both live until the process ends, so the two-way reference is harmless.
    func attach(to app: AppModel) {
        self.app = app
        rate = app.settings.defaultSpeed
        (native as? NativeEngine)?.setBackgroundBehavior(app.settings.backgroundBehavior)
        guard app.usesSystem else { return }
        let center = NowPlaying()
        center.onCommand = { [weak self] command in self?.handle(command) }
        nowPlaying = center
    }

    private var engine: (any PlaybackEngine)? {
        switch tier {
        case .native: native
        case .youTube: youTube
        case nil: nil
        }
    }
    /// The picture, for `PlayerSurface`.
    var surface: UIView? { engine?.surface }
    func surfaceDisappeared() { engine?.surfaceDisappeared() }

    /// False for podcasts, music and music mode: show artwork instead of `PlayerSurface`.
    var showsVideo: Bool { tier == .youTube || (!isAudioOnly && selectedStream?.isAudioOnly != true && item?.kind != .audio) }
    /// Tracks of an album or parts of a collection, rather than qualities of one video.
    var streamsAreTracks: Bool { item?.ref.source == .archive && streams.count > 1 && !isPlayingDownload }
    var isLive: Bool { item?.kind == .live }
    /// 0...1, for the waterline.
    var fraction: Double { duration.map { $0 > 0 ? min(position / $0, 1) : 0 } ?? 0 }
    var currentChapter: Chapter? { chapters.last { $0.start <= position + 0.5 } }
    /// Draw these on the progress line.
    var segments: [SkipSegment] { skipper.visibleSegments }
    /// Where "Jump to highlight" goes. Nil when there is none.
    var highlight: Double? { skipper.highlight }
    var timeSaved: Double { skipper.timeSaved }
    /// Labels for the whole video, such as "Exclusive access".
    var fullVideoLabels: [SponsorBlockCategory] { communitySegments.filter { $0.action == .full }.map(\.category) }
    /// What to show as a subtitle now. Nil when there is nothing.
    var subtitle: String? { subtitles?.text(at: position, offset: subtitleOffset) }
    /// Related items without the ones the user's filters hide.
    private(set) var related: [MediaItem] = []
    var canStartPictureInPicture: Bool { tier == .native && showsVideo && isPictureInPicturePossible }

    // MARK: Starting

    /// Replaces the queue and opens the player. `detail` saves a second request when the caller already has it.
    func play(_ items: [MediaItem], startingAt index: Int = 0, at start: Double? = nil, detail: MediaDetail? = nil) {
        guard !items.isEmpty else { return }
        // The item that is already playing just comes back up.
        if items.indices.contains(index), items[index].ref == item?.ref, tier != nil, failure == nil, !isDormant, !hasEnded {
            queue = PlayQueue(items, startingAt: index, repeatMode: queue.repeatMode)
            saveQueue()
            if let start { seek(to: start) }
            expand()
            return
        }
        queue = PlayQueue(items, startingAt: index, repeatMode: queue.repeatMode)
        presentation = .full
        let autoplay = switch app.settings.autoplayOnOpen {
        case .always: true
        case .wifi: !app.network.isCellular
        case .never: false
        }
        begin(at: start, autoplay: autoplay, detail: detail)
    }

    /// Loads what the queue points at.
    private func begin(at explicit: Double? = nil, autoplay: Bool, detail known: MediaDetail? = nil) {
        savePosition()
        session += 1
        loading?.cancel()
        extras?.cancel()
        isDormant = false
        guard let next = queue.current?.item else { stopEngine(); return }
        let isYouTube = next.ref.source == .youtube
        if isYouTube, Config.hasYouTube, !app.settings.youTubeTermsAccepted {
            engine?.pause()
            showDormant()
            app.afterTerms(for: .youtube) { [self] in begin(at: explicit, autoplay: autoplay, detail: known) }
            return
        }
        keepAwake()
        reset(for: next)
        saveQueue()
        let tier: Tier = isYouTube ? .youTube : .native
        if isYouTube { nowPlaying?.deactivate() }
        if self.tier != tier {
            engine?.stop()
            self.tier = tier
        } else {
            engine?.pause()
            isPlaying = false
        }
        isBuffering = true
        explicitStart = explicit
        let session = session
        loading = Task { await load(next, at: explicit, autoplay: autoplay, known: known, session: session) }
    }

    private func reset(for next: MediaItem) {
        item = next
        detail = nil; detailError = nil; failure = nil
        isPlaying = false; hasEnded = false; needsTap = false; hasRecorded = false
        position = 0; duration = next.duration
        streams = []; selectedStream = nil; isPlayingDownload = false; triedStreams = []
        chapters = []; related = []
        isScrubbing = false; scrubStart = nil
        skipOffer = nil; communitySegments = []; userSegments = []; skipper = SkipEngine(segments: [], modes: [:])
        selectedCaption = nil; subtitles = nil; subtitleOffset = 0; timedComments = []
        dislikeEstimate = nil; deArrowTitle = nil
        channel = nil; seekTarget = nil
    }

    private func load(_ next: MediaItem, at explicit: Double?, autoplay: Bool, known: MediaDetail?, session: Int) async {
        let store = app.store
        if let ref = next.channel?.ref { channel = (try? await store.subscription(for: ref)) ?? nil }
        let saved = (try? await store.position(for: next.ref)) ?? nil
        let marked = (try? await store.segments(for: next.ref)) ?? []
        guard session == self.session else { return }
        userSegments = marked
        setInitialRate()
        rebuildSkip()
        let start = ResumePolicy.start(saved: saved?.isWatched == true ? nil : saved?.position, duration: next.duration ?? saved?.duration, explicit: explicit,
                                       resumeEnabled: app.settings.resumePlayback, trim: trim)

        switch next.ref.source {
        case .youtube where !Config.hasYouTube:
            failed(PlaybackFailure(text: ErrorText(SourceError.unsupported), offersYouTube: true))
        case .youtube:
            engine?.load(PlaybackRequest(media: .youTube(videoID: next.ref.id), startAt: start, autoplay: autoplay, rate: rate, captionLanguage: captionLanguage))
            position = start
            loadExtras(videoID: next.ref.id, session: session)
            await loadDetail(next, known: known, session: session)
        default:
            if let copy = app.downloads.finishedCopy(of: next.ref) {
                // Plays at once, also without a connection. The details are only for the page below.
                let url = app.downloads.fileURL(for: copy)
                isPlayingDownload = true
                streams = [StreamOption(url: url, label: "Saved copy", isAudioOnly: copy.option.isAudioOnly)]
                loadStream(streams[0], at: start, autoplay: autoplay)
                await loadDetail(next, known: known, session: session)
            } else {
                await loadDetail(next, known: known, session: session)
                guard session == self.session else { return }
                guard let detail else {
                    failed(PlaybackFailure(text: detailError ?? ErrorText(SourceError.notFound)))
                    return
                }
                guard case .streams(let options) = detail.playback, !options.isEmpty else {
                    failed(PlaybackFailure(text: ErrorText(title: "Nothing to play", message: "The source offers no file iOS can play, or the stream hasn't started.", symbol: "play.slash")))
                    return
                }
                streams = options
                if streamsAreTracks, explicit == nil { await resumeTrack(autoplay: autoplay, session: session); return }
                guard let choice = Self.choose(from: options, maxHeight: maxHeight, audioOnly: isAudioOnly) else { return }
                loadStream(choice, at: start, autoplay: autoplay)
            }
        }
    }

    private func loadDetail(_ next: MediaItem, known: MediaDetail?, session: Int) async {
        isLoadingDetail = true
        defer { if session == self.session { isLoadingDetail = false } }
        do {
            var loaded: MediaDetail
            if let known { loaded = known } else { loaded = try await app.detail(next.ref) }
            loaded.item = Self.complete(loaded.item, from: next)
            let visible = await app.visible(loaded.related, in: .related)
            guard session == self.session else { return }
            detail = loaded
            item = loaded.item
            related = visible
            if duration == nil { duration = loaded.item.duration }
            chapters = loaded.chapters
            if chapters.isEmpty, next.ref.source == .youtube {
                chapters = YouTubeChapters.parse(loaded.descriptionText.isEmpty ? loaded.item.summary ?? "" : loaded.descriptionText)
            }
            // The channel may have been unknown before.
            if channel == nil, let ref = loaded.item.channel?.ref, let found = (try? await app.store.subscription(for: ref)) ?? nil, session == self.session {
                channel = found
                setInitialRate()
                engine?.setRate(rate)
                rebuildSkip()
            }
            guard session == self.session else { return }
            updateNowPlaying()
            await pickCaption()
        } catch {
            if session == self.session, !(error is CancellationError) { detailError = ErrorText(error) }
        }
    }

    /// Asks again for the description and the rest, without touching playback.
    func reloadDetail() {
        guard let item, detail == nil, !isLoadingDetail else { return }
        let session = session
        detailError = nil
        Task { await loadDetail(item, known: nil, session: session) }
    }

    /// A list often knows more than the details do. Without a key, YouTube's details have no date and only the channel's handle.
    static func complete(_ item: MediaItem, from list: MediaItem) -> MediaItem {
        var result = item
        if result.title.isEmpty { result.title = list.title }
        if let channel = list.channel, result.channel == nil || result.channel?.ref.id.hasPrefix("@") == true { result.channel = channel }
        result.thumbnailURL = result.thumbnailURL ?? list.thumbnailURL
        result.webURL = result.webURL ?? list.webURL
        result.duration = result.duration ?? list.duration
        result.publishedAt = result.publishedAt ?? list.publishedAt
        result.viewCount = result.viewCount ?? list.viewCount
        result.summary = result.summary ?? list.summary
        return result
    }

    /// Streams come best first. Adaptive ones are limited while they play, the others by picking a smaller one.
    static func choose(from streams: [StreamOption], maxHeight: Int?, audioOnly: Bool) -> StreamOption? {
        if audioOnly, let audio = streams.first(where: \.isAudioOnly) { return audio }
        let videos = streams.filter { !$0.isAudioOnly }
        guard let maxHeight, let first = videos.first, !first.isHLS else { return videos.first ?? streams.first }
        return videos.first { ($0.height ?? 0) <= maxHeight } ?? videos.min { ($0.height ?? .max) < ($1.height ?? .max) }
    }

    private var maxHeight: Int? { (app.network.isCellular ? app.settings.qualityOnCellular : app.settings.qualityOnWiFi).maxHeight }

    private func loadStream(_ stream: StreamOption, at start: Double, autoplay: Bool) {
        selectedStream = stream
        triedStreams.insert(stream.url)
        position = start
        let session = session
        let showsVideo = showsVideo
        Task {
            let url = await app.http.upgraded(stream.url)
            guard session == self.session, selectedStream == stream else { return }
            if nowPlaying != nil { activateNowPlaying() }
            native.load(PlaybackRequest(media: .stream(url, maxHeight: stream.isHLS ? stream.height ?? maxHeight : nil, showsVideo: showsVideo),
                                        startAt: start, autoplay: autoplay, rate: rate, preservesPitch: app.settings.preservePitch))
        }
    }

    // MARK: Transport

    func togglePlay() { if isPlaying { pause() } else { play() } }

    func play() {
        if isDormant { begin(autoplay: true); return }
        needsTap = false
        if failure != nil { retry(); return }
        if hasEnded { hasEnded = false; skipper.restart(); engine?.seek(to: trim.start, isFinal: true) }
        engine?.play()
    }

    func pause() {
        engine?.pause()
        isPlaying = false
        savePosition()
        updateNowPlaying()
    }

    /// Tries the current item again from where it was.
    func retry() {
        let at = position
        begin(at: at > 5 ? at : nil, autoplay: true, detail: detail)
    }

    /// Moves to a time. Pass `isFinal: false` while the user drags, then once more with true.
    func seek(to time: Double, isFinal: Bool = true) {
        let target = min(max(time, 0), duration ?? .infinity)
        guard target.isFinite, engine != nil else { return }
        if !isFinal, !isScrubbing { scrubStart = position }
        isScrubbing = !isFinal
        if isFinal {
            skipper.userSeeked(from: scrubStart ?? seekTarget ?? position, to: target)
            scrubStart = nil
            skipOffer = nil
            hasEnded = false
        }
        moveEngine(to: target, isFinal: isFinal)
        if isFinal { updateNowPlaying() }
    }

    /// Jumps by some seconds; negative goes back. Without a number it uses the step from Settings.
    func skip(by seconds: Double) { seek(to: (seekTarget ?? position) + seconds) }
    func skipForward() { skip(by: Double(app.settings.gestures.seekStep)) }
    func skipBackward() { skip(by: -Double(app.settings.gestures.seekStep)) }

    private func moveEngine(to target: Double, isFinal: Bool = true) {
        seekTarget = target
        seekStarted = .now
        position = target
        engine?.seek(to: target, isFinal: isFinal)
    }

    func next() {
        guard queue.skipToNext() != nil else { return }
        begin(autoplay: true)
    }

    /// Starts the item again when it is past its first seconds, like every music player.
    func previous() {
        if position > 3 || queue.currentIndex == 0 { seek(to: 0); return }
        guard queue.skipToPrevious() != nil else { return }
        begin(autoplay: true)
    }

    var hasNext: Bool { queue.currentIndex.map { $0 + 1 < queue.entries.count || queue.repeatMode == .all } ?? false }

    /// `forChannel` also makes it the speed of every item from this channel. That needs a subscription; see `canRememberRate`.
    func setRate(_ new: Double, forChannel: Bool = false) {
        rate = new
        engine?.setRate(new)
        updateNowPlaying()
        if forChannel, let ref = channel?.channel.ref {
            channel?.playbackSpeed = new
            Task { await app.withStore { try await $0.setPlaybackSpeed(new, for: ref) } }
        } else {
            sessionRate = new
        }
    }

    var canRememberRate: Bool { channel != nil }

    /// For holding a finger on the video. Call with nil to go back to the chosen speed.
    func setTemporaryRate(_ temporary: Double?) {
        isRateTemporary = temporary != nil
        engine?.setRate(temporary ?? rate)
    }
    private(set) var isRateTemporary = false

    private func setInitialRate() { rate = channel?.playbackSpeed ?? sessionRate ?? app.settings.defaultSpeed }

    func toggleMute() {
        isMuted.toggle()
        applyMute()
    }

    // MARK: Streams and modes

    /// Changes quality or track. A quality goes on from the same place, a track starts at its beginning.
    func select(_ stream: StreamOption) {
        guard stream != selectedStream else { return }
        savePosition()
        triedStreams = []
        loadStream(stream, at: streamsAreTracks ? 0 : position, autoplay: isPlaying)
    }

    func setAudioOnly(_ on: Bool) {
        guard tier == .native, on != isAudioOnly else { return }
        isAudioOnly = on
        guard !streams.isEmpty else { return }
        let stream = streamsAreTracks ? selectedStream : Self.choose(from: streams, maxHeight: maxHeight, audioOnly: on)
        if let stream { loadStream(stream, at: position, autoplay: isPlaying) }
    }

    func togglePictureInPicture() { (native as? NativeEngine)?.togglePictureInPicture() }

    /// Each track of an album keeps its own place under a key derived from the item's.
    private func positionRef(for stream: StreamOption?) -> MediaRef? {
        guard let item else { return nil }
        guard streamsAreTracks, let stream else { return item.ref }
        return MediaRef(item.ref.source, host: item.ref.host, id: item.ref.id + "\n" + stream.url.lastPathComponent)
    }

    private func resumeTrack(autoplay: Bool, session: Int) async {
        let refs = streams.compactMap { positionRef(for: $0) }
        let saved = app.settings.resumePlayback ? (try? await app.store.positions(for: refs)) ?? [:] : [:]
        guard session == self.session else { return }
        let latest = refs.indices.filter { saved[refs[$0]] != nil }.max { saved[refs[$0]]!.updatedAt < saved[refs[$1]]!.updatedAt }
        guard let latest, let progress = saved[refs[latest]] else { loadStream(streams[0], at: 0, autoplay: autoplay); return }
        if !progress.isWatched { loadStream(streams[latest], at: progress.position, autoplay: autoplay) } else {
            loadStream(streams[latest + 1 < streams.count ? latest + 1 : 0], at: 0, autoplay: autoplay)
        }
    }

    // MARK: Queue

    func insertNext(_ items: [MediaItem]) { edit { $0.insertNext(items) } }
    func append(_ items: [MediaItem]) { edit { $0.append(items) } }
    func setShuffled(_ on: Bool) { edit { $0.setShuffled(on) } }
    func setRepeat(_ mode: PlayQueue.Repeat) { queue.repeatMode = mode }
    func clearUpcoming() { edit { $0.clearUpcoming() } }
    /// For `onMove` over `queue.upcoming`.
    func moveUpcoming(from source: IndexSet, to destination: Int) { edit { $0.moveUpcoming(fromOffsets: source, toOffset: destination) } }

    func jump(to id: PlayQueue.Entry.ID) {
        guard queue.jump(to: id) != nil else { return }
        begin(autoplay: true)
    }

    func remove(_ id: PlayQueue.Entry.ID) {
        let wasCurrent = id == queue.currentID
        queue.remove(id)
        guard wasCurrent else { saveQueue(); return }
        if queue.current != nil { begin(autoplay: isPlaying) } else { close() }
    }

    /// The first item added to an empty queue waits in the mini player.
    private func edit(_ change: (inout PlayQueue) -> Void) {
        change(&queue)
        if queue.current == nil, let first = queue.entries.first { queue.jump(to: first.id) }
        if item == nil { showDormant() }
        saveQueue()
    }

    private func showDormant() {
        guard let first = queue.current?.item else { return }
        reset(for: first)
        isDormant = true
        presentation = .mini
        Task {
            guard let saved = (try? await app.store.position(for: first.ref)) ?? nil, isDormant, item?.ref == first.ref, !saved.isWatched else { return }
            position = saved.position
            duration = duration ?? saved.duration
        }
    }

    /// Brings back the queue from the last run, without loading anything.
    func restoreQueue() async {
        guard let saved = try? await app.store.loadQueue(), !saved.items.isEmpty, queue.entries.isEmpty else { return }
        queue = PlayQueue(saved.items, startingAt: saved.currentIndex ?? 0)
        showDormant()
    }

    private func saveQueue() {
        let saved = SavedQueue(items: queue.entries.map(\.item), currentIndex: queue.currentIndex)
        Task { try? await app.store.saveQueue(saved) }
    }

    // MARK: Skipping

    private var trim: Trim { channel.map { Trim(start: $0.trimStart, end: $0.trimEnd) } ?? Trim() }

    private func rebuildSkip() {
        let community = communitySegments.compactMap { s -> SkipSegment? in
            guard let category = SkipCategory(rawValue: s.category.rawValue), let action = SkipAction(rawValue: s.action.rawValue) else { return nil }
            return SkipSegment(id: s.id, start: s.start, end: s.end, category: category, action: action, source: .community, videoDuration: s.videoDuration)
        }
        let own = userSegments.map { SkipSegment(id: $0.id.uuidString, start: $0.start, end: $0.end, category: .custom, source: .user) }
        skipper = SkipEngine(segments: community + own, modes: app.settings.skipModes, trim: trim, duration: duration)
        skipOffer = nil
        if let explicitStart, position < explicitStart + 10 { skipper.userSeeked(from: .infinity, to: explicitStart) }
    }

    /// The user tapped the skip button.
    func acceptSkip() {
        guard let target = skipper.acceptOffer(at: position) else { return }
        skipOffer = nil
        moveEngine(to: target)
    }

    func jumpToHighlight() { if let highlight { seek(to: highlight) } }

    /// Marks a part of this item to skip from now on. Works in both tiers and stays on this device.
    func addSegment(start: Double, end: Double, label: String) async {
        guard let item, end > start else { return }
        let segment = UserSegment(media: item.ref, start: start, end: end, label: label)
        await app.withStore { try await $0.save(segment) }
        await reloadSegments()
    }

    func deleteSegment(_ id: UUID) async {
        await app.withStore { try await $0.deleteSegment(id) }
        await reloadSegments()
    }

    func reloadSegments() async {
        guard let ref = item?.ref, let new = try? await app.store.segments(for: ref), ref == item?.ref, new != userSegments else { return }
        userSegments = new
        rebuildSkip()
    }

    private func applyMute() { engine?.setMuted(isMuted || skipper.isMuted(at: position)) }

    // MARK: Opt-in extras

    private func loadExtras(videoID: String, session: Int) {
        let settings = app.settings
        let (sponsorBlock, dislikes, deArrow) = (app.sponsorBlock, app.dislikes, app.deArrow)
        extras = Task {
            // These add to the video but never hold it up, so a failure stays silent.
            if settings.sponsorBlockEnabled {
                let wanted = Set(SponsorBlockCategory.allCases.filter { category in
                    SkipCategory(rawValue: category.rawValue).map { (settings.skipModes[$0] ?? .off) != .off } ?? false
                })
                if let found = try? await sponsorBlock.segments(videoID: videoID, categories: wanted), session == self.session {
                    communitySegments = found
                    rebuildSkip()
                }
            }
            if settings.dislikesEnabled, let found = try? await dislikes.estimate(videoID: videoID), session == self.session { dislikeEstimate = found }
            if settings.deArrowEnabled, let found = try? await deArrow.title(videoID: videoID), session == self.session { deArrowTitle = found }
        }
    }

    func vote(_ vote: SponsorBlockVote, on segment: SponsorBlockSegment) async throws {
        try await app.sponsorBlock.vote(vote, segmentID: segment.id, userID: app.sponsorBlockUserID)
    }

    func submit(_ drafts: [SponsorBlockDraft]) async throws {
        guard let item, let duration else { throw SponsorBlockError.invalidDraft }
        _ = try await app.sponsorBlock.submit(drafts, videoID: item.ref.id, videoDuration: duration, userID: app.sponsorBlockUserID)
    }

    func openOnYouTube() {
        guard let item, let url = item.webURL ?? YouTubeURL.watch(videoID: item.ref.id) else { return }
        app.openInBrowser(url)
    }

    // MARK: Subtitles

    /// External subtitles of the current item. Skerry draws them itself from `subtitle`.
    var captions: [CaptionTrack] { detail?.captions ?? [] }
    private var captionLanguage: String? {
        guard app.settings.subtitles.enabled else { return nil }
        return app.settings.subtitles.language.isEmpty ? Locale.current.language.languageCode?.identifier : app.settings.subtitles.language
    }

    /// Nil turns subtitles off.
    func select(caption: CaptionTrack?) async {
        selectedCaption = caption
        subtitles = nil
        guard let caption else { return }
        let session = session
        do {
            let found = try Subtitles(data: try await app.http.get(caption.url).data)
            if session == self.session, selectedCaption == caption { subtitles = found }
        } catch {
            guard session == self.session else { return }
            selectedCaption = nil
            app.show("These subtitles can't be loaded", symbol: "captions.bubble")
        }
    }

    /// A subtitle file the user picked.
    func importSubtitles(_ data: Data) throws {
        subtitles = try Subtitles(data: data)
        selectedCaption = nil
    }
    var hasSubtitles: Bool { subtitles != nil }

    private func pickCaption() async {
        guard tier == .native, subtitles == nil, let wanted = captionLanguage?.lowercased() else { return }
        let matches = captions.filter { $0.languageCode.lowercased().split(separator: "-").first == wanted.split(separator: "-").first }
        if let best = matches.first(where: { !$0.isAutomatic }) ?? matches.first { await select(caption: best) }
    }

    // MARK: Comments over the video

    /// Collects comments that mention a time. Reads at most `pages` pages.
    func loadTimedComments(pages: Int = 3) async {
        guard tier == .native, let item, detail?.hasComments == true, let source = app.registry[item.ref.source] else { return }
        let session = session
        var all: [String: Comment] = [:], order: [String] = [], token: String?
        for _ in 0..<pages {
            guard let page = try? await source.comments(item.ref, page: token) else { break }
            for comment in app.filter.apply(page.items) where all.updateValue(comment, forKey: comment.id) == nil { order.append(comment.id) }
            token = page.next
            if token == nil { break }
        }
        guard session == self.session else { return }
        timedComments = TimedComments.extract(from: order.compactMap { all[$0] }, duration: duration)
    }

    /// A comment file the user picked. Returns how many lines were skipped.
    func importTimedComments(_ data: Data) throws -> Int {
        let result = try TimedComments.importFile(data)
        timedComments = result.comments
        return result.skipped
    }

    // MARK: Sleep timer

    /// Nil turns it off. Use `SleepTimer(after: seconds, now: .now)` or `.endOfItem`.
    func setSleepTimer(_ timer: SleepTimer?) {
        sleepTimer = timer
        sleepTick?.cancel()
        sleepRemaining = nil
        engine?.setVolume(1)
        guard timer != nil else { return }
        sleepTick = Task {
            while !Task.isCancelled, sleepTimer != nil {
                checkSleep()
                try? await Task.sleep(for: .seconds(0.5))
            }
        }
    }

    func extendSleepTimer(by seconds: Double) { sleepTimer?.extend(by: seconds, now: .now, itemRemaining: itemRemaining) }

    private var itemRemaining: Double? { duration.map { max($0 - position, 0) / max(rate, 0.1) } }

    private func checkSleep() {
        guard let timer = sleepTimer else { return }
        sleepRemaining = timer.remaining(now: .now, itemRemaining: itemRemaining)
        if timer.deadline != nil, timer.isFinished(now: .now) {
            pause()
            setSleepTimer(nil)
        } else {
            engine?.setVolume(timer.volume(now: .now, itemRemaining: itemRemaining))
        }
    }

    // MARK: Presentation

    func expand() {
        guard item != nil else { return }
        presentation = .full
        if isDormant { play() } else if resumesOnExpand || (tier == .youTube && needsTap) { engine?.play() }
        resumesOnExpand = false
    }

    /// Shrinks the full player to the bar above the tabs. YouTube pauses: its player must not run unseen.
    func minimize() {
        guard presentation == .full else { return }
        setFullscreen(false)
        presentation = .mini
        if tier == .youTube, isPlaying {
            resumesOnExpand = true
            pause()
        }
    }

    /// YouTube's picture must not be covered while it plays, so it waits while a sheet is open over the player.
    func sheetCovers(_ isCovered: Bool) {
        if isCovered, tier == .youTube, isPlaying {
            resumesAfterSheet = true
            pause()
        } else if !isCovered, resumesAfterSheet {
            resumesAfterSheet = false
            if presentation == .full, tier == .youTube { play() }
        }
    }

    /// True when the mini bar should say "Tap to continue".
    var continuesInFullPlayer: Bool { tier == .youTube || item?.ref.source == .youtube }

    /// Stops, and empties the queue.
    func close() {
        savePosition()
        session += 1
        loading?.cancel()
        extras?.cancel()
        setSleepTimer(nil)
        setFullscreen(false)
        stopEngine()
        queue = PlayQueue(repeatMode: queue.repeatMode)
        item = nil
        detail = nil
        sessionRate = nil
        isDormant = false
        presentation = .hidden
        saveQueue()
    }

    /// Loading the next item takes a moment without sound, and iOS would suspend the app in the background meanwhile.
    private func keepAwake() {
        guard app.usesSystem, backgroundTask == .invalid, UIApplication.shared.applicationState == .background else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.letSleep() }
        }
    }

    private func letSleep() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func stopEngine() {
        engine?.stop()
        nowPlaying?.deactivate()
        tier = nil
        isPlaying = false
        isBuffering = false
    }

    /// Turns the screen to landscape, or back to portrait. Upright videos fill the screen the way the phone is held.
    func setFullscreen(_ on: Bool) {
        guard on != isFullscreen, !on || tier == .native else { return }
        isFullscreen = on
        guard UIDevice.current.userInterfaceIdiom == .phone, !on || (native as? NativeEngine)?.isUpright != true else { return }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.requestGeometryUpdate(.iOS(interfaceOrientations: on ? .landscape : .portrait)) { _ in }
        // Refused when the user has locked rotation; the player still fills the screen then.
    }

    // MARK: Events from the engines

    func handle(_ event: PlaybackEvent) {
        switch event {
        case .playing:
            isPlaying = true
            isBuffering = false
            needsTap = false
            hasEnded = false
            failure = nil
            letSleep()
            recordWatch()
            updateNowPlaying()
        case .paused:
            guard isPlaying else { return }
            isPlaying = false
            savePosition()
            updateNowPlaying()
        case .buffering(let on): isBuffering = on
        case .time(let time, let length): tick(time, length)
        case .rate(let new): if !isRateTemporary { rate = new }
        case .rates(let rates): availableRates = rates
        case .ended: ended()
        case .failed(let problem): failed(problem)
        case .needsTap:
            needsTap = true
            isBuffering = false
        case .pictureInPicture(let on): isPictureInPictureActive = on
        case .pictureInPicturePossible(let on): isPictureInPicturePossible = on
        case .restoreInterface: expand()
        }
    }

    private func tick(_ time: Double, _ length: Double?) {
        if let length, length != duration {
            duration = length
            skipper.duration = length
            updateNowPlaying()
        }
        if let target = seekTarget {
            // Times from before the seek would make the slider jump back.
            guard abs(time - target) < 2.5 || Date.now.timeIntervalSince(seekStarted) > 3 else { return }
            seekTarget = nil
        } else if tier == .youTube, abs(time - position) > max(3, 3 * rate) {
            // YouTube's own progress bar, which Skerry only notices afterwards.
            skipper.userSeeked(from: position, to: time)
        }
        guard !isScrubbing else { return }
        position = time
        guard isPlaying else { return }

        switch skipper.decide(at: time) {
        case .none: if skipOffer != nil { skipOffer = nil }
        case .offer(let span): if skipOffer != span { skipOffer = span }
        case .skip(let target, let span):
            skipOffer = nil
            moveEngine(to: target)
            announce(span)
        }
        if !isMuted { applyMute() }
        if Date.now.timeIntervalSince(lastSave) > 5 { savePosition() }
    }

    private func announce(_ span: SkipSpan) {
        guard app.settings.showSkipNotice, span.segments.contains(where: { $0.source != .trim }) else { return }
        let names = Set(span.segments.map(\.category.displayName)).sorted().formatted(.list(type: .and))
        app.show("Skipped \(Format.duration(span.end - span.start)): \(names)", symbol: "forward.end", undo: { [self] in
            skipper.userSeeked(from: span.end, to: span.start)
            moveEngine(to: span.start)
        })
    }

    private func ended() {
        // YouTube's own replay button and ours both start from here again.
        isPlaying = false
        isBuffering = false
        savePosition(finished: true)
        if let timer = sleepTimer, timer.deadline == nil {
            setSleepTimer(nil)
            hasEnded = true
            updateNowPlaying()
            return
        }
        if streamsAreTracks, let at = streams.firstIndex(where: { $0 == selectedStream }), at + 1 < streams.count {
            loadStream(streams[at + 1], at: 0, autoplay: true)
            return
        }
        if queue.repeatMode == .one {
            skipper.restart()
            moveEngine(to: trim.start)
            engine?.play()
            return
        }
        guard app.settings.autoplayNext || queue.repeatMode == .all else { hasEnded = true; updateNowPlaying(); return }
        if app.settings.enqueueRelated {
            let limit = app.settings.relatedMaxMinutes
            queue.enqueueRelated(from: related, maxDuration: limit == 0 ? nil : Double(limit) * 60, recentlyPlayed: playedRefs)
        }
        if queue.advanceAfterFinish() != nil { begin(autoplay: true) } else { hasEnded = true; updateNowPlaying() }
    }

    private func failed(_ problem: PlaybackFailure) {
        isPlaying = false
        isBuffering = false
        // Another file of the same video may be one iOS can play.
        if tier == .native, !streamsAreTracks, problem.text != ErrorText(SourceError.offline),
           let other = streams.first(where: { !triedStreams.contains($0.url) && $0.isAudioOnly == selectedStream?.isAudioOnly }) {
            loadStream(other, at: position, autoplay: true)
            return
        }
        failure = problem
        letSleep()
        updateNowPlaying()
    }

    private func recordWatch() {
        guard !hasRecorded, let item else { return }
        hasRecorded = true
        playedRefs.insert(item.ref)
        guard !app.settings.historyPaused, !item.isSensitive else { return }
        Task { try? await app.store.recordWatch(item) }
    }

    // MARK: Positions

    /// Saved every few seconds, on pause and when leaving. Nothing is written while history is paused.
    private func savePosition(finished: Bool = false) {
        guard hasRecorded, let item, let ref = positionRef(for: selectedStream), !app.settings.historyPaused, !isLive else { return }
        lastSave = .now
        let isDone = finished || ResumePolicy.isFinished(at: position, duration: duration, trim: trim)
        let (position, duration) = (position, duration)
        // The item itself is done with its last track.
        let isWholeItem = ref == item.ref
        let alsoItem = !isWholeItem && finished && selectedStream == streams.last
        if isWholeItem, finished || !isPlaying {
            app.note(WatchProgress(position: position, duration: duration, isFinished: isDone, updatedAt: .now), for: ref)
        }
        Task {
            try? await app.store.savePosition(position, duration: duration, finished: isDone, for: ref)
            if alsoItem { try? await app.store.savePosition(0, duration: nil, finished: true, for: item.ref) }
        }
    }

    // MARK: App life cycle

    func enteredBackground() {
        savePosition()
        engine?.appEnteredBackground()
        if tier == .native, showsVideo, app.settings.backgroundBehavior == .stop { pause() }
    }

    func becameActive() { engine?.appBecameActive() }

    func settingsChanged(from old: AppSettings) {
        let new = app.settings
        let engine = native as? NativeEngine
        if old.backgroundBehavior != new.backgroundBehavior { engine?.setBackgroundBehavior(new.backgroundBehavior) }
        if old.preservePitch != new.preservePitch { engine?.setPreservesPitch(new.preservePitch) }
        if old.defaultSpeed != new.defaultSpeed, sessionRate == nil, channel?.playbackSpeed == nil { rate = new.defaultSpeed; self.engine?.setRate(rate) }
        if old.skipModes != new.skipModes { rebuildSkip() }
        if old.remoteButtons != new.remoteButtons || old.gestures.seekStep != new.gestures.seekStep, tier == .native { activateNowPlaying() }
        if old.sponsorBlockEnabled != new.sponsorBlockEnabled || old.dislikesEnabled != new.dislikesEnabled || old.deArrowEnabled != new.deArrowEnabled {
            communitySegments = []; dislikeEstimate = nil; deArrowTitle = nil
            rebuildSkip()
            if tier == .youTube, let id = item?.ref.id { extras?.cancel(); loadExtras(videoID: id, session: session) }
        }
    }

    // MARK: Lock screen

    private func activateNowPlaying() {
        guard let nowPlaying, tier == .native else { return }
        nowPlaying.activate(skipsItems: app.settings.remoteButtons == .skipItem, step: app.settings.gestures.seekStep)
        updateNowPlaying()
        guard let url = item?.thumbnailURL else { return }
        let session = session
        Task {
            let image = await app.images.image(url, pixels: 600)
            if session == self.session { nowPlaying.setArtwork(image) }
        }
    }

    private func updateNowPlaying() {
        guard let nowPlaying else { return }
        guard tier == .native, let item else { nowPlaying.deactivate(); return }
        nowPlaying.update(.init(title: streamsAreTracks ? selectedStream?.label ?? item.title : item.title, channel: item.channel?.name ?? "",
                                duration: isLive ? nil : duration, position: position, rate: rate, isPlaying: isPlaying, isAudio: !showsVideo))
    }

    private func handle(_ command: NowPlaying.Command) {
        switch command {
        case .play: play()
        case .pause: pause()
        case .toggle: togglePlay()
        case .next: next()
        case .previous: previous()
        case .skip(let seconds): skip(by: seconds)
        case .seek(let time): seek(to: time)
        case .rate(let new): setRate(new)
        }
    }
}
