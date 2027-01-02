import AVKit
import SkerryLogic
import SkerryModel
import SwiftUI

/// Above the picture: back to the app, what kind of playback this is, and where else it can go.
struct NativeHeader: View {
    @Environment(PlayerModel.self) private var player
    /// Only where the details, which have these actions too, are not on screen.
    var showsMenu = false

    var body: some View {
        HStack(spacing: 0) {
            NativeShrinkButton()
            NativeStatus()
            Spacer(minLength: Spacing.s)
            NativeOutputs()
            if showsMenu, let item = player.item {
                Menu { MediaMenu(item: item) } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("player.more")
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Spacing.xs)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private struct NativeShrinkButton: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        IconButton("Shrink the player", symbol: "chevron.down", action: player.minimize).accessibilityIdentifier("player.minimize")
    }
}

/// "Live" or "Saved copy". Empty most of the time.
private struct NativeStatus: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        if player.isLive {
            Label("Live", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(Theme.alert).font(.meta.weight(.semibold))
        } else if player.isPlayingDownload {
            Label("Saved copy", systemImage: "arrow.down.circle.fill").foregroundStyle(Theme.secondaryText).font(.meta)
        }
    }
}

/// AirPlay and Picture in Picture.
private struct NativeOutputs: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        AirPlayButton().frame(width: 44, height: 44)
        if player.showsVideo, AVPictureInPictureController.isPictureInPictureSupported() {
            let isActive = player.isPictureInPictureActive
            IconButton(isActive ? "Bring the picture back" : "Picture in Picture", symbol: isActive ? "pip.exit" : "pip.enter", action: player.togglePictureInPicture)
                .disabled(!isActive && !canStart)
                .accessibilityIdentifier("player.pictureInPicture")
        }
    }

    /// The system says when it is possible, but the model does not pass the news on. It changes together with these two.
    private var canStart: Bool { (player.isPlaying || !player.isBuffering) && player.canStartPictureInPicture }
}

struct NativeTitle: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        if let item = player.item {
            VStack(alignment: .leading, spacing: 2) {
                Text(player.streamsAreTracks ? player.selectedStream?.label ?? item.title : item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(2)
                Text(player.streamsAreTracks ? item.title : item.channel?.name ?? SourceText.name(item.ref)).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Transport

/// Previous, back, play, forward, next.
struct NativeTransport: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var isLarge = false

    var body: some View {
        let step = app.settings.gestures.seekStep
        HStack(spacing: isLarge ? Spacing.xl : Spacing.m) {
            IconButton("Previous", symbol: "backward.end.fill", action: player.nativePrevious).accessibilityIdentifier("player.previous")
            IconButton("Back \(step) seconds", symbol: Self.symbol("gobackward", step), action: player.skipBackward).accessibilityIdentifier("player.back")
            play
            IconButton("Forward \(step) seconds", symbol: Self.symbol("goforward", step), action: player.skipForward).accessibilityIdentifier("player.forward")
            IconButton("Next", symbol: "forward.end.fill", action: player.nativeNext)
                .disabled(!player.nativeHasNext)
                .opacity(player.nativeHasNext ? 1 : 0.35)
                .accessibilityIdentifier("player.next")
        }
        .font(isLarge ? .title2 : .title3)
        .foregroundStyle(Theme.text)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var play: some View {
        let symbol = player.hasEnded ? "arrow.counterclockwise" : player.isPlaying ? "pause.fill" : "play.fill"
        return IconButton(player.hasEnded ? "Play again" : player.isPlaying ? "Pause" : "Play", symbol: symbol, size: 64, action: player.togglePlay)
            .font(isLarge ? .system(size: 44) : .system(size: 36))
            .foregroundStyle(player.isBuffering ? Color.clear : Theme.text)
            .overlay { if player.isBuffering { ProgressView().controlSize(.large).tint(Theme.text).allowsHitTesting(false).accessibilityHidden(true) } }
            .accessibilityValue(player.isBuffering ? "Loading" : "")
            .accessibilityIdentifier("player.playPause")
    }

    /// Symbols with the number in the arrow exist for these steps only.
    private static func symbol(_ name: String, _ step: Int) -> String {
        [5, 10, 15, 30, 45, 60].contains(step) ? "\(name).\(step)" : name
    }
}

/// The middle of the picture: why it stopped, what comes next, or the transport buttons.
struct NativeCenter: View {
    @Environment(PlayerModel.self) private var player
    var isLarge = false

    var body: some View {
        if let failure = player.failure {
            NativeFitting { ErrorState(failure.text) { player.retry() } }
        } else if player.hasEnded {
            NativeFitting { NativeEnded() }
        } else {
            NativeTransport(isLarge: isLarge)
        }
    }
}

/// Scrolls only when the picture is too small for the words, as with very large text.
private struct NativeFitting<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
    }
}

// MARK: - Below the picture

struct NativeDeck: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome

