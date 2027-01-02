import SkerryLogic
import SwiftUI
import UserNotifications

/// How often followed channels are checked, notifications, and which kinds of items stay out of lists.
struct FeedSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var phase
    /// The user said no to notifications, here or in the system's settings.
    @State private var isDenied = false

    var body: some View {
        @Bindable var app = app
        SettingsForm(.feed) {
            checking($app.settings)
            notifications
            hiding($app.settings.hide)
        }
        .task(id: phase) { if phase == .active { await updatePermission() } }
    }

    // MARK: Checking

    private func checking(_ settings: Binding<AppSettings>) -> some View {
        SettingsSection("New items", note: "Skerry checks when you open it. While it is closed, the system decides when it may check, and may wait longer than this.") {
            SettingPicker("Check", selection: settings.refreshInterval, options: RefreshInterval.allCases) { interval in
                switch interval {
                case .manual: "Only when I ask"
                case .thirtyMinutes: "Every 30 minutes"
                case .hourly: "Every hour"
                case .threeHours: "Every 3 hours"
                case .sixHours: "Every 6 hours"
                case .twelveHours: "Every 12 hours"
                case .daily: "Once a day"
                }
            }
            CheckNowRow()
        }
    }

    // MARK: Notifications

    private var notifications: some View {
        SettingsSection("Notifications", note: "Only channels you choose send notifications: turn them on in a channel's options. Skerry makes them on this device, so they come after a check.") {
            SettingToggle("Notify me about new items", isOn: Binding(get: { app.settings.notifyNewItems }, set: { switchNotifications($0) }))
                .accessibilityIdentifier("feed.notify")
            if isDenied {
                SettingWarning("Notifications for Skerry are off in the system's settings.")
                Button("Open system settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { app.openInBrowser(url) }
                }
            }
            if app.settings.notifyNewItems, app.settings.refreshInterval == .manual {
                SettingWarning("Skerry only checks when you ask, so no notifications will come. Choose how often to check above.")
            }
            NavigationLink(value: Route.subscriptions) { Text("Choose channels").foregroundStyle(Theme.text) }
        }
    }

    private func switchNotifications(_ isOn: Bool) {
        guard isOn else {
            app.settings.notifyNewItems = false
            isDenied = false
            return
        }
        Task {
            let isAllowed = await app.feed.requestPermission()
            app.settings.notifyNewItems = isAllowed
            isDenied = !isAllowed
        }
    }

    /// The setting can be on without permission: it came with a backup, or was taken back in the system's settings.
    private func updatePermission() async {
        guard app.usesSystem, app.settings.notifyNewItems || isDenied else { return }
        switch await Self.permission() {
        case .notDetermined: switchNotifications(true)
        case .denied: isDenied = true
        default: isDenied = false
        }
    }

    nonisolated private static func permission() async -> UNAuthorizationStatus {
        await withCheckedContinuation { result in
            UNUserNotificationCenter.current().getNotificationSettings { result.resume(returning: $0.authorizationStatus) }
        }
    }

    // MARK: Hiding

    private func hiding(_ hide: Binding<HideOptions>) -> some View {
        SettingsSection("Leave out", note: "Choose the lists each kind is hidden from. To hide by words or by channel, use Filters.") {
            HideMenu(title: "Short videos", scopes: hide.shorts)
            HideMenu(title: "Live streams", scopes: hide.live)
            HideMenu(title: "Not yet started", scopes: hide.upcoming)
            HideMenu(title: "Already watched", scopes: hide.watched)
            NavigationLink(value: Route.settings(.filters)) { Text("Filters").foregroundStyle(Theme.text) }
        }
    }
}

/// Its own view, because the counts change often during a check.
private struct CheckNowRow: View {
    @Environment(AppModel.self) private var app
    @Environment(FeedRefresher.self) private var feed
    @Environment(NetworkStatus.self) private var network

    var body: some View {
        Button { Task { await feed.refreshAll() } } label: {
            HStack {
                SettingLabel("Check now", status)
                Spacer(minLength: Spacing.m)
                if feed.isRefreshing { ProgressView().accessibilityHidden(true) }
            }
        }
        .disabled(feed.isRefreshing || !network.isOnline || app.subscribedRefs.isEmpty)
        .accessibilityIdentifier("feed.checkNow")
    }

    private var status: String {
        if feed.isRefreshing { return feed.total == 0 ? "Checking" : "Checked \(feed.checked) of \(feed.total)" }
        if app.subscribedRefs.isEmpty { return "You don't follow anything yet" }
        if !network.isOnline { return "No connection" }
        guard let last = feed.lastRefresh else { return "Not checked yet" }
        let when = "Last checked \(Format.relative(last))"
        return feed.failed == 0 ? when : "\(when). \(feed.failed) could not be reached"
    }
}

/// A row that opens a menu of lists. It stays open while several are ticked.
private struct HideMenu: View {
    var title: String
    @Binding var scopes: Set<FilterScope>

    var body: some View {
        Menu {
            ForEach(SettingsText.itemScopes, id: \.self) { scope in Toggle(SettingsText.name(scope), isOn: $scopes.includes(scope)) }
            Divider()
            Button("Everywhere") { scopes = Set(SettingsText.itemScopes) }
            Button("Nowhere") { scopes = [] }
        } label: {
            HStack {
                SettingLabel(title, SettingsText.names(scopes, none: "Shown everywhere")).multilineTextAlignment(.leading)
                Spacer(minLength: Spacing.m)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .menuActionDismissBehavior(.disabled)
        .accessibilityHint("Chooses the lists to hide them from")
    }
}
