import SkerryLogic
import SkerryModel
import SkerrySources
import SwiftUI

/// Which sources are on, and which of the reviewed PeerTube servers.
struct SourceSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SettingsForm(.sources) {
            SettingsSection("Sources", note: "A source that is off is left out of Explore, Search and the checks for new items. What you saved from it stays in your library.") {
                SourceToggles()
                if app.enabledSources.isEmpty { SettingWarning("Every source is off. Explore and Search stay empty until you turn one on.") }
            }
            if app.settings.enabledSources.contains(.peertube) { servers }
            if Config.hasYouTube {
                SettingsSection {
                    NavigationLink(value: Route.settings(.youTube)) { SettingLabel("YouTube", "Search key, terms and extras") }
                }
            }
        }
    }

    private var servers: some View {
        SettingsSection("PeerTube servers", note: "Anyone can run a PeerTube server, so Skerry only uses the ones on this list. A server that is off is left out of Search and Explore; channels you follow there keep updating. Each new version of Skerry can add servers.") {
            ForEach(Self.servers(app.reviewedHosts)) { ServerRow(server: $0) }
            if app.peerTubeHosts.isEmpty { SettingWarning("Every server is off, so PeerTube has nothing to show.") }
        }
    }

    /// In the order of the reviewed list. A server without a description is still listed, because Skerry may contact it.
    static func servers(_ hosts: Set<String>) -> [PeerTubeInstance] {
        let described = PeerTubeInstances.all.filter { hosts.contains($0.host) }
        return described + hosts.subtracting(described.map(\.host)).sorted().map { PeerTubeInstance(name: $0, host: $0, summary: "") }
    }
}

/// One switch per source in this build. Also used when Skerry is opened for the first time.
struct SourceToggles: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        ForEach(app.availableSources, id: \.self) { source in
            SettingToggle(source.displayName, SettingsText.describe(source), isOn: $app.settings.enabledSources.includes(source))
                .accessibilityIdentifier("source.\(source.rawValue)")
        }
    }
}

private struct ServerRow: View {
    @Environment(AppModel.self) private var app
    var server: PeerTubeInstance

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingToggle(server.name, server.summary.isEmpty ? nil : server.summary, isOn: isOn)
            if let url = URL(string: "https://\(server.host)") {
                Link(destination: url) {
                    HStack(spacing: Spacing.xs) {
                        Text(server.host)
                        Image(systemName: "arrow.up.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .font(.meta)
                    .foregroundStyle(Theme.mark)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                // Otherwise the link takes taps on the whole row.
                .buttonStyle(.borderless)
                .accessibilityLabel("Visit \(server.host)")
            }
        }
    }

    private var isOn: Binding<Bool> {
        Binding(get: { app.peerTubeHosts.contains(server.host) }, set: { isOn in
            var hosts = Set(app.peerTubeHosts)
            if isOn { hosts.insert(server.host) } else { hosts.remove(server.host) }
            // Nil stands for every server, including ones a later version adds.
            app.settings.enabledPeerTubeHosts = hosts == app.reviewedHosts ? nil : hosts
        })
    }
}
