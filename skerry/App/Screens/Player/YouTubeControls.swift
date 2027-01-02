import SkerryLogic
import SkerryModel
import SwiftUI

/// Skerry's controls for YouTube. They use the public player commands and never lie over the picture.
struct YouTubeControls: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        VStack(spacing: 0) {
            if let failure = player.failure { problem(failure) } else {
                YouTubeProgress()
                YouTubeMoment()
                YouTubeTransport()
            }
            YouTubeTools()
            if player.sleepTimer != nil { YouTubeSleepRow() }
        }
        .foregroundStyle(Theme.text)
    }

    private func problem(_ failure: PlaybackFailure) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            // Lower than `ErrorState`, which would push the panel off a small iPhone.
            Label(failure.text.title, systemImage: failure.text.symbol).font(.sectionTitle).accessibilityAddTraits(.isHeader)
            Text(failure.text.message).font(.subheadline).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) { fixes(failure) }
                VStack(alignment: .leading, spacing: Spacing.s) { fixes(failure) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.m)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("errorState")
    }

    @ViewBuilder private func fixes(_ failure: PlaybackFailure) -> some View {
        if failure.text.fix == .retry { Button("Try again", action: player.retry).buttonStyle(.secondary) }
        if failure.offersYouTube { Button("Open in YouTube", action: player.openOnYouTube).buttonStyle(.secondary) }
        if player.hasNext { Button("Play the next item", action: player.next).buttonStyle(.secondary) }
    }
}

/// The waterline with chapters and segments. Drag or tap it to move through the video.
private struct YouTubeProgress: View {
    @Environment(PlayerModel.self) private var player
    @State private var target: Double?
    @GestureState private var isDragging = false

    var body: some View {
        GeometryReader { geometry in
            line
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .onTapGesture { location in if let time = moment(at: location.x, geometry.size.width) { player.seek(to: time) } }
                .gesture(drag(geometry.size.width))
        }
        .frame(height: 44)
        // Also reached when the system takes the touch away, which `onEnded` would miss.
        .onChange(of: isDragging) {
            guard !isDragging, let end = target else { return }
            target = nil
            player.seek(to: end)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.skipForward()
            case .decrement: player.skipBackward()
            @unknown default: break
            }
        }
        .accessibilityIdentifier("player.position")
    }

    private var line: some View {
        Waterline(progress: player.fraction, marks: marks, ticks: Waterline.ticks(for: player.chapters, duration: player.duration), height: isDragging ? 7 : 4)
            .clipShape(.capsule)
    }

    private var marks: [Waterline.Mark] {
        var marks = Waterline.marks(for: player.segments, duration: player.duration)
        if let highlight = player.highlight, let duration = player.duration, duration > 0 {
            marks.append(.init(start: highlight / duration, end: highlight / duration + 0.006, color: Theme.text))
        }
        return marks
    }

    private var spoken: String {
        let position = Format.spokenDuration(player.position) ?? ""
        guard let length = player.duration.flatMap({ Format.spokenDuration($0) }) else { return position }
        return "\(position) of \(length)"
    }

    private func moment(at x: CGFloat, _ width: CGFloat) -> Double? {
        guard let duration = player.duration, duration > 0, width > 0 else { return nil }
        return duration * min(max(x / width, 0), 1)
    }

    private func drag(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                guard let time = moment(at: value.location.x, width) else { return }
                target = time
                player.seek(to: time, isFinal: false)
            }
    }
}

/// The clock, what is happening, and the skip button. Its place is kept free, so nothing jumps when it appears.
private struct YouTubeMoment: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s)) : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(clock).font(.clock).foregroundStyle(Theme.secondaryText).accessibilityIdentifier("player.time")
                if let status {
                    Text(status)
                        .font(player.needsTap ? .subheadline.weight(.semibold) : .subheadline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(typeSize.isAccessibilitySize ? 4 : 2)
                        .accessibilityIdentifier("player.status")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            jump
        }
        .frame(minHeight: 48)
        .onChange(of: player.skipOffer) { old, new in
            if old == nil, let new { AccessibilityNotification.Announcement("Skip button for \(Self.names(new))").post() }
        }
    }

    private var clock: String {
        let position = Format.duration(player.position)
        if player.isLive { return "Live" }
        return player.duration.map { "\(position) / \(Format.duration($0))" } ?? position
    }

    private var status: String? {
        if player.needsTap { return "Waiting for you. Tap play to start." }
        if player.isBuffering { return "Loading…" }
        if player.hasEnded { return "Finished" }
        return player.currentChapter?.title
    }

    @ViewBuilder private var jump: some View {
        if let offer = player.skipOffer {
            Button("Skip \(Self.names(offer).lowercased())", action: player.acceptSkip).buttonStyle(.primary).accessibilityIdentifier("player.skipSegment")
        } else if let highlight = player.highlight, highlight > player.position + 1 {
            Button("Jump to highlight", action: player.jumpToHighlight).buttonStyle(.secondary).accessibilityIdentifier("player.highlight")
        }
    }

    private static func names(_ span: SkipSpan) -> String {
        Set(span.segments.map(\.category.displayName)).sorted().formatted(.list(type: .and))
    }
}

