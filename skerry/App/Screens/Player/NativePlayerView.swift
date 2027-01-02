import SkerryLogic
import SkerryModel
import SwiftUI

/// The full player for everything but YouTube.
///
/// Upright, the controls that matter stay below the picture and only the transport buttons lie on it. Full screen, everything lies on the picture and hides by itself.
/// On a wide screen the details stand beside the picture. Sound-only items show their artwork instead of a picture, with all controls in view.
struct NativePlayerView: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var chrome = NativeChrome()
    @State private var pictureRatio: CGFloat = 16.0 / 9

    private enum Arrangement { case stacked, beside, immersive, listening }
    private let panelWidth: CGFloat = 400

    /// Only a phone held sideways is this low.
    private var isLow: Bool { heightClass == .compact }
    private var isImmersive: Bool { (isLow || player.isFullscreen) && player.showsVideo }

    var body: some View {
        GeometryReader { geometry in
            arranged(arrangement(geometry.size), in: geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background { (isImmersive ? Color.black : Theme.background).ignoresSafeArea() }
        .background { NativeKeys(chrome: chrome) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.player")
        .accessibilityAction(.escape) { player.minimize() }
        .accessibilityAction(.magicTap) { player.togglePlay() }
        .onChange(of: [player.isPlaying, player.isBuffering], initial: true) { measurePicture() }
        .modifier(NativeLifeCycle(chrome: chrome, isLow: isLow, isImmersive: isImmersive))
        .sheet(item: $chrome.sheet, onDismiss: { chrome.sheetClosed() }) { sheet in
            NativeSheetView(sheet: sheet, chrome: chrome)
        }
    }

    private func arrangement(_ size: CGSize) -> Arrangement {
        if isImmersive { return .immersive }
        if isLow { return .listening }
        return size.width >= 900 && size.width > size.height ? .beside : .stacked
    }

    @ViewBuilder private func arranged(_ arrangement: Arrangement, in size: CGSize) -> some View {
        if arrangement == .listening {
            NativeListeningView(chrome: chrome)
        } else {
            // One layout for all three, so that the picture stays the same view and never flickers while turning.
            let outer = arrangement == .beside ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            let height = stageHeight(arrangement, in: size)
            outer {
                VStack(spacing: 0) {
                    if arrangement != .immersive { NativeHeader() }
                    NativeStage(chrome: chrome, isImmersive: arrangement == .immersive)
                        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height ?? .infinity)
                    if arrangement != .immersive { NativeDeck(chrome: chrome) }
                    if arrangement == .beside { Spacer(minLength: 0) }
                }
                if arrangement != .immersive { panel(isBeside: arrangement == .beside) }
            }
        }
    }

    private func panel(isBeside: Bool) -> some View {
        PlayerDetailPanel()
            .frame(maxWidth: isBeside ? panelWidth : .infinity, maxHeight: .infinity)
            .overlay(alignment: isBeside ? .leading : .top) {
                Theme.hairline.frame(width: isBeside ? 1 : nil, height: isBeside ? nil : 1).accessibilityHidden(true)
            }
    }

    /// Nil fills what there is.
    private func stageHeight(_ arrangement: Arrangement, in size: CGSize) -> CGFloat? {
        guard arrangement != .immersive else { return nil }
        let isBeside = arrangement == .beside
        let width = isBeside ? size.width - panelWidth : size.width
        if player.showsVideo { return min(width / pictureRatio, size.height * (isBeside ? 0.72 : 0.5)) }
        let ratio: CGFloat = player.item?.kind == .audio ? 1 : 16.0 / 9
        return min((width - 2 * Spacing.l) / ratio, size.height * (isBeside ? 0.55 : 0.36))
    }

    /// Upright videos get more height. Wide films keep the usual shape and have bars.
    private func measurePicture() {
        guard let ratio = player.nativePictureRatio else { return }
        let new = min(max(CGFloat(ratio), 0.75), 16.0 / 9)
        if abs(new - pictureRatio) > 0.01 { pictureRatio = new }
    }
}

/// Keeps the controls, the screen's direction and the system's bars in step with the player.
@MainActor
private struct NativeLifeCycle: ViewModifier {
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    var chrome: NativeChrome
    var isLow: Bool
    var isImmersive: Bool

    private var staysVisible: Bool {
        !player.isPlaying || voiceOver || switchControl || chrome.sheet != nil || chrome.scrub != nil
    }
    private var hidesBars: Bool { isImmersive && !chrome.isVisible }
    /// The lock belongs to a picture that plays in full screen, and must not hide why it stopped.
    private var needsUnlocking: Bool { !isImmersive || player.hasEnded || player.failure != nil }

    func body(content: Content) -> some View {
        content
            .onChange(of: staysVisible, initial: true) { _, new in chrome.staysVisible = new }
            .onChange(of: player.item?.ref) { chrome.itemChanged() }
            .onChange(of: needsUnlocking) { _, new in if new, chrome.isLocked { chrome.setLocked(false) } }
            // Turning the phone does the same as the full-screen button.
            .onChange(of: isLow, initial: true) { wasLow, isLow in
                if isLow { player.setFullscreen(true) } else if wasLow { player.setFullscreen(false) }
            }
            .onDisappear { chrome.stop(player) }
            .statusBarHidden(hidesBars)
            .persistentSystemOverlays(hidesBars ? .hidden : .automatic)
    }
}

/// Sound on a phone held sideways: artwork on one side, controls on the other.
private struct NativeListeningView: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome

    var body: some View {
        HStack(spacing: Spacing.l) {
            NativeStage(chrome: chrome, isImmersive: false).padding(.vertical, Spacing.s)
            ScrollView {
                VStack(spacing: Spacing.s) {
                    NativeHeader(showsMenu: true)
                    NativeTitle().padding(.horizontal, Spacing.l).frame(maxWidth: .infinity, alignment: .leading)
                    NativeDeck(chrome: chrome)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

// MARK: - The picture and everything on it

struct NativeStage: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    var chrome: NativeChrome
    var isImmersive: Bool

    /// Playback is over or broken, and says so in the middle of the picture.
    private var isStopped: Bool { player.failure != nil || player.hasEnded }
    private var showsControls: Bool { isStopped || (player.showsVideo && chrome.isVisible && !chrome.isLocked) }

    var body: some View {
        ZStack {
            picture
            if player.showsVideo, app.settings.bullets.enabled, !player.isLive { NativeBullets(chrome: chrome) }
            gestures
            Group {
                NativeSubtitle(isLarge: isImmersive, isRaised: isImmersive && showsControls)
                if player.showsVideo { NativeExternalNotice() }
                controls
                NativeHintView(hint: chrome.hint)
            }
            // White on dark over a picture, whatever the appearance.
            .environment(\.colorScheme, player.showsVideo ? .dark : colorScheme)
        }
        .onContinuousHover { phase in if case .active = phase, player.showsVideo { chrome.show() } }
        .animation(.easeInOut(duration: 0.2), value: showsControls)
        .animation(.easeInOut(duration: 0.2), value: player.skipOffer)
    }

    @ViewBuilder private var picture: some View {
        if player.showsVideo {
            ZStack {
                PlayerSurface()
                // The layer still holds the last picture of the item before.
                if player.selectedStream == nil { RemoteImage(url: player.item?.thumbnailURL) { Color.black }.accessibilityHidden(true) }
            }
            .background(Color.black)
            .clipped()
            .ignoresSafeArea(edges: isImmersive ? .all : [])
        } else if let item = player.item {
            Artwork(item: item, showsLength: false, progress: 0)
                .opacity(isStopped ? 0.12 : 1)
                .padding(.horizontal, Spacing.l)
        }
    }

    private var gestures: some View {
        // With the controls hidden, this is how VoiceOver, Voice Control and keyboards get them back.
        let needsButton = player.showsVideo && !chrome.isVisible
        return NativeGestures(player: player, chrome: chrome, settings: app.settings.gestures, isImmersive: isImmersive)
            .ignoresSafeArea(edges: isImmersive ? .all : [])
            .accessibilityElement()
            .accessibilityLabel("Show controls")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { chrome.show() }
            .accessibilityIdentifier("player.showControls")
            .accessibilityHidden(!needsButton)
    }

    @ViewBuilder private var controls: some View {
        if chrome.isLocked {
            if chrome.isVisible { unlock }
        } else {
            if showsControls, player.showsVideo {
                Color.black.opacity(isStopped ? 0.8 : 0.4)
                    .ignoresSafeArea(edges: isImmersive ? .all : [])
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            } else if player.showsVideo, player.isBuffering {
                NativeWaiting()
            }
            if isImmersive {
                if showsControls { NativeImmersiveControls(chrome: chrome).transition(.opacity) }
            } else if showsControls {
                NativeCenter().transition(.opacity)
            }
            if player.showsVideo, !isStopped { skipButton }
        }
    }

    private var skipButton: some View {
        NativeSkipButton()
            .padding(Spacing.l)
            .padding(.bottom, isImmersive && showsControls ? 96 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    private var unlock: some View {
        Button("Unlock controls", systemImage: "lock.fill") { chrome.setLocked(false) }
            .buttonStyle(.secondary)
            .accessibilityIdentifier("player.unlock")
            .padding(Spacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .transition(.opacity)
    }
}
