import SkerryModel
import SkerrySources
import SwiftUI

/// Ads, the API key, consent for services that know more about YouTube videos, terms, and the player's website data.
struct YouTubeSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            #if !SKERRY_NO_AD_BLOCK
            ads
            #endif
            YouTubeKeySection()
            YouTubeServicesSection()
            YouTubeTermsSection()
            YouTubeDataSection()
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .screen("settings.youTube", title: "YouTube")
    }

    #if !SKERRY_NO_AD_BLOCK
    private var ads: some View {
        @Bindable var app = app
        return Section {
            YouTubeSwitch(title: "Block YouTube ads", isOn: $app.settings.blockYouTubeAds,
                          text: "This breaks YouTube's terms and may stop working when YouTube changes its player. A change applies from the next video.")
                .accessibilityIdentifier("youTube.blockAds")
        }
    }
    #endif
}

/// A switch with what it does right below it.
private struct YouTubeSwitch: View {
    var title: String
    @Binding var isOn: Bool
    var text: String

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(title).font(.body).foregroundStyle(Theme.text)
                Text(text).font(.meta).foregroundStyle(Theme.secondaryText)
            }
        }
        // The accent is for what is playing or watched.
        .tint(Theme.tide)
        .plainRow()
    }
}

private struct YouTubeHeading: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.sectionTitle).foregroundStyle(Theme.text).textCase(nil).accessibilityAddTraits(.isHeader)
    }
}

// MARK: API key

private struct YouTubeKeySection: View {
    @Environment(AppModel.self) private var app
    @State private var key = ""
    @State private var check = Check.none
    @FocusState private var isTyping: Bool

    private enum Check: Equatable { case none, running, works, failed(ErrorText) }
    private static let page = URL(string: "https://console.cloud.google.com/apis/library/youtube.googleapis.com")
    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Section {
            explanation
            if app.hasAPIKey { saved } else { entry }
            result
            guide
        } header: { YouTubeHeading("Your API key") }
    }

    private var explanation: some View {
        Text("With a free key of your own, Skerry can search YouTube and show trending videos, comments, descriptions and whole channels. Without one, you can still play links and follow channels.")
            .font(.subheadline).foregroundStyle(Theme.secondaryText).panelRow()
    }

    private var entry: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SecureField("Paste your key", text: $key)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit(save)
                .padding(.horizontal, Spacing.m)
                .frame(minHeight: 48)
                .background(Theme.surface, in: .rect(cornerRadius: Theme.artworkRadius))
                .accessibilityLabel("API key")
                .accessibilityIdentifier("youTube.key")
            Button("Save and test", action: save).buttonStyle(.primary).disabled(trimmed.isEmpty).accessibilityIdentifier("youTube.saveKey")
        }
        .panelRow()
    }

    private var saved: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Label("A key is saved in this device's Keychain", systemImage: "key").font(.body).foregroundStyle(Theme.text)
            HStack(spacing: Spacing.s) {
                Button("Test", action: test).buttonStyle(.secondary).disabled(check == .running).accessibilityIdentifier("youTube.testKey")
                Button("Remove", role: .destructive, action: remove).buttonStyle(.secondary).accessibilityIdentifier("youTube.removeKey")
            }
        }
        .panelRow()
    }

    @ViewBuilder private var result: some View {
        switch check {
        case .none: EmptyView()
        case .running:
            HStack(spacing: Spacing.s) {
                ProgressView()
                Text("Asking YouTube…").font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .panelRow()
        case .works:
            Label("The key works", systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(Theme.mark).accessibilityIdentifier("youTube.keyResult").panelRow()
        case .failed(let error):
            Label("\(error.title). \(error.message)", systemImage: error.symbol)
                .font(.subheadline).foregroundStyle(Theme.alert).accessibilityIdentifier("youTube.keyResult").panelRow()
        }
    }

    private var guide: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: Spacing.m) {
                step(1, "Open the YouTube Data API page in Google Cloud and sign in with a Google account.")
                if let page = Self.page {
                    Link(destination: page) { Text("Open Google Cloud").frame(minHeight: 44).contentShape(.rect) }.foregroundStyle(Theme.accent)
                }
                step(2, "Create a project if you have none. Any name will do, and no payment details are needed.")
                step(3, "Choose Enable for YouTube Data API v3.")
                step(4, "Under Credentials, choose Create credentials, then API key.")
                step(5, "Edit the key and restrict it to YouTube Data API v3. To restrict it to this app too, choose iOS apps and enter \(Config.bundleID).")
                step(6, "Copy the key and paste it here.")
                Text("Google counts what the key is used for, each day, and can link those requests to your Google account. A key normally allows about 100 searches a day. Skerry sends it to Google only.")
                    .font(.meta).foregroundStyle(Theme.secondaryText)
            }
            .padding(.vertical, Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text("How to get a key").font(.body).foregroundStyle(Theme.text).frame(minHeight: 44)
        }
        .tint(Theme.secondaryText)
        .plainRow()
        .accessibilityIdentifier("youTube.keyGuide")
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            Text("\(number)").font(.itemTitle).foregroundStyle(Theme.mark)
            Text(text).font(.subheadline).foregroundStyle(Theme.text).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        isTyping = false
        guard app.setAPIKey(trimmed) else {
            check = .failed(ErrorText(title: "The key wasn't saved", message: "This device's Keychain refused it. Restart the device and try again."))
            return
        }
        key = ""
        test()
    }

    /// Asks for one page of popular videos, which costs one of the key's 10,000 daily units and answers plainly when the key is no good.
    private func test() {
        app.afterTerms(for: .youtube) {
            check = .running
            Task {
                do {
                    _ = try await app.source(.youtube).trending(page: nil)
                    check = .works
                } catch SourceError.notFound {
                    // No chart for this region, but YouTube accepted the key.
                    check = .works
                } catch { check = .failed(ErrorText(error)) }
            }
        }
    }

    private func remove() {
        if app.setAPIKey(nil) {
            check = .none
            app.show("Key removed", symbol: "key.slash")
        } else {
            check = .failed(ErrorText(title: "The key wasn't removed", message: "This device's Keychain refused. Restart the device and try again."))
        }
    }
}

