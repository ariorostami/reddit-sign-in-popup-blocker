import SkerryLogic
import SkerryModel
import SwiftUI

/// What a gesture is changing. Double taps show on their own side of the picture, everything else at the top.
struct NativeHintView: View {
    var hint: NativeChrome.Hint?

    var body: some View {
        ZStack {
            if let hint {
                Label(text(hint), systemImage: symbol(hint))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, Spacing.l)
                    .padding(.vertical, Spacing.s)
                    .background(Theme.surface.opacity(0.92), in: .capsule)
                    .padding(Spacing.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment(hint))
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func alignment(_ hint: NativeChrome.Hint) -> Alignment {
        if case .step(let seconds) = hint { seconds < 0 ? .leading : .trailing } else { .top }
    }

    private func text(_ hint: NativeChrome.Hint) -> String {
        switch hint {
        case .seek(let time, let change): "\(Format.duration(time))  \(change < 0 ? "−" : "+")\(Format.duration(abs(change)))"
        case .step(let seconds): "\(seconds < 0 ? "−" : "+")\(Int(abs(seconds).rounded())) s"
        case .speed(let rate): NativeText.speed(rate)
        case .brightness(let level), .volume(let level): level.formatted(.percent.precision(.fractionLength(0)))
        case .fills(let on): on ? "Fills the screen" : "Shows everything"
        case .muted(let on): on ? "Sound off" : "Sound on"
        }
    }

    private func symbol(_ hint: NativeChrome.Hint) -> String {
        switch hint {
        case .seek(_, let change): change < 0 ? "backward.fill" : "forward.fill"
        case .step(let seconds): seconds < 0 ? "backward.fill" : "forward.fill"
        case .speed: "forward.fill"
        case .brightness: "sun.max.fill"
        case .volume(let level): level == 0 ? "speaker.fill" : "speaker.wave.2.fill"
        case .fills(let on): on ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left"
        case .muted(let on): on ? "speaker.slash.fill" : "speaker.wave.2.fill"
        }
    }
}

/// The subtitle of this moment, in the user's style.
struct NativeSubtitle: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var isLarge: Bool
    /// Makes room for the controls at the bottom.
    var isRaised: Bool

    var body: some View {
        ZStack {
            if let text = player.subtitle {
                styled(text)
                    .padding(.horizontal, Spacing.l)
                    .padding(.bottom, isRaised ? 108 : Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("player.subtitle")
            }
        }
        .allowsHitTesting(false)
    }

    private func styled(_ text: String) -> some View {
        let style = app.settings.subtitles
        let isBox = style.background == .box, hasShadow = style.background == .shadow
        return Text(text)
            .font(.system(size: (isLarge ? 20 : 15) * style.size, weight: .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(style.color == .yellow ? Color.yellow : Color.white)
            .shadow(color: .black.opacity(hasShadow ? 1 : 0), radius: 2, y: 1)
            .shadow(color: .black.opacity(hasShadow ? 0.8 : 0), radius: 1)
            .padding(.horizontal, isBox ? Spacing.s : 0)
            .padding(.vertical, isBox ? Spacing.xs : 0)
            .background(Color.black.opacity(isBox ? 0.75 : 0), in: .rect(cornerRadius: 6))
    }
}

/// Appears while a segment plays that the user wants to be asked about.
struct NativeSkipButton: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        if let offer = player.skipOffer {
            Button(title(offer), systemImage: "forward.end.fill", action: player.acceptSkip)
                .buttonStyle(.primary)
                .transition(.opacity)
                .accessibilityIdentifier("player.skip")
        }
    }

    private func title(_ offer: SkipSpan) -> String {
        let names = Set(offer.segments.filter { $0.category != .custom }.map(\.category.displayName)).sorted()
        return names.isEmpty ? "Skip this part" : "Skip: \(names.formatted(.list(type: .and)))"
    }
}

/// Waiting for data while the controls are hidden.
struct NativeWaiting: View {
    @Environment(NetworkStatus.self) private var network
    var body: some View {
        VStack(spacing: Spacing.m) {
            ProgressView().controlSize(.large).tint(Theme.text).accessibilityLabel("Loading")
            if !network.isOnline { Text("No connection. Waiting for it to return.").font(.subheadline).foregroundStyle(Theme.text) }
        }
        .padding(Spacing.l)
        .allowsHitTesting(false)
    }
}

/// The picture is on a television, so this screen is dark for a reason.
struct NativeExternalNotice: View {
    @Environment(PlayerModel.self) private var player
    @State private var isElsewhere = false

    var body: some View {
        ZStack {
            if isElsewhere {
                Label("Playing on another screen", systemImage: "tv")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .padding(Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .allowsHitTesting(false)
        .task {
            while !Task.isCancelled {
                let now = player.nativePlayer?.isExternalPlaybackActive ?? false
                if now != isElsewhere { isElsewhere = now }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// The item is over and nothing started by itself.
struct NativeEnded: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let queued = player.queue.upcoming.first?.item
        let next = queued ?? player.related.first
        VStack(spacing: Spacing.m) {
            if let next { row(next, isQueued: queued != nil) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) { buttons(next, isQueued: queued != nil) }
                VStack(spacing: Spacing.s) { buttons(next, isQueued: queued != nil) }
            }
        }
        .frame(maxWidth: 440)
        .padding(Spacing.l)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.ended")
    }

    private func row(_ item: MediaItem, isQueued: Bool) -> some View {
        HStack(spacing: Spacing.m) {
            Artwork(item: item).frame(width: item.kind == .audio ? 56 : 96)
            VStack(alignment: .leading, spacing: 2) {
                Text(isQueued ? "Up next" : "Related").font(.meta).foregroundStyle(Theme.secondaryText)
                Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func buttons(_ next: MediaItem?, isQueued: Bool) -> some View {
        Button("Play again", systemImage: "arrow.counterclockwise") { player.play() }.buttonStyle(.secondary).accessibilityIdentifier("player.replay")
        if let next {
            Button(isQueued ? "Play next" : "Play this", systemImage: "play.fill") { if isQueued { player.next() } else { app.open(next) } }
                .buttonStyle(.primary)
                .accessibilityIdentifier("player.playUpNext")
        }
    }
}
