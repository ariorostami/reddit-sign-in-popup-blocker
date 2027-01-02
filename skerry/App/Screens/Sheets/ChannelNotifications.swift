import SkerryModel
import SkerryStore
import SwiftUI

enum NotificationChange { case done, refused, failed }

extension AppModel {
    /// Turns announcements for a followed channel on or off. Asks for the system's permission when it is needed.
    func setNotifications(_ on: Bool, for channel: ChannelRef) async -> NotificationChange {
        if on {
            guard await feed.requestPermission() else { return .refused }
            settings.notifyNewItems = true
        }
        return await withStore({ try await $0.setNotify(on, for: channel) }) != nil ? .done : .failed
    }

    /// Skerry's page in the Settings app, where a refused permission can be given.
    func openNotificationSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openInBrowser(url) }
    }
}

/// A switch for each group, for menus and forms.
struct GroupToggles: View {
    @Environment(AppModel.self) private var app
    var channel: ChannelRef
    var groups: [ChannelGroup]
    @Binding var memberOf: Set<UUID>

    var body: some View {
        ForEach(groups) { group in
            Toggle(isOn: isMember(group.id)) { Label(group.name, systemImage: group.symbol) }
        }
    }

    private func isMember(_ group: UUID) -> Binding<Bool> {
        Binding { memberOf.contains(group) } set: { isOn in
            if isOn { memberOf.insert(group) } else { memberOf.remove(group) }
            let channel = channel
            Task {
                await app.withStore { store in
                    if isOn { try await store.addToGroup(group, channels: [channel]) } else { try await store.removeFromGroup(group, channels: [channel]) }
                }
            }
        }
    }
}