    var body: some View {
        VStack(spacing: 0) {
            NativeProgress(chrome: chrome, isOnPicture: false)
                .padding(.horizontal, player.showsVideo ? 0 : Spacing.l)
                // The line lies on the picture's edge; its touch area reaches a little over it.
                .padding(.top, player.showsVideo ? -NativeProgress.lineTop : 0)
            if !player.showsVideo {
                NativeTransport()
                NativeSkipButton().padding(.top, Spacing.s)
            }
            NativeTools(chrome: chrome).padding(.horizontal, Spacing.s)
        }
        .padding(.bottom, Spacing.xs)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: player.showsVideo ? .infinity : 640)
        // The symbols stay within reach at any size; holding one shows it large.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Everything on the picture in full screen.
struct NativeImmersiveControls: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                NativeShrinkButton()
                NativeTitle().padding(.horizontal, Spacing.s)
                Spacer(minLength: Spacing.s)
                NativeStatus()
                NativeOutputs()
                IconButton("Lock controls", symbol: "lock.open") { chrome.setLocked(true) }.accessibilityIdentifier("player.lock")
            }
            Spacer(minLength: 0)
            NativeCenter(isLarge: true)
            Spacer(minLength: 0)
            if player.failure == nil {
                NativeProgress(chrome: chrome, isOnPicture: true).padding(.horizontal, Spacing.l)
                NativeTools(chrome: chrome, isOnPicture: true).padding(.horizontal, Spacing.s)
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.text)
        .padding(.vertical, Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Speed, quality or tracks, subtitles, comments, sleep timer, listening and full screen. Lichen marks what is switched on.
struct NativeTools: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    var isOnPicture = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal, showsIndicators: false) { row }
        }
        .font(.body.weight(.medium))
    }

    private var row: some View {
        HStack(spacing: 0) {
            if !player.isLive { speed }
            if player.streams.count > 1 { streams }
            NativeTool("Subtitles", symbol: "captions.bubble", isOn: player.hasSubtitles) { chrome.sheet = .captions }
            if player.showsVideo, !player.isLive { NativeCommentsTool(chrome: chrome) }
            NativeTool("Sleep timer", symbol: "moon.zzz", isOn: player.sleepTimer != nil) { chrome.sheet = .sleep }
            if player.nativeCanListen {
                NativeTool(player.showsVideo ? "Listen without the picture" : "Show the picture", symbol: "headphones", isOn: !player.showsVideo, action: player.nativeToggleListening)
            }
            if player.isMuted { NativeTool("Sound is off. Switch it on", symbol: "speaker.slash", isOn: true, action: player.toggleMute) }
            Spacer(minLength: 0)
            if isOnPicture {
                let fills = player.fillsScreen
                IconButton(fills ? "Show the whole picture" : "Fill the screen", symbol: fills ? "rectangle.compress.vertical" : "rectangle.expand.vertical") {
                    player.fillsScreen = !fills
                    chrome.show(.fills(!fills))
                }
                .accessibilityIdentifier("player.fill")
            }
            if player.showsVideo { NativeFullscreenButton() }
        }
    }

    private var speed: some View {
        NativeTextTool(text: NativeText.speed(player.rate), isOn: player.rate != 1) { chrome.sheet = .speed }
            .accessibilityLabel("Speed, \(NativeText.spokenSpeed(player.rate))")
            .accessibilityIdentifier("player.speed")
    }

    @ViewBuilder private var streams: some View {
        if player.streamsAreTracks {
            NativeTool("Tracks", symbol: "list.number", isOn: false) { chrome.sheet = .streams }
        } else {
            NativeTextTool(text: player.selectedStream?.label ?? "Quality", isOn: false) { chrome.sheet = .streams }
                .accessibilityLabel("Quality, \(player.selectedStream?.label ?? "not chosen yet")")
                .accessibilityIdentifier("player.quality")
        }
    }
}

