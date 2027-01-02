import SkerryLogic
import SkerryTransfer
import SwiftUI

/// Moving a library in and out, automatic backups, and starting over with the settings.
struct BackupSettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryTransfer.self) private var transfer
    @State private var isImporting = false
    @State private var export: LibraryTransfer.Export?
    @State private var restored: LibraryTransfer.Backup?

    var body: some View {
        SettingsForm(.backup) {
            importing
            ExportSection(export: $export)
            BackupList(restored: $restored)
            reset
        }
        .libraryImporter(isPresented: $isImporting)
        .sheet(item: $export) { ExportSheet(export: $0).settingsSheet() }
        .sheet(item: $restored) { ImportSheet(url: $0.url).settingsSheet() }
        .onChange(of: app.settings.backupInterval) { Task { await transfer.backUpIfDue() } }
    }

    private var importing: some View {
        SettingsSection("Import", note: "You see what is in the file before anything is saved.") {
            Text("Skerry reads backups and subscription lists from NewPipe and PipePipe, YouTube subscriptions from Google Takeout, OPML lists from podcast apps, plain lists of links, and its own backups and settings.")
                .foregroundStyle(Theme.text)
            Button("Choose a file", systemImage: "square.and.arrow.down") { isImporting = true }.accessibilityIdentifier("backup.import")
        }
    }

    private var reset: some View {
        SettingsSection("Start over", note: "Your library, filters and blocks stay.") {
            ConfirmButton("Reset all settings", question: "Reset all settings?",
                          message: "Every setting goes back to how it was when you installed Skerry. SponsorBlock and other extras are turned off.",
                          confirm: "Reset settings") {
                let old = app.settings
                var new = AppSettings()
                // Having agreed is a fact, not a preference.
                new.youTubeTermsAccepted = old.youTubeTermsAccepted
                app.settings = new
                app.show("Settings reset", symbol: "arrow.counterclockwise", undo: { app.settings = old })
            }
        }
    }
}

// MARK: Export

private struct ExportSection: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryTransfer.self) private var transfer
    @State private var running: LibraryTransfer.ExportKind?
    @Binding var export: LibraryTransfer.Export?

    var body: some View {
        SettingsSection("Export", note: "“Whole library” includes your watch history and searches. Keep it somewhere private.") {
            ForEach(LibraryTransfer.ExportKind.allCases) { kind in
                Button { Task { await make(kind) } } label: {
                    HStack {
                        SettingLabel(kind.title, needsSubscriptions(kind) ? "You don't follow anything yet" : kind.detail).multilineTextAlignment(.leading)
                        Spacer(minLength: Spacing.m)
                        if running == kind { ProgressView().accessibilityLabel("Preparing") } else {
                            Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.secondaryText).accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .disabled(running != nil || needsSubscriptions(kind))
                .accessibilityIdentifier("backup.export.\(kind.rawValue)")
            }
        }
    }

    private func needsSubscriptions(_ kind: LibraryTransfer.ExportKind) -> Bool { (kind == .opml || kind == .newPipe) && app.subscribedRefs.isEmpty }

    private func make(_ kind: LibraryTransfer.ExportKind) async {
        running = kind
        defer { running = nil }
        do { export = try await transfer.export(kind) } catch { app.show(error) }
    }
}

/// The finished file, what did not fit in its format, and the share sheet.
private struct ExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    var export: LibraryTransfer.Export

    var body: some View {
        NavigationStack {
            List {
                SettingsSection {
                    Label { Text(export.url.lastPathComponent).font(.itemTitle).foregroundStyle(Theme.text) } icon: {
                        Image(systemName: "doc").foregroundStyle(Theme.mark)
                    }
                    ShareLink(item: export.url) { Text("Share or save to Files").frame(maxWidth: .infinity) }
                        .buttonStyle(.primary)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("export.share")
                }
                if !export.skipped.isEmpty {
                    SettingsSection("Not in this file", note: "This format has no place for them. “Whole library” keeps everything.") {
                        ForEach(export.skipped, id: \.self) { skipped in LabeledContent(skipped.reason) { Text(skipped.count.formatted()) } }
                    }
                }
            }
            .settingsList()
            .screen("export", title: "Your file is ready")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: Automatic backups

private struct BackupList: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryTransfer.self) private var transfer
    @State private var isSaving = false
    @Binding var restored: LibraryTransfer.Backup?

    var body: some View {
        @Bindable var app = app
        SettingsSection("Backups on this device", note: "Made when you open Skerry. The five newest are kept. They are deleted together with the app, so export one now and then.") {
            SettingPicker("Back up", selection: $app.settings.backupInterval, options: BackupInterval.allCases) { interval in
                switch interval {
                case .off: "Never"
                case .daily: "Every day"
                case .threeDays: "Every 3 days"
                case .weekly: "Every week"
                }
            }
            Button { Task { await save() } } label: {
                HStack {
                    Text("Back up now")
                    Spacer()
                    if isSaving { ProgressView().accessibilityLabel("Saving") }
                }
            }
            .disabled(isSaving)
            .accessibilityIdentifier("backup.now")
            ForEach(transfer.backups) { backup in BackupRow(backup: backup) { restored = backup } }
        }
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await transfer.backUpNow()
            app.show("Backup saved")
        } catch { app.show(error) }
    }
}

private struct BackupRow: View {
    @Environment(LibraryTransfer.self) private var transfer
    @State private var isDeleting = false
    var backup: LibraryTransfer.Backup
    var restore: () -> Void

    var body: some View {
        HStack {
            SettingLabel(date, Format.fileSize(backup.byteSize)).accessibilityElement(children: .combine)
            Spacer(minLength: Spacing.m)
            Menu {
                Button("Restore…", systemImage: "arrow.counterclockwise", action: restore)
                ShareLink(item: backup.url)
                Divider()
                Button("Delete…", systemImage: "trash", role: .destructive) { isDeleting = true }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Options for the backup of \(date)")
            .accessibilityIdentifier("backup.options")
        }
        .confirmationDialog("Delete this backup?", isPresented: $isDeleting, titleVisibility: .visible) {
            Button("Delete backup", role: .destructive) { transfer.deleteBackup(backup) }
        } message: {
            Text("This can't be undone.")
        }
    }

    private var date: String { backup.date.formatted(date: .abbreviated, time: .shortened) }
}
