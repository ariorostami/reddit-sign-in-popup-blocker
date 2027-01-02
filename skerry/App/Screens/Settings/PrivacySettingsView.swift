import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Pausing and clearing what Skerry remembers, and what each service receives.
struct PrivacySettingsView: View {
    @Environment(AppModel.self) private var app
    /// Made when the user first votes on or submits a segment.
    @State private var hasSponsorBlockID = false

    var body: some View {
        @Bindable var app = app
        SettingsForm(.privacy) {
            watching($app.settings)
            searching($app.settings)
            if hasSponsorBlockID { sponsorBlockID }
            SettingsSection("What Skerry receives") {
                Text("Nothing. There is no account, no server of ours and no tracking. Your library stays on this device and in the backups you make of it, including the device's own.")
                    .foregroundStyle(Theme.text)
            }
            SettingsSection("What others receive", note: "Skerry talks to each service directly. Like any website, each one sees your IP address, and that the request comes from Skerry.") {
                ForEach(services) { ServiceRow(service: $0) }
            }
            SettingsSection { SettingLink("Privacy policy", url: Config.privacyPolicyURL) }
        }
        .onAppear { hasSponsorBlockID = app.hasSponsorBlockUserID }
    }

    // MARK: On this device

    private func watching(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Watch history", note: "While paused, Skerry doesn't remember what you play or where you stopped.") {
            SettingToggle("Pause watch history", isOn: settings.historyPaused)
            NavigationLink(value: Route.history) { Text("See history").foregroundStyle(Theme.text) }
            ConfirmButton("Clear watch history", question: "Clear watch history?", message: "The list of what you played will be empty. This can't be undone.",
                          confirm: "Clear history", action: clearHistory)
            ConfirmButton("Clear playback positions", question: "Clear playback positions?",
                          message: "Everything starts from the beginning again, and nothing counts as watched. This can't be undone.",
                          confirm: "Clear positions", action: clearPositions)
        }
    }

    private func searching(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("Searches", note: "Past searches are only used for suggestions while you type.") {
            SettingToggle("Pause search history", isOn: settings.searchHistoryPaused)
            ConfirmButton("Clear searches", question: "Clear searches?", message: "Suggestions from past searches will be gone. This can't be undone.",
                          confirm: "Clear searches", action: clearSearches)
        }
    }

    private var sponsorBlockID: some View {
        SettingsSection("SponsorBlock ID", note: "SponsorBlock connects your votes and segments through this random ID. After deleting it you can no longer change what you sent, and the next vote makes a new one.") {
            ConfirmButton("Delete my SponsorBlock ID", question: "Delete your SponsorBlock ID?", message: "What you sent stays public. This can't be undone.",
                          confirm: "Delete ID") {
                guard app.resetSponsorBlockUserID() else { app.show("This device's Keychain refused. Try again later", symbol: "exclamationmark.triangle"); return }
                hasSponsorBlockID = false
                app.show("SponsorBlock ID deleted", symbol: "trash")
            }
        }
    }

    private func clearHistory() {
        Task { if await app.withStore({ try await $0.clearHistory() }) != nil { app.show("Watch history cleared", symbol: "trash") } }
    }

    private func clearSearches() {
        Task { if await app.withStore({ try await $0.clearSearches() }) != nil { app.show("Searches cleared", symbol: "trash") } }
    }

    private func clearPositions() {
        Task {
            guard await app.withStore({ try await $0.clearPositions() }) != nil else { return }
            app.forgetProgress()
            app.show("Playback positions cleared", symbol: "trash")
        }
    }

    // MARK: Elsewhere

    private var services: [Service] {
        var all: [Service] = app.availableSources.compactMap { source in
            guard let text = Self.receives(source) else { return nil }
            // YouTube is not contacted before the user agrees to its terms.
            let isOn = app.settings.enabledSources.contains(source) && (source != .youtube || app.settings.youTubeTermsAccepted)
            return Service(name: source.displayName, receives: text, isOn: isOn)
        }
        if Config.hasYouTube {
            all += [
                Service(name: "SponsorBlock", receives: "The first five characters of a scrambled video ID for each YouTube video you open. Many videos share them. When you vote or send a segment yourself, also the segment and a random ID made for this device.",
                        isOn: app.settings.sponsorBlockEnabled),
                Service(name: "DeArrow", receives: "The first four characters of a scrambled video ID for each YouTube video you open. It is run by the makers of SponsorBlock.",
                        isOn: app.settings.deArrowEnabled),
                Service(name: "Return YouTube Dislike", receives: "The full ID of each YouTube video you open, so it can tell which one it is.", isOn: app.settings.dislikesEnabled),
            ]
        }
        return all
    }

    private static func receives(_ source: SourceID) -> String? {
        switch source {
        case .peertube: "Your search words go to every server that is on. What you open, and checks for new items, go to the server it is on."
        case .ccc: "Your search words, and the talks and conferences you open."
        case .podcast: "Apple's podcast directory gets your search words and your region. A show's own servers see when its feed is checked and which episodes you play."
        case .archive: "Your search words, and the items you open."
        case .youtube: "YouTube's player tells Google what you watch and keeps Google's cookies. YouTube also sees which channels are checked for new videos. With your own key, searches are made in the name of that key."
        case .local: nil
        }
    }
}

private struct Service: Identifiable {
    var name: String
    var receives: String
    var isOn: Bool
    var id: String { name }
}

private struct ServiceRow: View {
    var service: Service

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(service.name).foregroundStyle(Theme.text)
                Spacer(minLength: Spacing.m)
                Text(service.isOn ? "On" : "Off").foregroundStyle(Theme.secondaryText)
            }
            Text(service.receives).font(.meta).foregroundStyle(Theme.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }
}
