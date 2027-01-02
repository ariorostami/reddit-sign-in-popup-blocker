import Foundation
import SkerryModel

func item(_ id: String, _ title: String = "Tide tables explained", channel: String? = "harbour", name: String = "Harbour Light",
          duration: Double? = 300, kind: MediaKind = .video, sensitive: Bool = false) -> MediaItem {
    MediaItem(ref: MediaRef(.peertube, host: "video.example", id: id), title: title,
              channel: channel.map { ChannelSummary(ref: ChannelRef(.peertube, host: "video.example", id: $0), name: name) },
              duration: duration, kind: kind, isSensitive: sensitive)
}

func comment(_ id: String, _ text: String, author: String = "Mara", authorID: String? = nil, likes: Int? = nil) -> Comment {
    Comment(id: id, authorName: author, authorID: authorID ?? author.lowercased() + "@video.example", text: text, likeCount: likes)
}

/// Repeatable random numbers, so that shuffles are the same on every run.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
