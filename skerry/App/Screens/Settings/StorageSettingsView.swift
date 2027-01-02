import SkerryLogic
import SkerryStore
import SwiftUI

/// What takes up space, downloads over mobile data, and clearing artwork.
struct StorageSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(DownloadManager.self) private var downloads
    @Environment(LocalFiles.self) private var files
    @Environment(LibraryTransfer.self) private var transfer
    @State private var artwork: Int64?
    @State private var free: Int64?

    var body: some View {
        @Bindable var app = app
        SettingsForm(.storage) {
            usage
            SettingsSection("Downloads", note: "Applies to downloads you start from now on. Only items whose publisher or licence allows it can be downloaded.") {
                SettingToggle("Download over mobile data", isOn: $app.settings.downloadOnCellular)
                ConfirmButton("Delete all downloads", question: "Delete all downloads?", message: "The files are removed from this device. Your playlists and history stay.",
                              confirm: "Delete downloads", action: deleteDownloads)
                    .disabled(downloads.records.isEmpty)
            }
            SettingsSection("Artwork", note: "Pictures are kept so that lists appear quickly. They load again when they are needed.") {
                Button("Clear artwork", action: clearArtwork).disabled(artwork == 0)
            }
        }
        .task { await measure() }
    }

    private var backups: Int64 { transfer.backups.reduce(0) { $0 + $1.byteSize } }

    // MARK: Usage

    private var usage: some View {
        SettingsSection("Space used") {
            bar.listRowSeparator(.hidden)
            NavigationLink(value: Route.downloads) { row("Downloads", downloads.usedBytes, Theme.mark) }
            NavigationLink(value: Route.localFiles) { row("My Files", files.usedBytes, Theme.secondaryText) }
            row("Artwork", artwork, Theme.mark.opacity(0.45))
            row("Automatic backups", backups, Theme.secondaryText.opacity(0.45))
            row("Free on this device", free, nil)
        }
    }

    private var bar: some View {
        let parts: [(bytes: Int64, color: Color)] = [(downloads.usedBytes, Theme.mark), (files.usedBytes, Theme.secondaryText),
                                                     (artwork ?? 0, Theme.mark.opacity(0.45)), (backups, Theme.secondaryText.opacity(0.45))]
        let total = Double(max(parts.reduce(0) { $0 + $1.bytes }, 1))
        var start = 0.0
        let marks = parts.filter { $0.bytes > 0 }.map { part in
            let end = start + Double(part.bytes) / total
            defer { start = end }
            return Waterline.Mark(start: start, end: end, color: part.color)
        }
        return Waterline(progress: nil, marks: marks, height: 10).clipShape(.capsule)
    }

    private func row(_ name: String, _ bytes: Int64?, _ color: Color?) -> some View {
        LabeledContent {
            Text(bytes.map { Format.fileSize($0) } ?? "–").foregroundStyle(Theme.secondaryText)
        } label: {
            HStack(spacing: Spacing.m) {
                if let color { Circle().fill(color).frame(width: 10, height: 10).accessibilityHidden(true) }
                Text(name).foregroundStyle(Theme.text)
            }
        }
    }

    private func measure() async {
        artwork = Int64(await app.images.diskUsage)
        free = DownloadManager.freeBytes()
    }

    // MARK: Actions

    private func clearArtwork() {
        Task {
            await app.images.clear()
            app.show("Artwork cleared", symbol: "trash")
            // The cache removes its files a moment later.
            try? await Task.sleep(for: .seconds(1))
            await measure()
        }
    }

    private func deleteDownloads() {
        Task {
            do {
                for record in downloads.records { try await downloads.remove(record.id) }
                app.show("Downloads deleted", symbol: "trash")
            } catch {
                app.show(error)
            }
            await measure()
        }
    }
}
