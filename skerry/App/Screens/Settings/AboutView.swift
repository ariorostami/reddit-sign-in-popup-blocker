import SkerrySources
import SwiftUI

/// Version, source code, licence, privacy policy, contact, and whose data and ideas Skerry builds on.
struct AboutView: View {
    @Environment(AppModel.self) private var app
    private static let licenseURL = Config.sourceCodeURL.appending(path: "LICENSE")
    private static let peerTubeURL = URL(string: "https://joinpeertube.org/")!
    private static let cccURL = URL(string: "https://media.ccc.de/")!
    private static let archiveURL = URL(string: "https://archive.org/")!
    private static let sponsorBlockURL = URL(string: "https://sponsor.ajay.app/")!
    private static let deArrowURL = URL(string: "https://dearrow.ajay.app/")!
    private static let dislikeURL = URL(string: "https://returnyoutubedislike.com/")!
    private static let dataLicenseURL = URL(string: "https://creativecommons.org/licenses/by-nc-sa/4.0/")!

    var body: some View {
        SettingsForm(.about) {
            SettingsSection { name.listRowSeparator(.hidden) }
            project
            contact
            services
            if Config.hasYouTube { extras }
            thanks
        }
    }

    private var name: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            SkerryScene(progress: 1).frame(height: 120).clipShape(.rect(cornerRadius: Theme.artworkRadius))
            Text("Skerry").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Text("A player for open video, podcasts and your own files. Free, without ads, accounts or tracking.").foregroundStyle(Theme.text)
            Button {
                UIPasteboard.general.string = "Skerry \(Config.version) (\(Config.build))"
                app.show("Version copied", symbol: "doc.on.doc")
            } label: {
                Text("Version \(Config.version) (\(Config.build))").font(.meta).foregroundStyle(Theme.secondaryText).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copies it, for a report.")
        }
    }

    private var project: some View {
        SettingsSection("The project") {
            SettingLink("Source code", "Open to read, change and improve", url: Config.sourceCodeURL)
            SettingLink("Licence", "MIT. Skerry uses no code from others", url: Self.licenseURL)
            SettingLink("Privacy policy", url: Config.privacyPolicyURL)
        }
    }

    private var contact: some View {
        SettingsSection("Contact", note: "To report a video, channel or comment, use Report in its menu. That also reaches the site it comes from.") {
            if let mail = Self.mail {
                SettingLink("Write to us", Config.contactEmail, url: mail)
            }
            SettingLink("Report a problem", "On the public issue list", url: Config.supportURL)
        }
    }

    private static var mail: URL? {
        guard let address = Config.contactEmail else { return nil }
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = address
        parts.queryItems = [URLQueryItem(name: "subject", value: "Skerry \(Config.version) (\(Config.build))")]
        return parts.url
    }

    private var services: some View {
        SettingsSection("Where things come from", note: "Podcast search uses Apple's public podcast directory. Everything you play belongs to the people who made it, under the licence they chose.") {
            SettingLink("PeerTube", "Videos from independent servers", url: Self.peerTubeURL)
            SettingLink("media.ccc.de", "Talks published by the Chaos Computer Club", url: Self.cccURL)
            SettingLink("Internet Archive", "Films, recordings and broadcasts", url: Self.archiveURL)
        }
    }

    private var extras: some View {
        SettingsSection("Data from volunteers", note: "These extras are off until you turn them on. Dislike counts are estimates, not YouTube's figures.") {
            SettingLink("SponsorBlock", "\(SponsorBlockClient.attribution), \(SponsorBlockClient.licenseName)", url: Self.sponsorBlockURL)
            SettingLink("DeArrow", "\(DeArrowClient.attribution), \(SponsorBlockClient.licenseName)", url: Self.deArrowURL)
            SettingLink("Return YouTube Dislike", DislikeClient.attribution, url: Self.dislikeURL)
            SettingLink("CC BY-NC-SA 4.0", "The licence of SponsorBlock's and DeArrow's data", url: Self.dataLicenseURL)
        }
    }

    private var thanks: some View {
        SettingsSection("Thanks, and what Skerry is not") {
            Text("Skerry was inspired by what people like about PipePipe on Android: a library without an account, strong filters, and a player that does what you ask. It is an original app and shares no code, artwork or screens with PipePipe or NewPipe.")
                .foregroundStyle(Theme.text)
            Text("Skerry is not affiliated with or endorsed by YouTube, Google, Apple, PeerTube, Framasoft, the Chaos Computer Club, the Internet Archive, SponsorBlock, DeArrow, Return YouTube Dislike, NewPipe or PipePipe. Their names belong to their owners.")
                .font(.subheadline).foregroundStyle(Theme.secondaryText)
        }
    }
}
