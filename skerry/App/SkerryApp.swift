import SkerryModel
import SwiftUI
import UserNotifications

@main
struct SkerryApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var launcher = Launcher.shared

    init() { Theme.styleNavigationBars() }

    var body: some Scene {
        WindowGroup { LaunchView(launcher: launcher) }
            .backgroundTask(.appRefresh(Config.refreshTaskID)) { await Launcher.shared.refreshInBackground() }
    }
}

/// Opens the library and builds the app around it. When the library cannot be opened the user decides what happens; nothing is wiped.
@MainActor @Observable
final class Launcher {
    enum State {
        case ready(AppModel)
        case failed(LibraryOpenFailure)
    }
    static let shared = Launcher()

    private(set) var state: State

    private init() { state = Self.open() }

    var app: AppModel? { if case .ready(let app) = state { app } else { nil } }

    func retry() { state = Self.open() }

    /// Starts with an empty library and keeps the old files next to it.
    func startFresh() throws {
        try AppServices.setLibraryAside()
        retry()
    }

    func refreshInBackground() async {
        guard let app else { return }
        app.feed.scheduleBackgroundRun()
        await app.feed.refreshDue()
    }

    private static func open() -> State {
        do {
            #if DEBUG
            if Demo.isActive { return .ready(try Demo.makeApp()) }
            #endif
            let app = AppModel(try AppServices.live())
            app.start()
            return .ready(app)
        } catch let failure as LibraryOpenFailure {
            return .failed(failure)
        } catch {
            return .failed(LibraryOpenFailure(message: ErrorText(error).message, files: AppServices.libraryFiles))
        }
    }
}

struct LaunchView: View {
    var launcher: Launcher
    @Environment(\.scenePhase) private var phase

    var body: some View {
        switch launcher.state {
        case .ready(let app):
            RootView()
                .environment(app)
                .environment(app.player)
                .environment(app.downloads)
                .environment(app.localFiles)
                .environment(app.feed)
                .environment(app.transfer)
                .environment(app.network)
                .onChange(of: phase, initial: true) {
                    switch phase {
                    case .active: app.becameActive()
                    case .background: app.enteredBackground()
                    default: break
                    }
                }
        case .failed(let failure): RecoveryView(launcher: launcher, failure: failure)
        }
    }
}

/// Shown instead of the app when the library cannot be opened.
struct RecoveryView: View {
    var launcher: Launcher
    var failure: LibraryOpenFailure
    @State private var isConfirming = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.l) {
                EmptyState("Your library can't be opened", message: failure.message, symbol: "externaldrive.badge.exclamationmark", actionTitle: "Try again") { launcher.retry() }
                if !failure.files.isEmpty { ShareLink("Save a copy of the library", items: failure.files).buttonStyle(.secondary) }
                Button("Start with an empty library", role: .destructive) { isConfirming = true }.foregroundStyle(Theme.alert).frame(minHeight: 44)
                Text("Skerry keeps the old file on this device. Downloads and imported files stay too.").font(.meta).foregroundStyle(Theme.secondaryText)
                if let problem { Text(problem).font(.meta).foregroundStyle(Theme.alert) }
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, Spacing.xxl)
            .padding(.horizontal, Spacing.l)
        }
        .screenBackground()
        .confirmationDialog("Start with an empty library?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Start fresh", role: .destructive) { do { try launcher.startFresh() } catch { problem = error.localizedDescription } }
        } message: { Text("Subscriptions, playlists and history will be empty. You can import a backup afterwards.") }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == Config.downloadSessionID, let app = Launcher.shared.app else { completionHandler(); return }
        app.downloads.backgroundCompletion = completionHandler
    }

    /// A tap on a notification opens its item.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let key = response.notification.request.content.userInfo["media"] as? String, let ref = MediaRef(key: key) else { return }
        await MainActor.run { Launcher.shared.app?.open(ref) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
}
