import SkerryLogic
import SwiftUI

/// How subtitles look and when they show, with a preview.
struct SubtitleSettingsView: View {
    @Environment(AppModel.self) private var app

    /// Languages with many subtitles. Any other code from an imported settings file is listed as well.
    private static let languages = ["ar", "bg", "bn", "ca", "cs", "da", "de", "el", "en", "eo", "es", "et", "eu", "fa", "fi", "fr", "gl", "he", "hi", "hr",
                                    "hu", "id", "is", "it", "ja", "ka", "ko", "lt", "lv", "ms", "nb", "nl", "pl", "pt", "ro", "ru", "sk", "sl", "sr", "sv",
                                    "ta", "th", "tr", "uk", "ur", "vi", "zh-Hans", "zh-Hant"]

    var body: some View {
        @Bindable var app = app
        SettingsForm(.subtitles) {
            SettingsSection("Preview") { SubtitlePreview(style: app.settings.subtitles).listRowSeparator(.hidden) }
            showing($app.settings.subtitles)
            look($app.settings.subtitles)
        }
    }

    private func showing(_ style: Binding<SubtitleStyle>) -> some View {
        SettingsSection("When they show", note: "Subtitles can always be turned on and off in the player. A subtitle file of your own can be added there too.") {
            SettingToggle("Show subtitles by themselves", "Whenever there are some in this language", isOn: style.enabled)
            SettingPicker("Language", selection: style.language, options: [""] + Self.sortedLanguages, name: Self.name)
        }
    }

    private func look(_ style: Binding<SubtitleStyle>) -> some View {
        SettingsSection("Look", note: Config.hasYouTube ? "YouTube's player draws its own subtitles." : nil) {
            SettingSlider("Size", value: style.size, in: 0.5...3, step: 0.1, text: SettingsText.percent)
            SettingPicker("Colour", selection: style.color, options: SubtitleStyle.TextColor.allCases) { color in
                switch color {
                case .white: "White"
                case .yellow: "Yellow"
                }
            }
            SettingPicker("Behind the text", selection: style.background, options: SubtitleStyle.Background.allCases) { background in
                switch background {
                case .none: "Nothing"
                case .shadow: "Shadow"
                case .box: "Dark box"
                }
            }
        }
    }

    private static var sortedLanguages: [String] { languages.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending } }

    private static func name(_ code: String) -> String {
        if code.isEmpty { return "Same as this device" }
        return Locale.current.localizedString(forIdentifier: code) ?? code
    }
}

/// Two lines over a still picture, drawn like `NativeSubtitle` draws them on an upright phone.
private struct SubtitlePreview: View {
    var style: SubtitleStyle

    var body: some View {
        Text("The tide turns at four.\nThen we can walk across.")
            .font(.system(size: 15 * style.size, weight: .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(style.color == .yellow ? Color.yellow : Color.white)
            .shadow(color: .black.opacity(style.background == .shadow ? 1 : 0), radius: 2, y: 1)
            .shadow(color: .black.opacity(style.background == .shadow ? 0.8 : 0), radius: 1)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .background(Color.black.opacity(style.background == .box ? 0.75 : 0), in: .rect(cornerRadius: 6))
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 180, alignment: .bottom)
            .background { SkerryScene() }
            .clipShape(.rect(cornerRadius: Theme.artworkRadius))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview of subtitles")
    }
}
