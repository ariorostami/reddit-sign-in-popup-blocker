import SwiftUI

/// Shown before YouTube is used for the first time. Agreeing sets `settings.youTubeTermsAccepted`, closes the sheet and runs `onAccept`.
/// PLACEHOLDER: has the required links, but the author of onboarding owns the words and layout. Keep the name and the init.
struct YouTubeTermsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var onAccept: @MainActor () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                EmptyState("Before you use YouTube", message: "Skerry plays YouTube with YouTube's own player. By going on you agree to YouTube's Terms of Service. Google's Privacy Policy says what Google collects.", symbol: "play.rectangle")
                Link("YouTube Terms of Service", destination: Config.youTubeTermsURL)
                Link("Google Privacy Policy", destination: Config.googlePrivacyURL)
                Button("Agree and continue") {
                    app.settings.youTubeTermsAccepted = true
                    dismiss()
                    onAccept()
                }
                .buttonStyle(.primary)
                .accessibilityIdentifier("youTubeTerms.accept")
                Button("Not now") { dismiss() }.foregroundStyle(Theme.secondaryText).frame(minHeight: 44)
            }
            .padding(Spacing.l)
        }
        .screen("youTubeTerms", title: "YouTube")
    }
}
