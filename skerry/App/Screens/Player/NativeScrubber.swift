import SkerryLogic
import SkerryModel
import SwiftUI

/// The progress line with its times. On a live stream it says how far behind the stream playback is.
struct NativeProgress: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    var isOnPicture: Bool

    /// From the top of the touch area to the line.
    static let lineTop: CGFloat = 14
    static let lineHeight: CGFloat = 4

    var body: some View {
        if player.isLive {
            NativeLiveRow().padding(.horizontal, isOnPicture ? 0 : Spacing.l).padding(.top, Self.lineTop)
        } else {
            NativeScrubber(chrome: chrome, isOnPicture: isOnPicture)
                .frame(height: 52)
                .overlay(alignment: .top) {
                    NativeClock(chrome: chrome)
                        .padding(.horizontal, isOnPicture || !player.showsVideo ? 0 : Spacing.l)
                        .padding(.top, Self.lineTop + Self.lineHeight + 8)
                        .allowsHitTesting(false)
                }
        }
    }
}

/// The waterline as a slider. Drag along it to seek; moving the finger away from it makes the steps finer, which long episodes need.
private struct NativeScrubber: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome
    var isOnPicture: Bool
    /// Falls back to false by itself when the system calls the drag off, which `onEnded` would miss.
    @GestureState private var isTouching = false
    @State private var lastX: CGFloat?
    @State private var precision = 1.0

    private var time: Double { chrome.scrub ?? player.position }
    private var fraction: Double { player.duration.map { $0 > 0 ? min(max(time / $0, 0), 1) : 0 } ?? 0 }

    var body: some View {
        GeometryReader { geometry in
            line(width: geometry.size.width)
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
                .contentShape(.rect)
                .gesture(drag(width: geometry.size.width))
                .overlay(alignment: .topLeading) { preview(width: geometry.size.width) }
        }
        .onChange(of: isTouching) { _, isTouching in
            guard !isTouching, lastX != nil else { return }
            lastX = nil
            chrome.endScrub(in: player)
        }
        // A tick under the finger at each chapter.
        .sensoryFeedback(trigger: chrome.scrub.flatMap { player.nativeChapter(at: $0) }) { old, new in old != nil && new != nil ? .selection : nil }
        .disabled(player.duration == nil)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue(spokenValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: player.skipForward()
            case .decrement: player.skipBackward()
            @unknown default: break
            }
        }
        .accessibilityActions {
            if !player.chapters.isEmpty {
                Button("Next chapter") { goToChapter(after: true) }
                Button("Previous chapter") { goToChapter(after: false) }
            }
        }
        .accessibilityIdentifier("player.scrubber")
    }

    private func line(width: CGFloat) -> some View {
        let height: CGFloat = isTouching ? 8 : NativeProgress.lineHeight
        let knob: CGFloat = isTouching ? 18 : 12
        return ZStack(alignment: .topLeading) {
            Waterline(progress: fraction, marks: marks, ticks: Waterline.ticks(for: player.chapters, duration: player.duration), height: height, showsTrack: !isOnPicture)
                .background(isOnPicture ? Color.white.opacity(0.3) : .clear)
            if player.duration != nil {
                Circle().fill(Theme.lichen)
                    .frame(width: knob, height: knob)
                    .offset(x: width * CGFloat(fraction) - knob / 2, y: (height - knob) / 2)
            }
        }
        .offset(y: NativeProgress.lineTop)
        .animation(.easeOut(duration: 0.15), value: isTouching)
    }

    /// What is buffered lies under the segments.
    private var marks: [Waterline.Mark] {
        let segments = Waterline.marks(for: player.segments, duration: player.duration)
        guard let duration = player.duration, duration > 0, let end = player.nativeBufferedEnd, end > time else { return segments }
        return [Waterline.Mark(start: fraction, end: end / duration, color: Theme.secondaryText.opacity(0.4))] + segments
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                guard let duration = player.duration, width > 0 else { return }
                let x = value.location.x
                defer { lastX = x }
                guard let before = lastX else {
                    precision = 1
                    chrome.moveScrub(to: Double(min(max(x / width, 0), 1)) * duration, in: player)
                    return
                }
                switch abs(value.location.y - value.startLocation.y) {
                case ..<70: precision = 1
                case ..<140: precision = 0.5
                case ..<210: precision = 0.25
                default: precision = 0.1
                }
                let change = Double((x - before) / width) * duration * precision
                let new = (chrome.scrub ?? player.position) + change
                chrome.moveScrub(to: min(max(new, 0), duration), in: player)
            }
    }

    /// The time and chapter the finger is on, above it.
    @ViewBuilder private func preview(width: CGFloat) -> some View {
        if isTouching, let scrub = chrome.scrub {
            let half = min(110, width / 2)
            VStack(spacing: 2) {
                Text(Format.duration(scrub)).font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
                if let chapter = player.nativeChapter(at: scrub) { Text(chapter.title).font(.meta).foregroundStyle(Theme.secondaryText).lineLimit(1) }
                if precision < 1 { Text(precisionText).font(.meta).foregroundStyle(Theme.mark) }
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.artworkRadius))
            .frame(width: half * 2, height: 90, alignment: .bottom)
            .position(x: min(max(width * CGFloat(fraction), half), width - half), y: NativeProgress.lineTop - 14 - 45)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var precisionText: String { precision == 0.5 ? "Half speed" : precision == 0.25 ? "Quarter speed" : "Fine steps" }

    private var spokenValue: String {
        var parts = [Format.spokenDuration(player.position) ?? ""]
        if let duration = player.duration, let text = Format.spokenDuration(duration) { parts[0] += " of \(text)" }
        if let chapter = player.currentChapter { parts.append(chapter.title) }
        return parts.joined(separator: ", ")
    }

    private func goToChapter(after: Bool) {
        let now = player.position
        let target = after ? player.chapters.first { $0.start > now + 0.5 } : player.chapters.last { $0.start < now - 3 }
        if let target { player.seek(to: target.start) } else if !after { player.seek(to: 0) }
    }
}

