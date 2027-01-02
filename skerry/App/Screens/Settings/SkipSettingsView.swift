import SkerryLogic
import SkerrySources
import SwiftUI

/// What happens at each kind of segment, SponsorBlock's consent, and where trims are set.
struct SkipSettingsView: View {
    @Environment(AppModel.self) private var app
    private static let licenseURL = URL(string: "https://creativecommons.org/licenses/by-nc-sa/4.0/")!
    private static let siteURL = URL(string: "https://sponsor.ajay.app/")!

    var body: some View {
        @Bindable var app = app
        SettingsForm(.skipping) {
            own($app.settings)
            if Config.hasYouTube {
                consent($app.settings)
                if app.settings.sponsorBlockEnabled { community($app.settings.skipModes) }
            }
            notices($app.settings)
            trims
        }
    }

    private func own(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Your own segments", note: "Mark a part of anything you play in the player's Segments section. It stays on this device and in your backups.") {
            SkipModeRow(category: .custom, modes: settings.skipModes)
        }
    }

    private func consent(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("SponsorBlock", note: "For YouTube videos. When you open one, Skerry asks sponsor.ajay.app with the first five characters of a scrambled video ID. Many videos share them, so the service can't tell which one you opened. It does see your IP address.") {
            SettingToggle("Use segments marked by others", isOn: settings.sponsorBlockEnabled).accessibilityIdentifier("skipping.sponsorBlock")
            SettingLink("About SponsorBlock", SponsorBlockClient.attribution, url: Self.siteURL)
            SettingLink("Data licence", SponsorBlockClient.licenseName, url: Self.licenseURL)
        }
    }

    private func community(_ modes: Binding<[SkipCategory: SkipMode]>) -> some View {
        SettingsSection("What to do with each kind", note: "“On the line” only colours the progress line. Some segments ask for silence instead of a skip; those are muted when set to Automatic.") {
            ForEach(SkipCategory.allCases.filter { $0 != .custom }, id: \.self) { SkipModeRow(category: $0, modes: modes) }
        }
    }

    private func notices(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("After a skip") {
            SettingToggle("Say what was skipped", "With a button to go back", isOn: settings.showSkipNotice)
        }
    }

    private var trims: some View {
        SettingsSection("Trims", note: "A trim leaves out the same number of seconds at the start or end of every episode, such as a theme tune or closing credits. Each show has its own: open its options in Subscriptions. Trims always skip without asking.") {
            NavigationLink(value: Route.subscriptions) { Text("Choose a show").foregroundStyle(Theme.text) }
        }
    }
}

private struct SkipModeRow: View {
    var category: SkipCategory
    @Binding var modes: [SkipCategory: SkipMode]

    var body: some View {
        SettingPicker(category.displayName, explanation, color: Waterline.color(for: category), selection: mode, options: options, name: name)
    }

    private var mode: Binding<SkipMode> {
        Binding(get: {
            let mode = modes[category] ?? .off
            if options.contains(mode) { return mode }
            return category == .highlight ? .button : .showOnly
        }, set: { modes[category] = $0 })
    }

    /// Not every mode means something for every kind: a highlight is a moment to jump to, and "exclusive access" labels a whole video.
    private var options: [SkipMode] {
        switch category {
        case .highlight: [.off, .button]
        case .exclusiveAccess: [.off, .showOnly]
        default: SkipMode.allCases
        }
    }

    private func name(_ mode: SkipMode) -> String {
        switch mode {
        case .off: "Ignore"
        case .showOnly: category == .exclusiveAccess ? "Show a label" : "On the line"
        case .button: category == .highlight ? "Offer a jump" : "Offer a skip"
        case .automatic: "Automatic"
        }
    }

    private var explanation: String? {
        switch category {
        case .sponsor: "Paid promotion"
        case .selfpromo: "The channel's own merchandise, memberships or other channels"
        case .interaction: "Asking you to like, follow or comment"
        case .intro: "Opening animation or pause without content"
        case .outro: "End cards and credits"
        case .preview: "Clips of what is coming or what came before"
        case .hook: "Teasers and greetings at the start"
        case .filler: "Tangents and jokes. Often skips more than you'd like"
        case .offTopicMusic: "Parts of a music video without music"
        case .exclusiveAccess: "Made with free or early access to what it shows"
        case .highlight: "The moment most people came for"
        case .custom: nil
        }
    }
}
