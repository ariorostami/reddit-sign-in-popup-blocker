import SkerryLogic
import SkerryModel
import SkerryStore
import SwiftUI

/// Loads the item's details and offers its `downloads`, with the permission that allows each.
struct DownloadSheet: View {
    private enum Phase { case loading, ready(MediaDetail), failed(ErrorText) }

    @Environment(AppModel.self) private var app
    @Environment(DownloadManager.self) private var downloads
    @Environment(NetworkStatus.self) private var network
    @Environment(\.dismiss) private var dismiss
    var item: MediaItem

    @State private var phase = Phase.loading
    @State private var freeBytes: Int64?
    @State private var starting: DownloadOption.ID?
    /// Shown here, because messages would appear behind the sheet.
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            content
                .screen("download", title: "Download")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
    }

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading: LoadingState().frame(maxHeight: .infinity)
        case .failed(let error): ScrollView { ErrorState(error) { Task { await load() } } }
        case .ready(let detail): if detail.downloads.isEmpty { notPermitted } else { list(detail) }
        }
    }

    private func load() async {
        freeBytes = DownloadManager.freeBytes()
        // YouTube is never asked, because the answer is always no.
        guard item.ref.source.usesNativePlayer else { phase = .ready(MediaDetail(item: item, playback: .youtubeEmbed(videoID: item.ref.id))); return }
        phase = .loading
        do { phase = .ready(try await app.detail(item.ref)) } catch {
            if !Task.isCancelled { phase = .failed(ErrorText(error)) }
        }
    }

    // MARK: Not permitted

    private var notPermitted: some View {
        ScrollView {
            EmptyState("Saving isn't permitted", message: reason, symbol: "arrow.down.circle.dotted", actionTitle: item.webURL == nil || item.ref.source == .local ? nil : "Open its page") {
                if let url = item.webURL { app.openInBrowser(url) }
            }
            Text("Skerry keeps copies only when the publisher or the licence says that it may.")
                .font(.meta)
                .foregroundStyle(Theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.xl)
                .padding(.bottom, Spacing.xl)
        }
    }

    private var reason: String {
        switch item.ref.source {
        case .peertube: "The publisher has switched off downloads for this video, or it is a live stream. You can still watch it here."
        case .ccc: "media.ccc.de doesn't tell Skerry under which licence this talk may be copied. Its page may offer the file."
        case .podcast: "This feed has only a stream of the episode, not a file to keep."
        case .archive: "The Internet Archive lists no open licence for this item, or allows only streaming. You can still play it here."
        case .youtube: "YouTube's terms don't allow other apps to save its videos. YouTube's own app can, with a subscription."
        case .local: "This file is already on your device, in My Files."
        }
    }

    // MARK: Options

    private func list(_ detail: MediaDetail) -> some View {
        List {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.itemTitle).foregroundStyle(Theme.text).lineLimit(3)
                if let freeBytes { Text("\(Format.fileSize(freeBytes)) free on this device").font(.meta).foregroundStyle(Theme.secondaryText) }
            }
            .libraryHeaderRow()
            if let problem { LibraryNotice(text: problem, symbol: "exclamationmark.triangle") }
            connection
            ForEach(detail.downloads, content: row)
            permission(detail)
        }
        .listStyle(.plain)
    }

    @ViewBuilder private var connection: some View {
        @Bindable var app = app
        if !network.isOnline {
            LibraryNotice(text: "No connection. A download starts when you are back online.", symbol: "wifi.slash")
        } else if network.isCellular {
            // The setting is read when a download starts, so it has to be at hand before that.
            Toggle(isOn: $app.settings.downloadOnCellular) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Save over cellular").foregroundStyle(Theme.text)
                    Text(app.settings.downloadOnCellular ? "You are on cellular, so this uses your data plan." : "You are on cellular. The download waits for Wi-Fi.")
                        .font(.meta).foregroundStyle(Theme.secondaryText)
                }
            }
            .plainRow()
        }
    }

    private func record(for option: DownloadOption) -> DownloadRecord? {
        downloads.records.first { $0.item.ref == item.ref && $0.option.url == option.url }
    }

    private func row(_ option: DownloadOption) -> some View {
        let state = record(for: option)?.state
        let isNew = if case .failed = state { true } else { state == nil }
        let fits = Self.fits(option.byteSize, free: freeBytes)
        return Button { start(option) } label: {
            HStack(spacing: Spacing.m) {
                Image(systemName: option.isAudioOnly ? "waveform" : "film").foregroundStyle(Theme.secondaryText).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label).font(.body).foregroundStyle(Theme.text)
                    Text(describe(option, state, fits: fits)).font(.meta).foregroundStyle(fits || !isNew ? Theme.secondaryText : Theme.alert)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if starting == option.id { ProgressView() } else {
                    Image(systemName: isNew ? "arrow.down.circle" : state == .finished ? "checkmark.circle.fill" : "hourglass").font(.title3).foregroundStyle(Theme.accent).accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isNew || !fits || starting != nil)
        .plainRow()
        .accessibilityIdentifier("download.option")
    }

    private func describe(_ option: DownloadOption, _ state: DownloadState?, fits: Bool) -> String {
        let kind = option.fileExtension.uppercased(), size = option.byteSize.map { Format.fileSize($0) } ?? "size unknown"
        let about = "\(kind) · \(size)"
        switch state {
        case .finished: return "\(about) · saved"
        case .queued, .downloading: return "\(about) · being saved"
        case .paused: return "\(about) · paused, see Downloads"
        case .failed: return "\(about) · failed before, try again"
        case nil: return fits ? about : "\(about) · not enough space"
        }
    }

    /// The same margin as `DownloadManager` keeps.
    private static func fits(_ size: Int64?, free: Int64?) -> Bool { (try? DownloadManager.checkSpace(for: size, free: free)) != nil }

    @ViewBuilder private func permission(_ detail: MediaDetail) -> some View {
        LibraryHeader("Why you may keep it")
        // Files of one item normally share their permission.
        ForEach(Array(Set(detail.downloads.map(\.permission.fullText))).sorted(), id: \.self) { text in
            Text(text).font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
        }
        if let url = detail.licenseURL {
            Link(destination: url) { Label("Licence: \(detail.licenseName ?? url.host() ?? "terms")", systemImage: "doc.text").font(.subheadline) }
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .libraryHeaderRow()
                .accessibilityHint("Opens in the browser")
                .accessibilityIdentifier("download.licence")
        } else if let name = detail.licenseName {
            Text("Licence: \(name)").font(.subheadline).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
        }
        Text("For your own use. Sharing or changing it may need more than this.").font(.meta).foregroundStyle(Theme.secondaryText).libraryHeaderRow()
    }

    // MARK: Starting

    private func start(_ option: DownloadOption) {
        starting = option.id
        problem = nil
        Task {
            defer { starting = nil }
            do {
                try await downloads.add(item, option: option)
                dismiss()
                app.show("Saving “\(item.title)”", symbol: "arrow.down.circle", actionTitle: "Show") { app.go(to: .downloads, in: .library) }
            } catch {
                problem = app.message(for: error)
            }
        }
    }
}
