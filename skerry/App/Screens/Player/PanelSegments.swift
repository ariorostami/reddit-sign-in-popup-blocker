import SkerryLogic
import SkerryModel
import SkerrySources
import SkerryStore
import SwiftUI

/// Parts to skip: the user's own, and for YouTube those of SponsorBlock.
struct PanelSegments: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var item: MediaItem
    @Binding var draft: PanelSegmentDraft?

    private var isYouTube: Bool { item.ref.source == .youtube }

    var body: some View {
        if let current = draft, current.media == item.ref {
            PanelSegmentEditor(draft: Binding { draft ?? current } set: { if draft != nil { draft = $0 } }, close: { draft = nil }).panelRow()
        } else if !isYouTube {
            button("Mark a part to skip", identifier: "segments.add") { start(.own(nil)) }
        }
        if player.timeSaved >= 1 {
            Text("Skipped \(Duration.seconds(player.timeSaved.rounded()).formatted(.units(allowed: [.minutes, .seconds], width: .wide))) so far.")
                .font(.meta).foregroundStyle(Theme.secondaryText).panelRow()
        }
        if !isYouTube || !player.userSegments.isEmpty { own }
        if isYouTube {
            if app.settings.sponsorBlockEnabled { community } else { invitation }
        }
    }

    // MARK: Own

    @ViewBuilder private var own: some View {
        ForEach(player.userSegments) { segment in
            PanelOwnSegmentRow(segment: segment) {
                draft = PanelSegmentDraft(media: item.ref, kind: .own(segment.id), start: segment.start, end: segment.end, label: segment.label)
            }
            .plainRow()
        }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(ownNote).font(.meta).foregroundStyle(Theme.secondaryText)
            skippingButton
        }
        .panelRow()
    }

    private var ownNote: String {
        if player.userSegments.isEmpty {
            return "Mark an intro, an advert or anything else you don't want to hear again. Your segments stay on this device and in your backups."
        }
        return switch app.settings.skipModes[.custom] ?? .off {
        case .automatic: "Skerry jumps over these by itself."
        case .button: "Skerry shows a skip button when one of these begins."
        case .showOnly: "These are only drawn on the progress line."
        case .off: "Skipping your own segments is switched off in Settings."
        }
    }

    private var skippingButton: some View {
        Button { app.go(to: .settings(.skipping), in: .settings) } label: { Text("Skipping settings").frame(minHeight: 44).contentShape(.rect) }
            .buttonStyle(.plain)
            .font(.subheadline)
            .foregroundStyle(Theme.accent)
    }

    // MARK: SponsorBlock

    @ViewBuilder private var community: some View {
        PanelHighlightRow()
        if player.communitySegments.isEmpty {
            Text("No segments found. Either nobody has marked this video, or SponsorBlock can't be reached.")
                .font(.subheadline).foregroundStyle(Theme.secondaryText).panelRow()
        }
        ForEach(player.communitySegments) { PanelCommunityRow(segment: $0).plainRow() }
        if draft?.media != item.ref, player.duration != nil, !player.isLive {
            button("Mark a segment for everyone", identifier: "segments.submit") { start(.community) }
        }
        VStack(alignment: .leading, spacing: Spacing.xs) {
            LinkedText("\(SponsorBlockClient.attribution) (\(SponsorBlockClient.licenseName))").font(.meta).foregroundStyle(Theme.secondaryText)
            skippingButton
        }
        .panelRow()
    }

    private var invitation: some View {
        EmptyState("SponsorBlock is off", message: "Its volunteers mark sponsors, intros and other parts of YouTube videos, and Skerry can skip them. Settings say what is sent when it is on.",
                   symbol: "forward.end", actionTitle: "YouTube settings") { app.go(to: .settings(.youTube), in: .settings) }
            .panelRow()
    }

    // MARK: Parts

    private func button(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: "plus", action: action).buttonStyle(.secondary).accessibilityIdentifier(identifier).panelRow()
    }

    private func start(_ kind: PanelSegmentDraft.Kind) {
        let now = player.position
        draft = PanelSegmentDraft(media: item.ref, kind: kind, start: now, end: min(now + 15, player.duration ?? .infinity))
    }
}

