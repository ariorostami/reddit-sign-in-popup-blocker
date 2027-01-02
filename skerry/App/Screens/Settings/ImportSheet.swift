import SkerryLogic
import SkerryStore
import SkerryTransfer
import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Lets the user pick a file to import, then shows what is in it and asks before saving.
    func libraryImporter(isPresented: Binding<Bool>) -> some View { modifier(LibraryImporter(isPicking: isPresented)) }
}

private struct LibraryImporter: ViewModifier {
    @Binding var isPicking: Bool
    @State private var file: ImportFile?
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            // Backups of other apps have all kinds of names and endings; the contents decide.
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.data]) { result in
                switch result {
                case .success(let url): file = ImportFile(url: url)
                case .failure(let error): problem = error.localizedDescription
                }
            }
            .sheet(item: $file) { ImportSheet(url: $0.url).settingsSheet() }
            .alert("This file can't be opened", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
    }
}

struct ImportFile: Identifiable {
    let id = UUID()
    var url: URL
}

/// Reads a file, shows what is in it, saves it after the user agrees, and says what happened.
struct ImportSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(LibraryTransfer.self) private var transfer
    @Environment(NetworkStatus.self) private var network
    @Environment(\.dismiss) private var dismiss
    var url: URL

    @State private var phase = Phase.reading
    @State private var mode = RestoreMode.merge
    @State private var looksUpLinks = true
    @State private var isConfirming = false
    @State private var asksForTerms = false
    @State private var work: Task<Void, Never>?

    private enum Phase {
        case reading
        case ready(LibraryTransfer.Preview, ImportContents)
        case saving
        case done(LibraryTransfer.Summary, ImportContents)
        case stopped
        case failed(ErrorText)
    }

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .screen("import", title: "Import")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { buttons }
        }
        .interactiveDismissDisabled(isSaving)
        .task { await read() }
        .sheet(isPresented: $asksForTerms) { YouTubeTermsView(onAccept: afterTerms).settingsSheet() }
    }

    private var isSaving: Bool { if case .saving = phase { true } else { false } }

    @ViewBuilder private var content: some View {
        switch phase {
        case .reading: LoadingState(label: "Reading the file")
        case .ready(_, let contents): preview(contents)
        case .saving: ScrollView { SavingProgress() }
        case .done(let summary, let contents): result(summary, contents)
        case .stopped:
            ScrollView { EmptyState("Stopped", message: "What was added before you stopped stays in your library.", symbol: "stop.circle") }
        case .failed(let text):
            ScrollView { ErrorState(text) { phase = .reading; Task { await read() } } }
        }
    }

    @ToolbarContentBuilder private var buttons: some ToolbarContent {
        switch phase {
        case .reading, .ready: ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        case .saving: ToolbarItem(placement: .cancellationAction) { Button("Stop") { work?.cancel() } }
        case .done, .stopped, .failed:
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("import.done") }
        }
    }

    // MARK: Preview

    private func preview(_ contents: ImportContents) -> some View {
        List {
            SettingsSection(contents.title) {
                Text(contents.isEmpty ? "There is nothing in this file that Skerry can use." : contents.message).foregroundStyle(Theme.text)
                ForEach(contents.counts, content: count)
                if contents.isSkerryBackup, contents.holdsSettings { Text("Your settings from that day").foregroundStyle(Theme.text) }
            }
            if contents.links > 0 { links(contents) }
            if !contents.skipped.isEmpty { skipped(contents.skipped) }
            if !contents.ignoredSettings.isEmpty { ignored(contents.ignoredSettings) }
            if contents.isSkerryBackup { modes }
            if !contents.isEmpty { confirm(contents) }
        }
        .settingsList()
    }

    private func count(_ row: ImportContents.Count) -> some View {
        LabeledContent { Text(row.count.formatted()).monospacedDigit() } label: { Text(row.name).foregroundStyle(Theme.text) }
    }

    private func links(_ contents: ImportContents) -> some View {
        SettingsSection("Links", note: "These have to be looked up online, one after the other. That can take a few minutes for a long list.") {
            SettingToggle("Look up links", contents.links == 1 ? "1 link" : "\(contents.links.formatted()) links", isOn: $looksUpLinks)
            if looksUpLinks, !network.isOnline { SettingWarning("You're offline. Links can't be looked up now.") }
        }
    }

    private func skipped(_ list: [Skipped]) -> some View {
        SettingsSection("Left out") { ForEach(list, id: \.self) { count(.init(name: $0.reason, count: $0.count)) } }
    }

    private func ignored(_ names: [String]) -> some View {
        SettingsSection("Left alone", note: "This version of Skerry doesn't know these settings, or can't use the values in the file.") {
            ForEach(names, id: \.self) { Text($0).font(.footnote.monospaced()).foregroundStyle(Theme.secondaryText) }
        }
    }

    private var modes: some View {
        SettingsSection("How to restore", note: mode == .merge
            ? "Adds what is missing. Nothing in your library is removed, and your settings stay as they are."
            : "Empties your library first, and takes over the settings. Files you downloaded or imported stay. Skerry saves a backup of what you have now, so that you can go back.") {
            modeRow(.merge, "Add to my library")
            modeRow(.replace, "Replace my library")
        }
    }

    private func modeRow(_ choice: RestoreMode, _ title: String) -> some View {
        Button { mode = choice } label: {
            HStack {
                Text(title).foregroundStyle(Theme.text)
                Spacer(minLength: Spacing.m)
                if mode == choice { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.mark).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(mode == choice ? .isSelected : [])
        .accessibilityIdentifier("import.mode.\(choice.rawValue)")
    }

    private func confirm(_ contents: ImportContents) -> some View {
        SettingsSection {
            Button { start(contents) } label: {
                Text(contents.isSkerryBackup ? "Restore" : contents.holdsSettings ? "Use these settings" : "Import").frame(maxWidth: .infinity)
            }
            .buttonStyle(.primary)
            .disabled(looksUpLinks && contents.links > 0 && contents.counts.isEmpty && !network.isOnline)
            .listRowSeparator(.hidden)
            .accessibilityIdentifier("import.start")
            .confirmationDialog("Replace your library?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Replace library", role: .destructive) { save() }
            } message: {
                Text("Your subscriptions, playlists, history, filters and blocks are removed and the ones from the backup take their place.")
            }
        }
    }

    // MARK: Result

    private func result(_ summary: LibraryTransfer.Summary, _ contents: ImportContents) -> some View {
        List {
            SettingsSection(contents.counts.isEmpty && contents.links == 0 ? "Your settings are in place" : "Your library is up to date") {
                ForEach(Self.counts(summary), content: count)
                if summary.subscriptions > 0 {
                    Text("New items from your subscriptions appear in Home as Skerry checks them.").font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
            }
            if contents.hasYouTubeChannels, needsTerms {
                SettingsSection("YouTube channels") {
                    Text("Skerry checks these for new videos once you have agreed to YouTube's terms.").foregroundStyle(Theme.text)
                    Button("Read YouTube's terms") { asksForTerms = true }.accessibilityIdentifier("import.terms")
                }
            }
            if !summary.failedLinks.isEmpty { failed(summary.failedLinks) }
        }
        .settingsList()
    }

    private static func counts(_ summary: LibraryTransfer.Summary) -> [ImportContents.Count] {
        [.init(name: "Subscriptions", count: summary.subscriptions), .init(name: "Playlists", count: summary.playlists),
         .init(name: "Watched items", count: summary.history)].filter { $0.count > 0 }
    }

    private func failed(_ links: [URL]) -> some View {
        SettingsSection("Links that didn't work", note: "No source in Skerry knows them, or they could not be loaded.") {
            ShareLink(item: links.map(\.absoluteString).joined(separator: "\n")) { Label("Share this list", systemImage: "square.and.arrow.up") }
            ForEach(links, id: \.self) { Text($0.absoluteString).font(.footnote).foregroundStyle(Theme.secondaryText).textSelection(.enabled) }
        }
    }

    // MARK: Work

    private func read() async {
        guard case .reading = phase else { return }
        do {
            let preview = try await transfer.read(url)
            let contents = switch preview {
            case .library(let library): ImportContents(library)
            case .backup(let snapshot): ImportContents(snapshot)
            case .settings(let result): ImportContents(result)
            }
            phase = .ready(preview, contents)
        } catch is CancellationError {} catch { phase = .failed(ErrorText(error)) }
    }

    private func start(_ contents: ImportContents) {
        if contents.isSkerryBackup, mode == .replace {
            isConfirming = true
        } else if looksUpLinks, contents.hasYouTubeLinks, needsTerms {
            asksForTerms = true
        } else {
            save()
        }
    }

    private var needsTerms: Bool { Config.hasYouTube && !app.settings.youTubeTermsAccepted }

    /// The terms are asked for before links are looked up, or afterwards for channels that were added.
    private func afterTerms() {
        if case .done = phase { Task { await app.feed.refreshAll() } } else { save() }
    }

    private func save() {
        guard case .ready(var preview, let contents) = phase else { return }
        if case .library(var library) = preview, !looksUpLinks {
            library.links = []
            preview = .library(library)
        }
        phase = .saving
        work = Task { [preview] in
            do {
                // The way back, in case the wrong file was picked.
                if contents.isSkerryBackup, mode == .replace { try await transfer.backUpNow() }
                let summary = try await transfer.apply(preview, mode: mode)
                // The setting can come from a device that had permission.
                if contents.holdsSettings, mode == .replace || !contents.isSkerryBackup, app.settings.notifyNewItems, await !app.feed.requestPermission() { app.settings.notifyNewItems = false }
                phase = .done(summary, contents)
                if summary.subscriptions > 0 { await app.feed.refreshAll() }
            } catch is CancellationError { phase = .stopped } catch { phase = .failed(ErrorText(error)) }
        }
    }
}

/// While saving. Looking up links is the only part that takes long enough to count.
private struct SavingProgress: View {
    @Environment(LibraryTransfer.self) private var transfer

    var body: some View {
        VStack(spacing: Spacing.m) {
            if let progress = transfer.linkProgress {
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
                    Text("Looking up link \(min(progress.done + 1, progress.total)) of \(progress.total)").foregroundStyle(Theme.text)
                }
                Text("Everything else is saved already.").font(.meta).foregroundStyle(Theme.secondaryText)
            } else {
                LoadingState(label: "Saving")
                Text("Saving to your library").foregroundStyle(Theme.text)
            }
        }
        .frame(maxWidth: 420)
        .padding(Spacing.xl)
        .frame(maxWidth: .infinity)
    }
}