// MARK: Services

/// Other people's services. All are off at first, and each says what it learns.
private struct YouTubeServicesSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        Section {
            YouTubeSwitch(title: "SponsorBlock", isOn: $app.settings.sponsorBlockEnabled,
                          text: "Skips parts that volunteers have marked. When you open a video, five characters of a hash that many videos share are sent to sponsor.ajay.app, so it can't tell which video you opened.")
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("youTube.sponsorBlock")
            credit("\(SponsorBlockClient.attribution) (\(SponsorBlockClient.licenseName))")
            if app.settings.sponsorBlockEnabled {
                Button { app.go(to: .settings(.skipping)) } label: { Text("Choose what to skip").frame(minHeight: 44).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent).plainRow()
            }
            YouTubeSwitch(title: "Estimated dislikes", isOn: $app.settings.dislikesEnabled,
                          text: "Shows an estimate by Return YouTube Dislike. The full ID of every video you open is sent to returnyoutubedislikeapi.com, so that service can see what you watch.")
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("youTube.dislikes")
            credit("\(DislikeClient.attribution) (free to use with credit)")
            YouTubeSwitch(title: "DeArrow titles", isOn: $app.settings.deArrowEnabled,
                          text: "Shows a calmer title by volunteers under the original. When you open a video, four characters of a hash that many videos share are sent to sponsor.ajay.app, so it can't tell which video you opened.")
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("youTube.deArrow")
            credit("\(DeArrowClient.attribution) (\(SponsorBlockClient.licenseName))")
        } header: {
            YouTubeHeading("More about each video")
        } footer: {
            Text("Like any website, these services also see your IP address. Nothing is sent while a switch is off.").font(.meta).foregroundStyle(Theme.secondaryText)
        }
    }

    private func credit(_ text: String) -> some View { LinkedText(text).font(.meta).foregroundStyle(Theme.secondaryText).plainRow() }
}

// MARK: Terms and data

private struct YouTubeTermsSection: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Section {
            if app.settings.youTubeTermsAccepted {
                Text("You agreed to YouTube's Terms of Service.").font(.subheadline).foregroundStyle(Theme.secondaryText).panelRow()
            } else {
                Button("Read and agree") { app.sheet = .youTubeTerms(onAccept: {}) }.buttonStyle(.secondary).panelRow()
            }
            link("YouTube's Terms of Service", Config.youTubeTermsURL)
            link("Google's Privacy Policy", Config.googlePrivacyURL)
            link("Skerry's privacy policy", Config.privacyPolicyURL)
            if app.settings.youTubeTermsAccepted {
                Button { withdraw() } label: { Text("Stop using YouTube").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.alert)
                    .accessibilityHint("Takes back your agreement. Skerry asks again before it next uses YouTube.")
                    .accessibilityIdentifier("youTube.withdraw")
                    .plainRow()
            }
        } header: { YouTubeHeading("Terms and privacy") }
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) { Text(title).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect) }
            .foregroundStyle(Theme.accent)
            .plainRow()
    }

    private func withdraw() {
        if app.player.item?.ref.source == .youtube { app.player.close() }
        app.settings.youTubeTermsAccepted = false
        app.show("Skerry asks again before it uses YouTube", symbol: "play.slash") { app.settings.youTubeTermsAccepted = true }
    }
}

/// Cookies and caches of YouTube's player.
private struct YouTubeDataSection: View {
    @Environment(AppModel.self) private var app
    @State private var isClearing = false

    var body: some View {
        #if !SKERRY_NO_YOUTUBE
        Section {
            Button(isClearing ? "Clearing…" : "Clear YouTube's website data", role: .destructive, action: clear)
                .buttonStyle(.secondary)
                .disabled(isClearing)
                .accessibilityIdentifier("youTube.clearData")
                .panelRow()
        } footer: {
            Text("Removes the cookies and files that YouTube's player has left in Skerry. Your library and your key stay.")
                .font(.meta).foregroundStyle(Theme.secondaryText)
        }
        #endif
    }

    #if !SKERRY_NO_YOUTUBE
    private func clear() {
        isClearing = true
        Task {
            await YouTubeEngine.clearWebsiteData()
            isClearing = false
            app.show("YouTube's website data is cleared", symbol: "trash")
        }
    }
    #endif
}
