import AVFoundation
import Observation
import SkerryModel
import UIKit

/// A file the user imported. It is a copy in the app's own folder, so the original can be moved or deleted.
struct LocalFile: Identifiable, Hashable, Codable, Sendable {
    var id: UUID
    var item: MediaItem
    var fileName: String
    var byteSize: Int64
    var addedAt: Date
}

/// "My Files": media the user brings in from the Files app. These are not downloads and need no permission record.
@MainActor @Observable
final class LocalFiles {
    /// Artwork addresses look like `skerry-local://<file>.jpg`, because the container's own path changes with every app update.
    nonisolated static let artworkScheme = "skerry-local"

    /// Newest first.
    private(set) var files: [LocalFile] = []
    private(set) var isImporting = false

    @ObservationIgnored let folder: URL
    private var index: URL { folder.appending(path: "index.json") }

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: index) else { return }
        do { files = try JSONDecoder().decode([LocalFile].self, from: data) } catch {
            // Keep the unreadable list for a later version instead of writing over it.
            try? FileManager.default.moveItem(at: index, to: folder.appending(path: "index-unreadable-\(UUID().uuidString).json"))
        }
    }

    func file(for ref: MediaRef) -> LocalFile? { files.first { $0.item.ref == ref } }
    func url(for ref: MediaRef) -> URL? { file(for: ref).map { folder.appending(path: $0.fileName) } }
    var usedBytes: Int64 { files.reduce(0) { $0 + $1.byteSize } }

    /// Everything the player screen needs; there is no server to ask.
    func detail(for ref: MediaRef) -> MediaDetail? {
        guard let file = file(for: ref), let url = url(for: ref) else { return nil }
        let stream = StreamOption(url: url, label: "File", isAudioOnly: file.item.kind == .audio)
        return MediaDetail(item: file.item, descriptionText: file.item.summary ?? "", playback: .streams([stream]))
    }

    /// Copies files picked with `.fileImporter`. Returns the names that could not be imported.
    func importFiles(_ urls: [URL]) async -> [String] {
        isImporting = true
        defer { isImporting = false }
        var failed: [String] = []
        for url in urls {
            do {
                let file = try await Self.copy(url, into: folder)
                files.insert(file, at: 0)
                try save()
            } catch {
                failed.append(url.lastPathComponent)
            }
        }
        return failed
    }

    func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = files.firstIndex(where: { $0.id == id }) else { return }
        files[i].item.title = title
        try? save()
    }

    func delete(_ id: UUID) {
        guard let i = files.firstIndex(where: { $0.id == id }) else { return }
        let file = files.remove(at: i)
        try? FileManager.default.removeItem(at: folder.appending(path: file.fileName))
        try? FileManager.default.removeItem(at: folder.appending(path: "\(file.id.uuidString).jpg"))
        try? save()
    }

    /// Only for the demo, which has its own file.
    func seed(_ seeded: [LocalFile]) { files = seeded }

    private func save() throws { try JSONEncoder().encode(files).write(to: index, options: .atomic) }

    private struct Unplayable: Error {}

    nonisolated private static func copy(_ source: URL, into folder: URL) async throws -> LocalFile {
        let isScoped = source.startAccessingSecurityScopedResource()
        defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
        let id = UUID()
        let type = source.pathExtension.lowercased()
        let fileName = type.isEmpty ? id.uuidString : "\(id.uuidString).\(type)"
        let target = folder.appending(path: fileName)
        try FileManager.default.copyItem(at: source, to: target)
        do {
            let asset = AVURLAsset(url: target)
            let (length, isPlayable, metadata) = try await asset.load(.duration, .isPlayable, .commonMetadata)
            guard isPlayable else { throw Unplayable() }
            let hasVideo = try await !asset.loadTracks(withMediaType: .video).isEmpty
            let seconds = length.seconds
            let title = try await text(.commonIdentifierTitle, in: metadata)
            let artist = try await text(.commonIdentifierArtist, in: metadata)
            var artwork: URL?
            if let image = await picture(of: asset, metadata: metadata, hasVideo: hasVideo), let data = image.jpegData(compressionQuality: 0.8) {
                try data.write(to: folder.appending(path: "\(id.uuidString).jpg"))
                artwork = URL(string: "\(artworkScheme)://\(id.uuidString).jpg")
            }
            let size = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            let name = source.deletingPathExtension().lastPathComponent
            let item = MediaItem(ref: MediaRef(.local, id: id.uuidString), title: title ?? name, thumbnailURL: artwork,
                                 duration: seconds.isFinite && seconds > 0 ? seconds : nil, kind: hasVideo ? .video : .audio, summary: artist)
            return LocalFile(id: id, item: item, fileName: fileName, byteSize: Int64(size), addedAt: .now)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    nonisolated private static func text(_ id: AVMetadataIdentifier, in metadata: [AVMetadataItem]) async throws -> String? {
        guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: id).first else { return nil }
        let value = try await item.load(.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    nonisolated private static func picture(of asset: AVURLAsset, metadata: [AVMetadataItem], hasVideo: Bool) async -> UIImage? {
        if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await item.load(.dataValue), let image = ImageLoader.downsample(data, pixels: 1400) { return image }
        guard hasVideo else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        // A few seconds in: the first frame is often black.
        guard let frame = try? await generator.image(at: CMTime(seconds: 5, preferredTimescale: 600)).image else { return nil }
        return UIImage(cgImage: frame)
    }

    /// For `ImageLoader`.
    nonisolated static func artworkGenerator(folder: URL) -> ImageLoader.Generator {
        { url, pixels in
            // Not `url.host()`, which may change the case of the name.
            guard let name = url.absoluteString.components(separatedBy: "://").last, !name.contains("/"),
                  let data = try? Data(contentsOf: folder.appending(path: name)) else { return nil }
            return ImageLoader.downsample(data, pixels: pixels)
        }
    }
}
