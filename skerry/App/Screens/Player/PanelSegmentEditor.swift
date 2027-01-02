import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import SwiftUI

/// A segment while the user marks it.
struct PanelSegmentDraft {
    enum Kind: Equatable {
        /// For this device. The id is that of the segment being changed.
        case own(UUID?)
        /// For SponsorBlock.
        case community
    }
    var media: MediaRef
    var kind: Kind
    var start: Double
    var end: Double
    var label = ""
    var category = SponsorBlockCategory.sponsor
    var action = SponsorBlockAction.skip
    var isReviewed = false

    /// Which times matter: a highlight has one, a label for the whole video none.
    var submission: SponsorBlockDraft {
        switch action {
        case .full: SponsorBlockDraft(start: 0, end: 0, category: category, action: action)
        case .poi: SponsorBlockDraft(start: start, end: start, category: category, action: action)
        case .skip, .mute, .chapter: SponsorBlockDraft(start: start, end: end, category: category, action: action)
        }
    }
}

/// Marks a segment right under the video, which stays visible and can be played meanwhile.
/// What goes to SponsorBlock is shown once more before it is sent.
struct PanelSegmentEditor: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Binding var draft: PanelSegmentDraft
    var close: () -> Void
    @State private var problem: ErrorText?
    @State private var isSending = false

    private var isCommunity: Bool { draft.kind == .community }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text(title).font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            if draft.isReviewed { review } else { form }
            if let problem {
                Text("\(problem.title). \(problem.message)").font(.subheadline).foregroundStyle(Theme.alert).accessibilityIdentifier("segments.problem")
            }
            buttons
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("segments.editor")
    }

    private var title: String {
        switch draft.kind {
        case .own(nil): "Mark a part to skip"
        case .own: "Change the segment"
        case .community: draft.isReviewed ? "Check before sending" : "Mark a segment for everyone"
        }
    }

    // MARK: Form

    @ViewBuilder private var form: some View {
        if isCommunity { pickers } else {
            TextField("Name, such as “Intro” (optional)", text: $draft.label)
                .textFieldStyle(.plain)
                .submitLabel(.done)
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: 44)
                .background(Theme.surface, in: .rect(cornerRadius: Theme.artworkRadius))
                .accessibilityIdentifier("segments.name")
        }
        if draft.action != .full || !isCommunity {
            PanelTimeField(title: isCommunity && draft.action == .poi ? "Moment" : "Start", seconds: $draft.start)
            if !isCommunity || draft.action != .poi { PanelTimeField(title: "End", seconds: $draft.end) }
        }
        if let hint { Text(hint).font(.meta).foregroundStyle(Theme.secondaryText) }
    }

    @ViewBuilder private var pickers: some View {
        Picker("Kind", selection: $draft.category) {
            // Chapters need standing with SponsorBlock that a new contributor doesn't have.
            ForEach(SponsorBlockCategory.allCases.filter { $0 != .chapter }) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
        .frame(minHeight: 44)
        .onChange(of: draft.category) { if !draft.category.actions.contains(draft.action) { draft.action = draft.category.actions[0] } }
        .accessibilityIdentifier("segments.category")
        if draft.category.actions.count > 1 {
            Picker("What to do", selection: $draft.action) {
                ForEach(draft.category.actions, id: \.self) { Text(Self.name(of: $0)).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private static func name(of action: SponsorBlockAction) -> String {
        switch action {
        case .skip: "Skip"
        case .mute: "Mute"
        case .full: "Whole video"
        case .poi: "Jump to it"
        case .chapter: "Chapter"
        }
    }

    private var isValid: Bool {
        guard isCommunity else { return draft.start < draft.end }
        return player.duration.map { draft.submission.isValid(videoDuration: $0) } ?? false
    }

    private var hint: String? {
        if isCommunity, draft.action == .full { return "Labels the video as a whole. Nothing is skipped." }
        if !isValid { return "The end has to come after the start." }
        return "Play to the right place and tap Now, or type a time."
    }

    // MARK: Review

    @ViewBuilder private var review: some View {
        let segment = draft.submission
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            PanelDot(color: Color(hex: segment.category.colorHex) ?? Theme.mark)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(segment.category.displayName): \(Self.name(of: segment.action).lowercased())").font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                switch segment.action {
                case .full: EmptyView()
                case .poi: Text("At \(PanelTime.text(segment.start))").font(.clock).foregroundStyle(Theme.secondaryText)
                case .skip, .mute, .chapter: Text(PanelTime.range(segment.start, segment.end)).font(.clock).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .accessibilityElement(children: .combine)
        if segment.action != .full {
            HStack(spacing: Spacing.s) {
                Button("Play the start") { watch(segment.start) }.buttonStyle(.secondary)
                if segment.action != .poi { Button("Play the end") { watch(segment.end) }.buttonStyle(.secondary) }
            }
        }
        LinkedText("This sends the segment, the video's ID and length, Skerry's version and a random ID made for this device to SponsorBlock. It becomes public data under \(SponsorBlockClient.licenseName). Please follow the guidelines: https://wiki.sponsor.ajay.app/w/Guidelines")
            .font(.meta).foregroundStyle(Theme.secondaryText)
    }

    private func watch(_ time: Double) {
        player.seek(to: max(time - 3, 0))
        player.play()
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: Spacing.s) {
            if isSending {
                ProgressView().frame(minWidth: 88, minHeight: 48).accessibilityLabel("Sending")
            } else {
                Button(isCommunity ? draft.isReviewed ? "Send" : "Review" : "Save", action: confirm)
                    .buttonStyle(.primary)
                    .disabled(!isValid)
                    .accessibilityIdentifier("segments.confirm")
                Button(draft.isReviewed ? "Back" : "Cancel") {
                    problem = nil
                    if draft.isReviewed { draft.isReviewed = false } else { close() }
                }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("segments.cancel")
            }
        }
    }

    private func confirm() {
        problem = nil
        switch draft.kind {
        case .own(let id): save(UserSegment(id: id ?? UUID(), media: draft.media, start: draft.start, end: draft.end, label: draft.label.trimmingCharacters(in: .whitespaces)))
        case .community: if draft.isReviewed { send(draft.submission) } else { draft.isReviewed = true }
        }
    }

    private func save(_ segment: UserSegment) {
        Task {
            guard await app.withStore({ try await $0.save(segment) }) != nil else { return }
            await player.reloadSegments()
            app.show("Segment saved")
            close()
        }
    }

    private func send(_ segment: SponsorBlockDraft) {
        isSending = true
        Task {
            do {
                try await player.submit([segment])
                app.show("Segment sent. It appears here when you open the video again")
                close()
            } catch { problem = ErrorText(error) }
            isSending = false
        }
    }
}

/// A time that can be typed, nudged, or taken from the player.
private struct PanelTimeField: View {
    @Environment(PlayerModel.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize
    var title: String
    @Binding var seconds: Double
    @State private var text = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs)) : AnyLayout(HStackLayout(spacing: Spacing.s))
        layout {
            Text(title).font(.subheadline).foregroundStyle(Theme.text).frame(minWidth: 64, alignment: .leading).accessibilityHidden(true)
            HStack(spacing: 0) {
                IconButton("\(title) half a second earlier", symbol: "minus") { set(seconds - 0.5) }
                field
                IconButton("\(title) half a second later", symbol: "plus") { set(seconds + 0.5) }
            }
            .foregroundStyle(Theme.text)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.artworkRadius))
            Button("Now") { set(player.position) }
                .buttonStyle(.secondary)
                .accessibilityLabel("Set \(title.lowercased()) to the current time")
        }
        .onChange(of: seconds, initial: true) { if !isTyping { text = PanelTime.text(seconds) } }
        .onChange(of: text) { if isTyping, let typed = PanelTime.seconds(text) { seconds = clamped(typed) } }
        .onChange(of: isTyping) { if !isTyping { text = PanelTime.text(seconds) } }
    }

    private var field: some View {
        TextField(title, text: $text)
            .textFieldStyle(.plain)
            .font(.body.monospacedDigit())
            .multilineTextAlignment(.center)
            .keyboardType(.numbersAndPunctuation)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($isTyping)
            .frame(minWidth: 72, maxWidth: 120, minHeight: 44)
            .accessibilityLabel(title)
            .accessibilityIdentifier("segments.\(title.lowercased())")
    }

    private func set(_ time: Double) {
        seconds = clamped(time)
        text = PanelTime.text(seconds)
    }

    private func clamped(_ time: Double) -> Double { min(max(time, 0), player.duration ?? .infinity) }
}
