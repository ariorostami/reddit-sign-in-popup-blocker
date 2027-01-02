import SkerryLogic
import SwiftUI
import UIKit

/// Timed comments over Skerry's own player, with a moving preview.
struct BulletSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        SettingsForm(.bullets) {
            SettingsSection("Preview") { BulletPreview(settings: app.settings.bullets).listRowSeparator(.hidden) }
            SettingsSection(note: "A comment that names a time, such as 12:40, crosses the picture at that moment. You can also add a file of timed comments in the player. Filters and blocked people apply." +
                            (Config.hasYouTube ? " Nothing is ever drawn over YouTube's player." : "")) {
                SettingToggle("Show comments over the video", isOn: $app.settings.bullets.enabled)
            }
            look($app.settings.bullets)
        }
    }

    private func look(_ bullets: Binding<BulletSettings>) -> some View {
        SettingsSection("Look", note: "On a small picture fewer lines may fit. With Reduce Motion on, comments appear in place instead of crossing.") {
            SettingSlider("Size", value: bullets.size, in: 0.5...2, step: 0.1, text: SettingsText.percent)
            SettingSlider("Opacity", value: bullets.opacity, in: 0.1...1, step: 0.05, text: SettingsText.percent)
            SettingSlider("Time to cross", value: bullets.duration, in: 3...20, step: 1, text: SettingsText.seconds)
            Stepper(value: bullets.lanes, in: 1...20) {
                SettingLabel("Lines at once", bullets.wrappedValue.lanes == 1 ? "1 line" : "\(bullets.wrappedValue.lanes) lines")
            }
        }
    }
}

/// A short loop of invented comments, placed and sized as `NativeBullets` does on a small picture.
private struct BulletPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    var settings: BulletSettings
    @State private var start = Date.now

    private static let lines: [(time: Double, text: String)] = [
        (0, "what a place"), (0.3, "is that a seal?"), (0.9, "it is a rock"), (1.4, "the rock just moved"), (2.1, "seal!"),
        (2.6, "best light of the day"), (3.3, "hello from Bergen"), (3.9, "turn the sound up here"), (4.6, "12:40 is my favourite part"),
        (5.2, "bring a coat"), (5.8, "how deep is it there?"), (6.5, "the tide is coming in"),
    ]

    var body: some View {
        SkerryScene()
            .overlay { GeometryReader { geometry in moving(in: geometry.size) } }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Theme.artworkRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of comments over a video")
    }

    private func moving(in size: CGSize) -> some View {
        let font = UIFont.systemFont(ofSize: 14 * settings.size, weight: .semibold)
        let lane = NativeBullets.laneHeight(font.pointSize)
        let lanes = max(min(settings.lanes, Int(size.height * 0.75 / lane)), 1)
        // With Reduce Motion, comments stand still at the top.
        let comments = Self.lines.map { TimedComment(id: $0.text, time: $0.time, text: $0.text, position: reducesMotion ? .top : .scrolling) }
        let layout = BulletLayout(comments, configuration: .init(width: size.width, lanes: lanes, scrollDuration: settings.duration, gap: 24)) {
            ($0.text as NSString).size(withAttributes: [.font: font]).width
        }
        // Starts and ends with an empty picture, so the loop has no jump.
        let length = (layout.bullets.map(\.end).max() ?? settings.duration) + 1
        return TimelineView(.animation(minimumInterval: nil, paused: reducesMotion)) { timeline in
            let time = reducesMotion ? 2.5 : timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: length)
            Canvas { context, _ in
                context.opacity = settings.opacity
                for bullet in layout.visible(at: time) {
                    var shadowed = context
                    shadowed.addFilter(.shadow(color: .black.opacity(0.8), radius: 1, y: 1))
                    shadowed.draw(Text(bullet.comment.text).font(Font(font as CTFont)).foregroundStyle(.white),
                                  at: CGPoint(x: layout.x(of: bullet, at: time), y: CGFloat(bullet.lane) * lane), anchor: .topLeading)
                }
            }
        }
    }
}
