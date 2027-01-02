import SkerryLogic
import SkerryModel
import SwiftUI
import UniformTypeIdentifiers

/// The sheets of the native player's tools.
struct NativeSheetView: View {
    @Environment(PlayerModel.self) private var player
    var sheet: NativeChrome.Sheet
    var chrome: NativeChrome

    var body: some View {
        NavigationStack {
            content
                .listStyle(.plain)
                .screen("player.\(sheet.rawValue)", title: title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { chrome.sheet = nil }.accessibilityIdentifier("player.sheetDone") }
                }
        }
        .tint(Theme.accent)
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.background)
    }

    @ViewBuilder private var content: some View {
        switch sheet {
        case .speed: NativeSpeedSheet(chrome: chrome)
        case .streams: NativeStreamsSheet(chrome: chrome)
        case .captions: NativeCaptionsSheet(chrome: chrome)
        case .comments: NativeCommentsSheet(chrome: chrome)
        case .sleep: NativeSleepSheet(chrome: chrome)
        }
    }

    private var title: String {
        switch sheet {
        case .speed: "Speed"
        case .streams: player.streamsAreTracks ? "Tracks" : "Quality"
        case .captions: "Subtitles"
        case .comments: "Comments on the video"
        case .sleep: "Sleep timer"
        }
    }
}

// MARK: - Shared rows

/// One of several answers, with a tick at the chosen one.
private struct NativeChoice: View {
    var title: String
    var detail: String?
    var isChosen: Bool
    var isLoading = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Theme.text)
                    if let detail { Text(detail).font(.meta).foregroundStyle(Theme.secondaryText) }
                }
                Spacer(minLength: 0)
                if isLoading { ProgressView() } else if isChosen { Image(systemName: "checkmark").foregroundStyle(Theme.accent).accessibilityHidden(true) }
            }
            .frame(minHeight: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .plainRow()
    }
}

private struct NativeNote: View {
    var text: String
    var isProblem = false
    init(_ text: String, isProblem: Bool = false) { self.text = text; self.isProblem = isProblem }
    var body: some View {
        Text(text).font(.meta).foregroundStyle(isProblem ? Theme.alert : Theme.secondaryText).plainRow().listRowSeparator(.hidden)
    }
}

/// Closes the sheet and the player, and opens the page where this can be set for good.
private struct NativeSettingsLink: View {
    @Environment(AppModel.self) private var app
    var title: String
    var page: SettingsPage
    var chrome: NativeChrome
    var body: some View {
        Button(title, systemImage: "slider.horizontal.3") { chrome.leaveSheet { app.go(to: .settings(page), in: .settings) } }
            .foregroundStyle(Theme.accent)
            .frame(minHeight: 36)
            .plainRow()
    }
}

// MARK: - Speed

