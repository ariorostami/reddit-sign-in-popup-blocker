import SwiftUI

/// The first launch. Ends by setting `app.hasOnboarded`.
/// PLACEHOLDER: replace the body, keep the name and the init.
struct OnboardingView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            EmptyState("Skerry", message: "A player for open video, podcasts and your own files.", symbol: "water.waves")
            Button("Start") { app.hasOnboarded = true }.buttonStyle(.primary).accessibilityIdentifier("onboarding.done")
        }
        .screen("onboarding", title: "Skerry")
    }
}
