import SkerryLogic
import SkerryModel
import SwiftUI
import UIKit

/// Comments that mention a time, moving over the picture when that time comes. Native tier only.
/// With Reduce Motion they stand still at the top instead. VoiceOver finds the same comments in the list below the picture.
struct NativeBullets: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var chrome: NativeChrome
    @State private var layout: BulletLayout?

    /// A new layout is needed when any of this changes.
    private struct Key: Equatable {
        var comments: [TimedComment]
        var size: CGSize
        var settings: BulletSettings
        var standsStill: Bool
    }

    var body: some View {
        let settings = app.settings.bullets
        GeometryReader { geometry in
            ZStack {
                if let layout, !layout.bullets.isEmpty {
                    TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: !player.isPlaying)) { context in
                        NativeBulletCanvas(layout: layout, fontSize: Self.fontSize(settings, in: geometry.size), date: context.date)
                    }
                    .opacity(settings.opacity)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .onChange(of: Key(comments: player.timedComments, size: geometry.size, settings: settings, standsStill: reduceMotion), initial: true) { _, key in
                layout = Self.layout(key)
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: player.detail?.item.ref) { await load() }
    }

    private func load() async {
        guard player.timedComments.isEmpty, player.detail?.hasComments == true else { return }
        chrome.isLoadingComments = true
        await player.loadTimedComments()
        chrome.isLoadingComments = false
    }

    /// Smaller on a small picture.
    private static func fontSize(_ settings: BulletSettings, in size: CGSize) -> CGFloat { (size.height < 300 ? 14 : 18) * settings.size }

    /// Comments from files bring their own sizes. The lanes are as high as the largest one allowed.
    static let largestScale = 1.25
    static func scale(_ comment: TimedComment) -> CGFloat { min(max(comment.scale, 0.7), largestScale) }
    static func laneHeight(_ fontSize: CGFloat) -> CGFloat { fontSize * largestScale * 1.25 }

    private static func layout(_ key: Key) -> BulletLayout {
        let fontSize = fontSize(key.settings, in: key.size)
        // The lowest quarter belongs to subtitles.
        let fitting = Int(key.size.height * 0.75 / laneHeight(fontSize))
        let comments = key.comments.map { comment in
            var comment = comment
            comment.text = comment.text.replacing("\n", with: " ")
            if key.standsStill { comment.position = .top }
            return comment
        }
        let configuration = BulletLayout.Configuration(width: key.size.width, lanes: min(key.settings.lanes, max(fitting, 1)), scrollDuration: key.settings.duration, gap: 24)
        return BulletLayout(comments, configuration: configuration) { comment in
            let font = UIFont.systemFont(ofSize: fontSize * scale(comment), weight: .semibold)
            return (comment.text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        }
    }
}

/// One frame. Where everything is follows from the player's time alone, so pausing, seeking and speed need no extra work.
private struct NativeBulletCanvas: View {
    @Environment(PlayerModel.self) private var player
    var layout: BulletLayout
    var fontSize: CGFloat
    /// Makes this view new for every frame.
    var date: Date

    var body: some View {
        let time = time
        Canvas { context, _ in
            context.addFilter(.shadow(color: .black.opacity(0.9), radius: 1.5, x: 0, y: 0.5))
            for bullet in layout.visible(at: time) {
                let text = Text(bullet.comment.text)
                    .font(.system(size: fontSize * NativeBullets.scale(bullet.comment), weight: .semibold))
                    .foregroundStyle(bullet.comment.color.map { Color(hex: $0) } ?? .white)
                let corner = CGPoint(x: layout.x(of: bullet, at: time), y: Double(bullet.lane) * NativeBullets.laneHeight(fontSize))
                context.draw(text, at: corner, anchor: .topLeading)
            }
        }
    }

    /// `position` changes four times a second, which is too coarse for movement. While playing, the system player knows the exact time in between.
    private var time: Double {
        if player.isPlaying, let now = player.nativePlayer?.currentTime().seconds, now.isFinite { return now }
        return player.position
    }
}
