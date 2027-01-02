import SkerryLogic
import SwiftUI

/// Gestures on Skerry's own player.
struct GestureSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        SettingsForm(.gestures) {
            seeking($app.settings.gestures)
            sliding($app.settings.gestures)
            picture($app.settings.gestures)
        }
    }

    private func seeking(_ gestures: Binding<GestureSettings>) -> some View {
        SettingsSection("Moving in time", note: "The jump also applies to the player's buttons and the lock screen.") {
            SettingToggle("Double-tap a side to jump", "Left goes back, right goes forward", isOn: gestures.doubleTapToSeek)
            Stepper(value: gestures.seekStep, in: 5...60, step: 5) {
                SettingLabel("Jump", SettingsText.seconds(Double(gestures.wrappedValue.seekStep)))
            }
            SettingToggle("Drag sideways to move through the video", isOn: gestures.swipeToSeek)
            SettingToggle("Press and hold to speed up", isOn: gestures.longPressToSpeedUp)
            if gestures.wrappedValue.longPressToSpeedUp {
                SettingSlider("Speed while holding", value: gestures.longPressSpeed, in: 1.25...4, step: 0.25, text: SettingsText.speed)
            }
        }
    }

    private func sliding(_ gestures: Binding<GestureSettings>) -> some View {
        SettingsSection("Sliding up and down", note: "In full screen only.") {
            SettingToggle("Brightness on the left", isOn: gestures.brightness)
            SettingToggle("Volume on the right", isOn: gestures.volume)
        }
    }

    private func picture(_ gestures: Binding<GestureSettings>) -> some View {
        SettingsSection("The picture", note: Config.hasYouTube ? "These gestures work in Skerry's player. YouTube's player has its own." : nil) {
            SettingToggle("Pinch to fill the screen", isOn: gestures.pinchToFill)
            SettingToggle("Swipe down to shrink the player", isOn: gestures.swipeDownToClose)
        }
    }
}