private struct NativeCommentsTool: View {
    @Environment(AppModel.self) private var app
    var chrome: NativeChrome
    var body: some View {
        NativeTool("Comments on the video", symbol: "text.bubble", isOn: app.settings.bullets.enabled) { chrome.sheet = .comments }
    }
}

private struct NativeFullscreenButton: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        let isOn = player.isFullscreen
        IconButton(isOn ? "Leave full screen" : "Full screen", symbol: isOn ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
            player.setFullscreen(!isOn)
        }
        .accessibilityIdentifier("player.fullscreen")
    }
}

/// A symbol that turns lichen, and fills, while it is on.
private struct NativeTool: View {
    var title: String
    var symbol: String
    var isOn: Bool
    var action: () -> Void

    init(_ title: String, symbol: String, isOn: Bool, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.isOn = isOn; self.action = action
    }

    var body: some View {
        IconButton(title, symbol: symbol, action: action)
            .symbolVariant(isOn ? .fill : .none)
            .foregroundStyle(isOn ? Theme.accent : Theme.text)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A tool whose current value says more than a symbol.
private struct NativeTextTool: View {
    var text: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            // Some sources have long names for a quality; the sheet shows them in full.
            Text(shortText)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .fixedSize()
                .foregroundStyle(isOn ? Theme.accent : Theme.text)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityShowsLargeContentViewer { Text(text) }
    }

    private var shortText: String { text.count > 13 ? String(text.prefix(12)) + "…" : text }
}

// MARK: - Keyboard

/// Shortcuts for a hardware keyboard. Holding Command on an iPad lists them by these names.
struct NativeKeys: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    /// While the user writes in the panel, letters and the space bar are text.
    @State private var isTyping = false

    var body: some View {
        ZStack {
            key("Play or pause", .space, action: player.togglePlay)
            key("Back", .leftArrow) { step(-1) }
            key("Forward", .rightArrow) { step(1) }
            key("Previous", .leftArrow, .command, action: player.nativePrevious)
            key("Next", .rightArrow, .command, action: player.nativeNext)
            key("Full screen", "f") { if player.showsVideo { player.setFullscreen(!player.isFullscreen) } }
            key("Mute", "m") { player.toggleMute(); chrome.show(.muted(player.isMuted)) }
            key("Close", .escape) { if player.isFullscreen { player.setFullscreen(false) } else { player.minimize() } }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        .disabled(isTyping)
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidEndEditingNotification)) { _ in isTyping = false }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidBeginEditingNotification)) { _ in isTyping = true }
        .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidEndEditingNotification)) { _ in isTyping = false }
    }

    private func key(_ title: String, _ key: KeyEquivalent, _ modifiers: EventModifiers = [], action: @escaping () -> Void) -> some View {
        Button(title, action: action).keyboardShortcut(key, modifiers: modifiers)
    }

    private func step(_ direction: Double) {
        if direction < 0 { player.skipBackward() } else { player.skipForward() }
        chrome.show()
    }
}
