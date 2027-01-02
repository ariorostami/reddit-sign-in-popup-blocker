import SkerryLogic
import SwiftUI

/// Quality, speed, what plays next, and what happens when the app leaves the screen.
struct PlaybackSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        SettingsForm(.playback) {
            quality($app.settings)
            speed($app.settings)
            starting($app.settings)
            next($app.settings)
            away($app.settings)
        }
    }

    private func quality(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Quality", note: "Skerry picks the best version up to this size. Wi-Fi shared from a phone counts as mobile data." +
                        (Config.hasYouTube ? " YouTube's player chooses its own quality." : "")) {
            SettingPicker("On Wi-Fi", selection: settings.qualityOnWiFi, options: VideoQuality.allCases, name: name)
            SettingPicker("On mobile data", selection: settings.qualityOnCellular, options: VideoQuality.allCases, name: name)
        }
    }

    private func name(_ quality: VideoQuality) -> String { quality.maxHeight.map { "Up to \($0)p" } ?? "Automatic" }

    private func speed(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Speed", note: "A show or channel can have its own speed. Set it in the channel's options.") {
            SettingSlider("Normal speed", value: settings.defaultSpeed, in: 0.25...4, step: 0.05, text: SettingsText.speed)
            SettingToggle("Keep the pitch", "Voices sound natural at any speed", isOn: settings.preservePitch)
        }
    }

    private func starting(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Starting") {
            SettingPicker("Play when opened", selection: settings.autoplayOnOpen, options: AutoplayOnOpen.allCases) { choice in
                switch choice {
                case .always: "Always"
                case .wifi: "On Wi-Fi only"
                case .never: "Never"
                }
            }
            SettingToggle("Continue where you left off", "Needs watch history, which you can pause in History and privacy", isOn: settings.resumePlayback)
        }
    }

    @ViewBuilder private func next(_ settings: Binding<AppSettings>) -> some View {
        let plays = settings.wrappedValue.autoplayNext
        SettingsSection("When something ends") {
            SettingToggle("Play the next in the queue", isOn: settings.autoplayNext)
            SettingToggle("Add something related", "When the queue runs out. Your filters apply", isOn: settings.enqueueRelated).disabled(!plays)
            if plays, settings.wrappedValue.enqueueRelated {
                SettingPicker("Longest related item", selection: settings.relatedMaxMinutes, options: [0, 5, 10, 20, 30, 60, 120]) {
                    $0 == 0 ? "Any length" : SettingsText.minutes($0)
                }
            }
        }
    }

    private func away(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Outside the app", note: "Podcasts and other sound always keep playing." +
                        (Config.hasYouTube ? " YouTube always pauses when Skerry leaves the screen, as its terms require." : "")) {
            SettingPicker("Video when you leave", selection: settings.backgroundBehavior, options: BackgroundBehavior.allCases) { choice in
                switch choice {
                case .pip: "Picture in Picture"
                case .audio: "Sound only"
                case .stop: "Pause"
                }
            }
            SettingPicker("Lock screen and headset buttons", selection: settings.remoteButtons, options: RemoteButtons.allCases) { choice in
                switch choice {
                case .seek: "Jump \(settings.wrappedValue.gestures.seekStep) seconds"
                case .skipItem: "Next and previous"
                }
            }
        }
    }
}
