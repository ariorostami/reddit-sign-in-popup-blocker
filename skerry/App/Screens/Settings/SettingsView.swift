import SkerryLogic
import SwiftUI

/// The Settings tab: every page, grouped by what it is about.
struct SettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            group("Look and playback", [.appearance, .playback, .gestures, .subtitles, .bullets, .skipping])
            group("What you see", [.sources, .youTube, .feed, .filters, .blocked])
            group("Your data", [.privacy, .storage, .backup])
            group("Skerry", [.about])
        }
        .settingsList()
        .screen("settings", title: "Settings")
    }

    private func group(_ title: String, _ pages: [SettingsPage]) -> some View {
        SettingsSection(title) {
            ForEach(pages.filter(SettingsPage.available.contains)) { page in
                NavigationLink(value: Route.settings(page)) { row(page) }.accessibilityIdentifier("settings.\(page.rawValue)")
            }
        }
    }

    private func row(_ page: SettingsPage) -> some View {
        LabeledContent {
            if let state = state(of: page) { Text(state).foregroundStyle(Theme.secondaryText) }
        } label: {
            Label { Text(page.title).foregroundStyle(Theme.text) } icon: { Image(systemName: page.symbol).foregroundStyle(Theme.mark) }
        }
    }

    /// What is worth knowing without opening the page.
    private func state(of page: SettingsPage) -> String? {
        switch page {
        case .appearance: app.settings.appearance.title
        case .sources: "\(app.enabledSources.count) of \(app.availableSources.count)"
        case .filters: app.filterRules.isEmpty ? nil : "\(app.filterRules.count)"
        case .blocked:
            app.blockedChannels.isEmpty && app.blockedAuthors.isEmpty ? nil : "\(app.blockedChannels.count + app.blockedAuthors.count)"
        case .privacy: app.settings.historyPaused ? "Paused" : nil
        default: nil
        }
    }
}
