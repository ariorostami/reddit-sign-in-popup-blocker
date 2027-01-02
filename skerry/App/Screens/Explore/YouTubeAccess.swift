import SkerryModel
import SwiftUI

/// What YouTube's lists and searches still wait for.
enum YouTubeAccess: Hashable { case needsTerms, needsKey, ready }

extension AppModel {
    var youTubeAccess: YouTubeAccess {
        if !settings.youTubeTermsAccepted { return .needsTerms }
        return hasAPIKey ? .ready : .needsKey
    }

    func setUpYouTube() {
        if youTubeAccess == .needsTerms { sheet = .youTubeTerms(onAccept: {}) } else { go(to: .settings(.youTube)) }
    }
}

/// Explains why YouTube shows nothing yet, and leads to what is missing. Show it only while access is not `ready`.
struct YouTubeAccessView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.youTubeAccess == .needsTerms {
            EmptyState("YouTube has its own terms", message: "Read them once and agree, and you can open videos and follow channels here. Until then Skerry doesn't contact YouTube.",
                       symbol: "play.rectangle", actionTitle: "Read the terms", action: app.setUpYouTube)
        } else {
            EmptyState("Browsing YouTube needs a key", message: """
                YouTube answers searches and lists only with an API key. You make your own; it is free and stays in this device's Keychain.

                Without one you can still paste or share YouTube links, follow channels and play their videos.
                """, symbol: "key", actionTitle: "Set up a key", action: app.setUpYouTube)
        }
    }
}

/// The same in one line, for the end of a list that leaves YouTube out.
struct YouTubeAccessNote: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(app.youTubeAccess == .needsTerms ? "YouTube is left out until you agree to its terms." : "YouTube is left out. Searching it needs your own free API key.")
                .font(.meta).foregroundStyle(Theme.secondaryText)
            Button(app.youTubeAccess == .needsTerms ? "Read the terms" : "Set up a key", action: app.setUpYouTube).buttonStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