private struct YouTubeTransport: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let step = app.settings.gestures.seekStep
        // The symbols with a number exist only for some steps.
        let suffix = [5, 10, 15, 30, 45, 60].contains(step) ? ".\(step)" : ""
        HStack(spacing: 0) {
            IconButton("Previous", symbol: "backward.end.fill", action: player.previous).frame(maxWidth: .infinity)
            IconButton("Back \(step) seconds", symbol: "gobackward\(suffix)", action: player.skipBackward).frame(maxWidth: .infinity)
            IconButton(player.isPlaying ? "Pause" : "Play", symbol: player.isPlaying ? "pause.fill" : "play.fill", size: 56, action: player.togglePlay)
                .font(.largeTitle)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("player.playPause")
            IconButton("Forward \(step) seconds", symbol: "goforward\(suffix)", action: player.skipForward).frame(maxWidth: .infinity)
            IconButton("Next", symbol: "forward.end.fill", action: player.next)
                .disabled(!player.hasNext)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("player.next")
        }
        .font(.title2)
        // Symbols this big need no more growth, and five have to fit next to each other.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: 480)
    }
}

/// Closing, speed, captions, sleep timer and the way out to YouTube.
private struct YouTubeTools: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: 0) {
            IconButton("Close the player", symbol: "chevron.down", action: player.minimize).frame(maxWidth: .infinity).accessibilityIdentifier("player.minimize")
            if !player.availableRates.isEmpty { speed.frame(maxWidth: .infinity) }
            YouTubeCaptionMenu().frame(maxWidth: .infinity)
            sleep.frame(maxWidth: .infinity)
            IconButton("Open in YouTube", symbol: "arrow.up.forward.app", action: player.openOnYouTube).frame(maxWidth: .infinity).accessibilityIdentifier("player.openInYouTube")
        }
        .font(.title3)
        .foregroundStyle(Theme.text)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: 480)
    }

    private static func text(_ rate: Double) -> String { "\(rate.formatted())×" }

    private var speed: some View {
        PanelMenu("Speed", symbol: "gauge.with.dots.needle.50percent", text: Self.text(player.rate), value: "\(player.rate.formatted()) times") {
            Picker("Speed", selection: Binding { player.rate } set: { player.setRate($0) }) {
                ForEach(player.availableRates, id: \.self) { Text(Self.text($0)).tag($0) }
            }
            if player.canRememberRate, let channel = player.item?.channel {
                Button("Always \(Self.text(player.rate)) for \(channel.name)", systemImage: "pin") {
                    player.setRate(player.rate, forChannel: true)
                    app.show("\(channel.name) now plays at \(Self.text(player.rate))")
                }
            }
        }
        .accessibilityIdentifier("player.speed")
    }

    private var sleep: some View {
        PanelMenu("Sleep timer", symbol: player.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill", value: player.sleepTimer == nil ? "Off" : "On") {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
                Button("In \(minutes) minutes") { player.setSleepTimer(SleepTimer(after: Double(minutes) * 60, now: .now)) }
            }
            Button("When this video ends") { player.setSleepTimer(.endOfItem) }
            if player.sleepTimer != nil { Button("Turn off", systemImage: "xmark", role: .destructive) { player.setSleepTimer(nil) } }
        }
        .foregroundStyle(player.sleepTimer == nil ? Theme.text : Theme.accent)
        .accessibilityIdentifier("player.sleepTimer")
    }
}

/// Tells YouTube's player which captions to prefer. It takes this only when its page loads, not for the video that is playing.
private struct YouTubeCaptionMenu: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        PanelMenu("Captions", symbol: app.settings.subtitles.enabled ? "captions.bubble.fill" : "captions.bubble", value: app.settings.subtitles.enabled ? "On" : "Off") {
            Section("Used the next time YouTube's player loads. For this video, use CC in the player.") {
                Toggle("Show captions", isOn: $app.settings.subtitles.enabled)
                Picker("Language", selection: $app.settings.subtitles.language) {
                    Text("Language of this device").tag("")
                    ForEach(languages, id: \.self) { Text(Locale.current.localizedString(forIdentifier: $0) ?? $0).tag($0) }
                }
                .pickerStyle(.menu)
            }
        }
        .accessibilityIdentifier("player.captions")
    }

    private var languages: [String] {
        let common = ["ar", "zh-Hans", "zh-Hant", "cs", "da", "nl", "en", "fi", "fr", "de", "el", "he", "hi", "hu", "id", "it", "ja", "ko", "nb", "fa", "pl", "pt", "ro", "ru",
                      "es", "sv", "th", "tr", "uk", "vi"]
        let chosen = app.settings.subtitles.language
        let all = chosen.isEmpty || common.contains(chosen) ? common : common + [chosen]
        return all.sorted { (Locale.current.localizedString(forIdentifier: $0) ?? $0) < (Locale.current.localizedString(forIdentifier: $1) ?? $1) }
    }
}

/// Counts down. On its own, because it changes twice a second.
private struct YouTubeSleepRow: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        let isTimed = player.sleepTimer?.deadline != nil
        HStack(spacing: Spacing.s) {
            Text(isTimed ? "Pauses in \(Format.duration(player.sleepRemaining ?? 0))" : "Pauses when this video ends")
                .font(.clock).foregroundStyle(Theme.secondaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isTimed { Button("10 more minutes") { player.extendSleepTimer(by: 600) }.buttonStyle(.secondary) }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.sleepStatus")
    }
}