/// A coloured dot for a category. The outline keeps pale ones visible on a pale ground.
struct PanelDot: View {
    var color: Color
    var body: some View {
        Circle().fill(color).overlay { Circle().strokeBorder(Theme.secondaryText.opacity(0.5), lineWidth: 0.5) }.frame(width: 12, height: 12).accessibilityHidden(true)
    }
}

/// Name and times of a segment. Tapping it plays from its start.
private struct PanelSegmentLabel: View {
    @Environment(PlayerModel.self) private var player
    var name: String
    var times: String
    var note = ""
    var color: Color
    /// Nil when there is no place to go to.
    var start: Double?

    var body: some View {
        Button { if let start { player.seek(to: start) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                PanelDot(color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.body).foregroundStyle(Theme.text)
                    Text(times).font(.clock).foregroundStyle(Theme.secondaryText)
                    if !note.isEmpty { Text(note).font(.meta).foregroundStyle(Theme.secondaryText) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(start == nil)
        .accessibilityElement(children: .combine)
        .accessibilityHint(start == nil ? "" : "Plays from its start")
    }
}

private struct PanelOwnSegmentRow: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var segment: UserSegment
    var edit: () -> Void

    var body: some View {
        HStack(spacing: Spacing.s) {
            PanelSegmentLabel(name: segment.label.isEmpty ? "My segment" : segment.label, times: PanelTime.range(segment.start, segment.end),
                              color: Waterline.color(for: .custom), start: segment.start)
            PanelMenu("Change this segment", symbol: "ellipsis") {
                Button("Edit", systemImage: "pencil", action: edit)
                Button("Delete", systemImage: "trash", role: .destructive, action: delete)
            }
            .foregroundStyle(Theme.secondaryText)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete).tint(Theme.kelp)
            Button("Edit", systemImage: "pencil", action: edit).tint(Theme.slate)
        }
    }

    private func delete() {
        Task {
            await player.deleteSegment(segment.id)
            app.show("Segment deleted", symbol: "trash", undo: {
                Task {
                    await app.withStore { try await $0.save(segment) }
                    await player.reloadSegments()
                }
            })
        }
    }
}

/// On its own, because what the player knows about the highlight changes while it plays.
private struct PanelHighlightRow: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        if let highlight = player.highlight {
            Button("Jump to the highlight at \(Format.duration(highlight))", systemImage: "star", action: player.jumpToHighlight)
                .buttonStyle(.secondary)
                .accessibilityIdentifier("segments.highlight")
                .panelRow()
        }
    }
}

private struct PanelCommunityRow: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var segment: SponsorBlockSegment

    var body: some View {
        HStack(spacing: Spacing.s) {
            PanelSegmentLabel(name: segment.category.displayName, times: times, note: note, color: Color(hex: segment.category.colorHex) ?? Theme.mark,
                              start: segment.action == .full ? nil : segment.start)
            PanelMenu("Vote on this segment", symbol: "ellipsis") {
                Section("Sent to SponsorBlock with a random ID made for this device") {
                    Button("This segment is right", systemImage: "hand.thumbsup") { send(.up) }
                    Button("This segment is wrong", systemImage: "hand.thumbsdown") { send(.down) }
                }
            }
            .foregroundStyle(Theme.secondaryText)
        }
    }

    private var times: String {
        switch segment.action {
        case .full: "The whole video"
        case .poi: "At \(PanelTime.text(segment.start))"
        case .skip, .mute, .chapter: PanelTime.range(segment.start, segment.end)
        }
    }

    private var note: String {
        var parts: [String] = []
        if segment.action == .mute { parts.append("Muted, not skipped") }
        if segment.isLocked { parts.append("Confirmed by a moderator") } else { parts.append(panelCount(segment.votes, "vote")) }
        if let duration = player.duration, !segment.fits(duration: duration) { parts.append("made for another cut of the video") }
        return parts.joined(separator: ", ")
    }

    private func send(_ vote: SponsorBlockVote) {
        Task {
            do {
                try await player.vote(vote, on: segment)
                if vote == .undo { app.show("Vote taken back") } else { app.show("Vote sent", undo: { send(.undo) }) }
            } catch { app.show(error) }
        }
    }
}
