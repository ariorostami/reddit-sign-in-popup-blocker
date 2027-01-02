import SwiftUI

/// The Settings tab: a list of pages.
/// PLACEHOLDER: works, but the author of Settings owns the layout. Keep the name and the init.
struct SettingsView: View {
    var body: some View {
        List(SettingsPage.available) { page in
            NavigationLink(value: Route.settings(page)) { Label(page.title, systemImage: page.symbol).foregroundStyle(Theme.text) }
                .plainRow()
                .accessibilityIdentifier("settings.\(page.rawValue)")
        }
        .listStyle(.plain)
        .screen("settings", title: "Settings")
    }
}
