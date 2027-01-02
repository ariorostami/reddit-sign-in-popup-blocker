import Foundation
import SkerryModel
@testable import SkerryStore

func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + n * 86_400) }

let tidepool = ChannelSummary(ref: ChannelRef(.peertube, host: "video.tidepool.example", id: "harbour_notes"), name: "Harbour Notes",
                              avatarURL: URL(string: "https://video.tidepool.example/a.png"))
let kettle = ChannelSummary(ref: ChannelRef(.podcast, id: "https://feeds.example/kettle.xml"), name: "éclair & Kettle")
let orbit = ChannelSummary(ref: ChannelRef(.youtube, id: "UCorbitorbitorbitorbit01"), name: "Slow Orbit")

func video(_ id: String, _ title: String? = nil, in channel: ChannelSummary? = tidepool, duration: Double? = 600, published: Date? = day(1),
           kind: MediaKind = .video, sensitive: Bool = false) -> MediaItem {
    MediaItem(ref: MediaRef(channel?.ref.source ?? .peertube, host: channel?.ref.host ?? "video.tidepool.example", id: id),
              title: title ?? "Video \(id)", channel: channel, duration: duration, publishedAt: published, kind: kind, isSensitive: sensitive)
}

func makeStore(subscribed: [ChannelSummary] = []) async throws -> LibraryStore {
    let store = try LibraryStore(path: ":memory:")
    for (i, c) in subscribed.enumerated() { try await store.subscribe(to: c, at: day(Double(i))) }
    return store
}

/// A fresh folder per call, removed by the caller's `defer`.
func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("skerry-store-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

let openOption = DownloadOption(url: URL(string: "https://video.tidepool.example/f/1.mp4")!, label: "720p", fileExtension: "mp4",
                                byteSize: 5_000, permission: .openLicense("CC BY 4.0"))