/// "0:12 / 40:00", what is buffered, and the chapter.
private struct NativeClock: View {
    @Environment(PlayerModel.self) private var player
    var chrome: NativeChrome

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(time).foregroundStyle(Theme.text).fixedSize().accessibilityIdentifier("player.time")
            if let buffered { Text(buffered).lineLimit(1) }
            Spacer(minLength: 0)
            if let chapter = player.nativeChapter(at: chrome.scrub ?? player.position) { Text(chapter.title).lineLimit(1).layoutPriority(1) }
        }
        .font(.clock)
        .foregroundStyle(Theme.secondaryText)
    }

    private var time: String {
        let now = Format.duration(chrome.scrub ?? player.position)
        guard let duration = player.duration else { return now }
        return "\(now) / \(Format.duration(duration))"
    }

    private var buffered: String? {
        if player.isBuffering { return "Buffering" }
        // Once everything is there, nobody needs to know.
        guard let duration = player.duration, let end = player.nativeBufferedEnd, end < duration - 2, end > player.position + 1 else { return nil }
        return "Buffered to \(Format.duration(end))"
    }
}

/// A live stream has no end to move towards, only a newest moment to return to.
private struct NativeLiveRow: View {
    @Environment(PlayerModel.self) private var player

    var body: some View {
        HStack(spacing: Spacing.m) {
            if let edge = player.nativeLiveEdge, edge - player.position > 20 {
                Text("\(Format.duration(edge - player.position)) behind").font(.clock).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
                Button("Catch up", systemImage: "forward.end") { player.seek(to: edge - 3) }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("player.catchUp")
            } else {
                Text(player.isBuffering ? "Buffering" : "You are watching live").font(.meta).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
            }
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }
}
