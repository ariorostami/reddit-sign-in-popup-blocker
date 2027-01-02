import SkerryLogic
import SkerryModel
import SwiftUI
import UniformTypeIdentifiers

/// "My Files": video and sound the user brought in from the Files app.
struct LocalFilesView: View {
    @Environment(AppModel.self) private var app
    @Environment(PlayerModel.self) private var player
    @Environment(LocalFiles.self) private var files
    @AppStorage("localFiles.sort") private var sort = LocalFileSort.newest
    @State private var search = ""
    @State private var isPicking = false
    @State private var failed: [String] = []
    @State private var renaming: LocalFile?
    @State private var name = ""
    @State private var deleting: LocalFile?

    var body: some View {
        content
            .screen("localFiles", title: "My Files")
            .toolbar { toolbar }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.movie, .audio, .audiovisualContent], allowsMultipleSelection: true, onCompletion: picked)
            .alert("Rename", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { file in
                TextField("Title", text: $name)
                Button("Save") { files.rename(file.id, to: name) }.disabled(name.trimmedName.isEmpty)
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this file?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
                                titleVisibility: .visible, presenting: deleting) { file in
                Button("Delete file", role: .destructive) { delete(file) }
            } message: { file in
                Text("“\(file.item.title)” is deleted from Skerry. The file you added it from isn't touched.")
            }
            .alert("Some files can't be played", isPresented: Binding { !failed.isEmpty } set: { if !$0 { failed = [] } }) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Not added: \(failed.formatted(.list(type: .and))). They may be damaged, protected, or in a format that iOS doesn't play.")
            }
            .task(id: files.files.map(\.id)) { await app.loadProgress(for: files.files.map(\.item.ref)) }
    }

    @ViewBuilder private var content: some View {
        if files.files.isEmpty {
            ScrollView {
                if files.isImporting {
                    LoadingState(label: "Adding files")
                } else {
                    EmptyState("No files yet", message: "Add video or sound from the Files app. Skerry keeps its own copy, so the original can be moved or deleted.",
                               symbol: "folder.badge.plus", actionTitle: "Choose files") { isPicking = true }
                        .padding(.top, Spacing.xxl)
                }
            }
        } else { list }
    }

    private var list: some View {
        let shown = shown
        return List {
            HStack(spacing: Spacing.s) {
                Text("\(LibraryText.items(files.files.count)) · \(Format.fileSize(files.usedBytes))").font(.subheadline).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 0)
                if files.isImporting { ProgressView().accessibilityLabel("Adding files") }
            }
            .libraryHeaderRow()
            ForEach(shown) { row($0, in: shown.map(\.item)) }
            if shown.isEmpty { EmptyState("No matches", message: "No file has “\(search.trimmedName)” in its title.", symbol: "magnifyingglass").libraryWideRow() }
        }
        .listStyle(.plain)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Title")
    }

    private var shown: [LocalFile] {
        let words = search.split(whereSeparator: \.isWhitespace)
        return sort.apply(to: files.files.filter { file in words.allSatisfy { file.item.title.localizedStandardContains($0) } })
    }

    private func row(_ file: LocalFile, in list: [MediaItem]) -> some View {
        Button { app.open(file.item, in: list) } label: { MediaRow(item: file.item, note: "\(Format.fileSize(file.byteSize)) · added \(Format.relative(file.addedAt))") }
            .buttonStyle(.plain)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                // Not the destructive role: it takes the row away before the question is answered.
                Button("Delete", systemImage: "trash") { deleting = file }.tint(Theme.kelp)
                Button("Rename", systemImage: "pencil") { rename(file) }.tint(Theme.slate)
            }
            .mediaActions(file.item, extra: [
                MediaAction(title: "Rename…", symbol: "pencil") { rename(file) },
                MediaAction(title: "Delete file…", symbol: "trash", isDestructive: true) { deleting = file },
            ])
            .plainRow()
            .accessibilityIdentifier("media.\(file.item.id)")
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if files.files.count > 1 {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort by", selection: $sort) { ForEach(LocalFileSort.allCases, id: \.self) { Text($0.title).tag($0) } }
                } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
                    .accessibilityIdentifier("localFiles.sort")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add files", systemImage: "plus") { isPicking = true }.disabled(files.isImporting).accessibilityIdentifier("localFiles.add")
        }
    }

    // MARK: Actions

    private func picked(_ result: Result<[URL], any Error>) {
        switch result {
        case .failure(let error): app.show(error)
        case .success(let urls):
            guard !urls.isEmpty else { return }
            Task {
                let bad = await files.importFiles(urls)
                failed = bad
                let added = urls.count - bad.count
                if added > 0 { app.show(added == 1 ? "1 file added" : "\(added.formatted()) files added", symbol: "folder.badge.plus") }
            }
        }
    }

    private func rename(_ file: LocalFile) {
        name = file.item.title
        renaming = file
    }

    private func delete(_ file: LocalFile) {
        if player.item?.ref == file.item.ref { player.close() }
        files.delete(file.id)
        app.show("File deleted", symbol: "trash")
    }
}

private enum LocalFileSort: String, CaseIterable {
    case newest, title, size

    var title: String {
        switch self {
        case .newest: "Newest first"
        case .title: "Title"
        case .size: "Largest first"
        }
    }

    /// `files` are newest first.
    func apply(to files: [LocalFile]) -> [LocalFile] {
        switch self {
        case .newest: files
        case .title: files.sorted { $0.item.title.localizedStandardCompare($1.item.title) == .orderedAscending }
        case .size: files.sorted { $0.byteSize > $1.byteSize }
        }
    }
}
