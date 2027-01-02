import SkerryLogic
import SkerryModel
import SwiftUI

/// The tabs, the mini player above them, the full player over everything, and what every screen can call up: sheets and messages.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player

    var body: some View {
        Group {
            if app.hasOnboarded { tabs } else { OnboardingView() }
        }
        .appSheets(inPlayer: false)
        .fullScreenCover(isPresented: Binding { player.presentation == .full } set: { if !$0 { player.minimize() } }) {
            PlayerCover().preferredColorScheme(colorScheme)
        }
        .tint(Theme.accent)
        .preferredColorScheme(colorScheme)
        .onOpenURL { url in
            if url.isFileURL { app.sheet = .importFile(url) } else { app.openLink(url, fallsBackToBrowser: false) }
        }
    }

    private var colorScheme: ColorScheme? {
        switch app.settings.appearance {
        case .system: nil
        case .light: .light
        case .dark, .black: .dark
        }
    }

    private var tabs: some View {
        @Bindable var app = app
        return TabView(selection: $app.tab) {
            ForEach(app.settings.visibleTabs, id: \.self) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { stack(tab) }
            }
        }
    }

    private func stack(_ tab: AppTab) -> some View {
        NavigationStack(path: app.path(for: tab)) {
            root(tab).navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if player.presentation != .hidden { MiniPlayerBar() } }
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, player.presentation == .hidden ? Spacing.s : 76) }
    }

    @ViewBuilder private func root(_ tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView()
        case .explore: ExploreView()
        case .library: LibraryView()
        case .settings: SettingsView()
        }
    }
}

extension AppTab {
    var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .library: "Library"
        case .settings: "Settings"
        }
    }
    var symbol: String {
        switch self {
        case .home: "water.waves"
        case .explore: "binoculars"
        case .library: "books.vertical"
        case .settings: "slider.horizontal.3"
        }
    }
}

/// Builds the screen for a route. Add a case here when `Route` gets one.
struct RouteView: View {
    var route: Route
    var body: some View {
        switch route {
        case .channel(let ref): ChannelView(ref: ref)
        case .playlist(let id): PlaylistView(id: id)
        case .remotePlaylist(let name, let items): RemotePlaylistView(name: name, items: items)
        case .search(let text, let source): SearchView(text: text, source: source)
        case .history: HistoryView()
        case .downloads: DownloadsView()
        case .localFiles: LocalFilesView()
        case .subscriptions: SubscriptionsView()
        case .group(let id): GroupEditorView(id: id)
        case .settings(let page): SettingsPageView(page: page)
        }
    }
}

struct SettingsPageView: View {
    var page: SettingsPage
    var body: some View {
        switch page {
        case .appearance: AppearanceSettingsView()
        case .playback: PlaybackSettingsView()
        case .gestures: GestureSettingsView()
        case .subtitles: SubtitleSettingsView()
        case .bullets: BulletSettingsView()
        case .skipping: SkipSettingsView()
        case .sources: SourceSettingsView()
        case .youTube: YouTubeSettingsView()
        case .feed: FeedSettingsView()
        case .filters: FilterSettingsView()
        case .blocked: BlockedSettingsView()
        case .privacy: PrivacySettingsView()
        case .storage: StorageSettingsView()
        case .backup: BackupSettingsView()
        case .about: AboutView()
        }
    }
}

/// The full player. Which screen it shows depends on the tier of the current item.
private struct PlayerCover: View {
    @Environment(PlayerModel.self) private var player
    var body: some View {
        Group {
            if player.item?.ref.source == .youtube { YouTubePlayerScreen() } else { NativePlayerView() }
        }
        .tint(Theme.accent)
        .background(Theme.background.ignoresSafeArea())
        .overlay(alignment: .bottom) { ToastView().padding(.bottom, Spacing.s) }
        .appSheets(inPlayer: true)
        .onAppear { player.isFullPlayerVisible = true }
        .onDisappear { player.isFullPlayerVisible = false }
    }
}

extension View {
    /// Presents `app.sheet`. The full player needs its own, because a covered view cannot present anything.
    fileprivate func appSheets(inPlayer: Bool) -> some View { modifier(AppSheets(inPlayer: inPlayer)) }

    /// What every screen needs around its content: title, background and the identifier "screen.<name>" for UI tests.
    func screen(_ name: String, title: String) -> some View {
        navigationTitle(title)
            .screenBackground()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("screen.\(name)")
    }
}

private struct AppSheets: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    var inPlayer: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding {
            (player.presentation == .full) == inPlayer ? app.sheet : nil
        } set: { if $0 == nil { app.sheet = nil } }, onDismiss: {
            let next = app.afterSheet
            app.afterSheet = nil
            next?()
        }) { sheet in
            SheetView(sheet: sheet).tint(Theme.accent).presentationBackground(Theme.background)
        }
        .onChange(of: app.sheet != nil) { _, isOpen in if inPlayer { player.sheetCovers(isOpen) } }
    }
}

private struct SheetView: View {
    @Environment(AppModel.self) private var app
    var sheet: Sheet
    var body: some View {
        switch sheet {
        case .addToPlaylist(let items): AddToPlaylistSheet(items: items)
        case .download(let item): DownloadSheet(item: item)
        case .channelOptions(let ref): ChannelOptionsSheet(ref: ref)
        case .report(let target): ReportSheet(target: target)
        case .youTubeTerms(let onAccept): YouTubeTermsView { app.afterSheet = onAccept }
        case .inbox(let links): InboxSheet(links: links)
        case .importFile(let url):
            // The system left a copy in the app's folder just for this.
            ImportSheet(url: url).onDisappear { if url.path().contains("/Inbox/") { try? FileManager.default.removeItem(at: url) } }
        }
    }
}

/// The current message. Above the tab bar, never over YouTube's player.
struct ToastView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        Group {
            if let toast = app.toast {
                HStack(spacing: Spacing.m) {
                    Image(systemName: toast.symbol).foregroundStyle(Theme.accent).accessibilityHidden(true)
                    Text(toast.text).font(.subheadline).foregroundStyle(Theme.text).frame(maxWidth: .infinity, alignment: .leading)
                    if let title = toast.actionTitle, let action = toast.action {
                        Button(title) { app.dismissToast(); action() }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                .padding(.horizontal, Spacing.l)
                .frame(minHeight: 48)
                .background(Theme.surface, in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.hairline) }
                .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
                .frame(maxWidth: 560)
                .padding(.horizontal, Spacing.m)
                .onTapGesture { app.dismissToast() }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("toast")
            } else if app.isResolving {
                ProgressView().padding(Spacing.m).background(Theme.surface, in: .circle).accessibilityLabel("Opening link")
            }
        }
        .animation(.snappy, value: app.toast?.id)
    }
}
