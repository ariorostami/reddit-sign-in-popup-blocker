import SkerryLogic
import SwiftUI

/// The first launch: what Skerry is, where to look for things, and bringing a library along. Ends by setting `app.hasOnboarded`.
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var page = Page.welcome
    @State private var isImporting = false
    @AccessibilityFocusState private var isTitleFocused: Bool
    @ScaledMetric(relativeTo: .body) private var symbolWidth: CGFloat = 28

    private enum Page: Int, CaseIterable { case welcome, sources, library }

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.l) { content }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(.horizontal, Spacing.xl)
                    .padding(.vertical, Spacing.l)
                    .frame(maxWidth: .infinity)
            }
            // A new page starts at its top.
            .id(page)
            .transition(.opacity)
            .scrollBounceBehavior(.basedOnSize)
            bottom
        }
        .screen("onboarding", title: "Skerry")
        .libraryImporter(isPresented: $isImporting)
        .onChange(of: page) { isTitleFocused = true }
    }

    // MARK: Frame

    /// The waterline shows how far along this is.
    private var top: some View {
        VStack(spacing: 0) {
            HStack {
                if page != .welcome { IconButton("Back", symbol: "chevron.left") { go(-1) } }
                Spacer()
                if page != .library {
                    Button { finish() } label: { Text("Skip").frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                        .buttonStyle(.plain)
                        .accessibilityHint("Starts Skerry. All of this is in Settings too.")
                        .accessibilityIdentifier("onboarding.skip")
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(minHeight: 44)
            .padding(.horizontal, Spacing.l)
            Waterline(progress: Double(page.rawValue + 1) / Double(Page.allCases.count))
        }
    }

    private var bottom: some View {
        Button { page == .library ? finish() : go(1) } label: {
            Text(page == .library ? "Start" : "Continue").frame(maxWidth: 360)
        }
        .buttonStyle(.primary)
        .accessibilityIdentifier(page == .library ? "onboarding.done" : "onboarding.continue")
        .padding(.horizontal, Spacing.xl)
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity)
    }

    private func go(_ step: Int) {
        guard let next = Page(rawValue: page.rawValue + step) else { return }
        withAnimation(reducesMotion ? nil : .easeInOut(duration: 0.25)) { page = next }
    }

    private func finish() { app.hasOnboarded = true }

    // MARK: Pages

    @ViewBuilder private var content: some View {
        switch page {
        case .welcome: welcome
        case .sources: sources
        case .library: library
        }
    }

    @ViewBuilder private var welcome: some View {
        SkerryScene(progress: 0.34).frame(height: 180).clipShape(.rect(cornerRadius: Theme.artworkRadius))
        heading("A quiet place to watch and listen", "Skerry plays open video, podcasts and your own files" + (Config.hasYouTube ? ", and YouTube in YouTube's own player." : "."))
        point("person.crop.circle.badge.xmark", "No account", "Follow channels and shows without signing in anywhere.")
        point("lock", "Your library is yours", "It stays on this device. Nothing is sent to us, because we have no server.")
        point("line.3.horizontal.decrease", "You decide what shows", "Hide words, people and kinds of video you don't want to see.")
    }

    @ViewBuilder private var sources: some View {
        heading("Where should Skerry look?", "These appear in Explore and Search. You can change this at any time in Settings.")
        VStack(spacing: 0) {
            SourceToggles().padding(.vertical, Spacing.m).overlay(alignment: .bottom) { Theme.hairline.frame(height: 0.5) }
        }
    }

    @ViewBuilder private var library: some View {
        if app.subscribedRefs.isEmpty {
            heading("Bring your subscriptions", "Coming from another app? Export your subscriptions or a backup there, save the file to this device, and import it here.")
            point("arrow.left.arrow.right", "NewPipe and PipePipe", "A backup brings subscriptions, groups, playlists and history.")
            point("play.rectangle.on.rectangle", "YouTube", "The subscriptions list from Google Takeout.")
            point("antenna.radiowaves.left.and.right", "Podcast apps", "An OPML file, which most of them can export.")
        } else {
            heading("You're set", "You follow \(app.subscribedRefs.count == 1 ? "1 channel" : "\(app.subscribedRefs.count.formatted()) channels"). What they publish appears in Home. A file from another app can add more.")
        }
        Button("Import a file") { isImporting = true }.buttonStyle(.secondary).accessibilityIdentifier("onboarding.import")
        Text("You can also do this later in Settings, or start with nothing and explore.").font(.meta).foregroundStyle(Theme.secondaryText)
    }

    // MARK: Parts

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title).font(.system(.title, design: .serif, weight: .semibold)).foregroundStyle(Theme.text)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($isTitleFocused)
            Text(text).foregroundStyle(Theme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
            // As wide as the widest symbol, so that the words line up.
            Image(systemName: symbol).foregroundStyle(Theme.mark).frame(width: symbolWidth)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.itemTitle).foregroundStyle(Theme.text)
                Text(text).font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