private struct NativeSpeedSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    /// The speed just saved for the channel.
    @State private var saved: Double?
    private let presets = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    var body: some View {
        @Bindable var app = app
        List {
            dial.plainRow()
            chips.plainRow()
            channel
            Toggle(isOn: $app.settings.preservePitch) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep the pitch").foregroundStyle(Theme.text)
                    Text("Off makes voices higher when faster and lower when slower.").font(.meta).foregroundStyle(Theme.secondaryText)
                }
            }
            .plainRow()
        }
    }

    private var dial: some View {
        VStack(spacing: Spacing.s) {
            Text(NativeText.speed(player.rate))
                .font(.system(.largeTitle, design: .serif, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.text)
                .accessibilityHidden(true)
            HStack(spacing: Spacing.s) {
                IconButton("Slower", symbol: "minus") { set(player.rate - 0.05) }
                Slider(value: Binding { player.rate } set: { set($0) }, in: 0.25...4, step: 0.05) { Text("Speed") }
                    .accessibilityValue(NativeText.spokenSpeed(player.rate))
                    .accessibilityIdentifier("player.speedSlider")
                IconButton("Faster", symbol: "plus") { set(player.rate + 0.05) }
            }
            .foregroundStyle(Theme.text)
        }
    }

    private var chips: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Spacing.s)], spacing: Spacing.s) {
            ForEach(presets, id: \.self) { preset in
                let isChosen = abs(player.rate - preset) < 0.001
                Button { set(preset) } label: {
                    Text(NativeText.speed(preset)).monospacedDigit().foregroundStyle(isChosen ? Theme.accent : Theme.text).frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityLabel(NativeText.spokenSpeed(preset))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var channel: some View {
        if let name = player.item?.channel?.name {
            if player.canRememberRate {
                NativeChoice(title: "Always use \(NativeText.speed(player.rate)) for \(name)",
                             detail: saved == player.rate ? "Saved. Everything from here starts at this speed." : "Otherwise the speed lasts until you close the player.",
                             isChosen: saved == player.rate) {
                    player.setRate(player.rate, forChannel: true)
                    saved = player.rate
                }
            } else {
                NativeNote("Follow \(name) to keep a speed for everything from there.")
            }
        }
    }

    /// In steps of 0.05, without the small errors that adding them up would bring.
    private func set(_ rate: Double) { player.setRate((min(max(rate, 0.25), 4) * 20).rounded() / 20) }
}

// MARK: - Quality and tracks

private struct NativeStreamsSheet: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome

    var body: some View {
        ScrollViewReader { scroll in
            List {
                ForEach(Array(player.streams.enumerated()), id: \.element.id) { index, stream in
                    NativeChoice(title: player.streamsAreTracks ? "\(index + 1). \(stream.label)" : stream.label, detail: detail(stream), isChosen: stream == player.selectedStream) {
                        player.select(stream)
                        chrome.sheet = nil
                    }
                    .id(stream.id)
                }
                if !player.streamsAreTracks { NativeSettingsLink(title: "Limits for Wi-Fi and cellular", page: .playback, chrome: chrome) }
            }
            .onAppear { if player.streamsAreTracks, let id = player.selectedStream?.id { scroll.scrollTo(id, anchor: .center) } }
        }
    }

    private func detail(_ stream: StreamOption) -> String? {
        guard !player.streamsAreTracks else { return nil }
        if stream.isAudioOnly { return "Sound only" }
        return stream.isHLS ? "Follows the speed of your connection" : nil
    }
}

// MARK: - Subtitles

private struct NativeCaptionsSheet: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    @State private var loading: CaptionTrack?
    @State private var problem: String?
    @State private var isImporting = false

    private var usesImported: Bool { player.hasSubtitles && player.selectedCaption == nil }

    var body: some View {
        @Bindable var player = player
        List {
            NativeChoice(title: "Off", isChosen: !player.hasSubtitles && loading == nil) { choose(nil) }
            ForEach(player.captions) { track in
                NativeChoice(title: track.label, detail: track.isAutomatic ? "Written by a computer" : nil,
                             isChosen: track == player.selectedCaption && player.hasSubtitles, isLoading: track == loading) { choose(track) }
            }
            if usesImported { NativeChoice(title: chrome.importedCaptions ?? "Your file", detail: "Used for this item only", isChosen: true) {} }
            if player.captions.isEmpty, !usesImported {
                NativeNote(player.isLoadingDetail ? "Looking for subtitles…" : "The publisher offers no subtitles for this. You can add your own file.")
            }
            if let problem { NativeNote(problem, isProblem: true) }
            if player.hasSubtitles {
                Stepper(value: $player.subtitleOffset, in: -120...120, step: 0.25) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Timing").foregroundStyle(Theme.text)
                        Text(offset).font(.meta).foregroundStyle(Theme.secondaryText)
                    }
                }
                .accessibilityValue(offset)
                .plainRow()
            }
            Button("Add a subtitle file…", systemImage: "doc.badge.plus") { isImporting = true }
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 36)
                .plainRow()
                .accessibilityIdentifier("player.importSubtitles")
            NativeSettingsLink(title: "Language, size and colour", page: .subtitles, chrome: chrome)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: NativeFile.subtitleTypes) { result in
            Task { await add(result) }
        }
    }

    private var offset: String {
        let seconds = player.subtitleOffset
        guard seconds != 0 else { return "As in the file" }
        return "\(abs(seconds).formatted(.number.precision(.fractionLength(0...2)))) s \(seconds > 0 ? "later" : "earlier")"
    }

    private func choose(_ track: CaptionTrack?) {
        problem = nil
        loading = track
        Task {
            await player.select(caption: track)
            guard loading == track else { return }
            loading = nil
            // The player's own message would be hidden behind this sheet.
            if track != nil, !player.hasSubtitles { problem = "These subtitles can't be loaded. Check your connection and try again." }
        }
    }

    private func add(_ result: Result<URL, any Error>) async {
        problem = nil
        do {
            let url = try result.get()
            try player.importSubtitles(await NativeFile.read(url))
            chrome.importedCaptions = url.lastPathComponent
        } catch {
            problem = error is SubtitleError ? "Skerry can't read this file. It reads WebVTT (.vtt) and SubRip (.srt) subtitles." : ErrorText(error).message
        }
    }
}

// MARK: - Comments on the video

