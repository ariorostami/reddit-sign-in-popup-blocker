import SwiftUI

/// Shown before YouTube is used for the first time. Agreeing sets `settings.youTubeTermsAccepted`, closes the sheet and runs `onAccept`.
struct YouTubeTermsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var onAccept: @MainActor () -> Void = {}

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl) {
                    agreement
                    #if !SKERRY_NO_AD_BLOCK
                    YouTubeAdNotice()
                    #endif
                    links
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(Spacing.l)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
            .screen("youTubeTerms", title: "YouTube")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var agreement: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Before you use YouTube").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Skerry plays YouTube in YouTube's own embedded player. By using it you agree to be bound by YouTube's Terms of Service.")
            Text("While a video is open, Google receives what any website would: your IP address, what you watch and the cookies its player sets. Google's Privacy Policy covers that. Skerry itself collects nothing.")
        }
        .font(.body)
        .foregroundStyle(Theme.text)
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            link("YouTube's Terms of Service", Config.youTubeTermsURL)
            Divider().overlay(Theme.hairline)
            link("Google's Privacy Policy", Config.googlePrivacyURL)
            Divider().overlay(Theme.hairline)
            link("Skerry's privacy policy", Config.privacyPolicyURL)
        }
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) {
            HStack {
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.forward").imageScale(.small).accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .foregroundStyle(Theme.accent)
    }

    private var buttons: some View {
        VStack(spacing: Spacing.xs) {
            Button {
                app.settings.youTubeTermsAccepted = true
                dismiss()
                onAccept()
            } label: { Text("Agree and continue").frame(maxWidth: 360) }
                .buttonStyle(.primary)
                .accessibilityIdentifier("youTubeTerms.accept")
            Button { dismiss() } label: { Text("Not now").frame(minWidth: 88, minHeight: 44).contentShape(.rect) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
                .accessibilityIdentifier("youTubeTerms.decline")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Spacing.l)
        .padding(.top, Spacing.m)
        .background(Theme.background)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 0.5) }
        // The text above scrolls, this doesn't.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}

#if !SKERRY_NO_AD_BLOCK
/// Says what the ad blocker means and switches it off on the spot.
private struct YouTubeAdNotice: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Ads").font(.sectionTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("Skerry blocks the ads in YouTube's player unless you switch that off. Blocking them breaks YouTube's Terms of Service, and creators earn nothing from ads you don't see.")
                .font(.body).foregroundStyle(Theme.text)
            Toggle("Block YouTube ads", isOn: $app.settings.blockYouTubeAds)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .tint(Theme.tide)
                .frame(minHeight: 44)
                .accessibilityIdentifier("youTubeTerms.blockAds")
            Text("You can change this later in Settings, under YouTube.").font(.meta).foregroundStyle(Theme.secondaryText)
        }
    }
}
#endif