private struct NativeCommentsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var chrome: NativeChrome
    @State private var message: (text: String, isProblem: Bool)?
    @State private var isImporting = false

    var body: some View {
        @Bindable var app = app
        List {
            Toggle("Show comments on the video", isOn: $app.settings.bullets.enabled)
                .foregroundStyle(Theme.text)
                .plainRow()
                .accessibilityIdentifier("player.commentsToggle")
            if app.settings.bullets.enabled {
                if chrome.isLoadingComments {
                    HStack(spacing: Spacing.m) { ProgressView(); Text("Reading comments…").font(.meta).foregroundStyle(Theme.secondaryText) }.plainRow()
                } else {
                    NativeNote(status)
                }
                if reduceMotion { NativeNote("They stand still, because Reduce Motion is on.") }
            } else {
                NativeNote("Comments that mention a time cross the picture when that time comes.")
            }
            if let message { NativeNote(message.text, isProblem: message.isProblem) }
            Button("Add a comment file…", systemImage: "doc.badge.plus") { isImporting = true }
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 36)
                // The comments on their way would replace the file's.
                .disabled(chrome.isLoadingComments)
                .plainRow()
                .accessibilityIdentifier("player.importComments")
            NativeSettingsLink(title: "Size, speed and lanes", page: .bullets, chrome: chrome)
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: NativeFile.commentTypes) { result in
            Task { await add(result) }
        }
    }

    private var status: String {
        let count = player.timedComments.count
        if count > 0 { return count == 1 ? "1 comment mentions a time." : "\(count) comments mention a time." }
        if player.isLoadingDetail { return "Waiting for the details of this video." }
        return player.detail?.hasComments == true ? "No comment here mentions a time." : "This video has no comments Skerry can read. You can add a file."
    }

    private func add(_ result: Result<URL, any Error>) async {
        message = nil
        do {
            let skipped = try player.importTimedComments(await NativeFile.read(result.get()))
            app.settings.bullets.enabled = true
            if skipped > 0 { message = ("\(skipped) \(skipped == 1 ? "line" : "lines") of the file could not be read.", false) }
        } catch let error as TimedCommentFileError {
            switch error {
            case .notRecognised: message = ("Skerry can't read this file. It reads comment lists in XML or JSON.", true)
            case .damaged(let line): message = ("This file is damaged at line \(line).", true)
            }
        } catch {
            message = (ErrorText(error).message, true)
        }
    }
}

// MARK: - Sleep timer

private struct NativeSleepSheet: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    private let minutes = [5, 10, 15, 20, 30, 45, 60, 90]

    var body: some View {
        List {
            if let timer = player.sleepTimer { running(timer) }
            if !player.isLive {
                NativeChoice(title: "At the end of this \(piece)", isChosen: player.sleepTimer == .endOfItem) { start(.endOfItem) }
            }
            ForEach(minutes, id: \.self) { count in
                NativeChoice(title: Duration.seconds(count * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)), isChosen: false) {
                    start(SleepTimer(after: Double(count * 60), now: .now))
                }
            }
            NativeNote("The sound fades out over the last ten seconds.")
        }
    }

    private var piece: String { player.streamsAreTracks ? "track" : player.item?.kind == .audio ? "episode" : "video" }

    private func running(_ timer: SleepTimer) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            NativeSleepStatus().font(.sectionTitle).foregroundStyle(Theme.text)
            HStack(spacing: Spacing.s) {
                Button("Add 5 minutes") { player.extendSleepTimer(by: 300) }.accessibilityIdentifier("player.sleepExtend")
                Button("Turn off") { player.setSleepTimer(nil) }.accessibilityIdentifier("player.sleepOff")
            }
            .buttonStyle(.secondary)
        }
        .plainRow()
    }

    private func start(_ timer: SleepTimer) {
        player.setSleepTimer(timer)
        chrome.sheet = nil
    }
}

/// On its own, because it changes every second.
private struct NativeSleepStatus: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        if let left = player.sleepRemaining {
            Text("Stops in \(Format.duration(left))").monospacedDigit().accessibilityLabel("Stops in \(Format.spokenDuration(left) ?? "")")
        } else {
            Text("Stops when this ends")
        }
    }
}

// MARK: - Files

private enum NativeFile {
    static var subtitleTypes: [UTType] { ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.text] }
    static var commentTypes: [UTType] { [.xml, .json, .text] }

    /// Reads a small text file the user picked, away from the main thread.
    nonisolated static func read(_ url: URL) async throws -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 20_000_000 else { throw CocoaError(.fileReadTooLarge) }
        return try Data(contentsOf: url)
    }
}
