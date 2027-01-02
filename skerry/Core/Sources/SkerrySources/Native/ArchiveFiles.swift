import Foundation

/// Picks the playable files of an item. An item can hold one film in several encodings, or many films or tracks.
struct ArchiveFiles {
    struct Media {
        var name: String, label: String, ext: String, height: Int?, duration: Double?, size: Int64?, isAudioOnly: Bool
    }
    struct Caption {
        var name: String, language: String, isAutomatic: Bool
    }

    private(set) var media: [Media] = []
    private(set) var captions: [Caption] = []

    private struct Candidate {
        var file: SourceJSON, name: String, ext: String, isAudio: Bool, quality: Int, work: String
        var height: Int { file["height"].int ?? 0 }
    }

    init(_ files: [SourceJSON], isAudioItem: Bool) {
        let open = files.filter { $0["private"].bool != true }
        let byName = Dictionary(open.compactMap { f in f["name"].string.map { ($0, f) } }, uniquingKeysWith: { a, _ in a })
        let candidates: [Candidate] = open.compactMap { f in
            guard let name = f["name"].string else { return nil }
            let ext = (name as NSString).pathExtension.lowercased(), format = f["format"].string?.lowercased() ?? ""
            let isAudio = ["mp3", "m4a"].contains(ext)
            guard isAudio || ["mp4", "m4v"].contains(ext) else { return nil }
            // The Archive's own h.264 and VBR files are made for streaming; originals can be huge or oddly encoded.
            let quality = format.hasPrefix("h.264") || format == "vbr mp3" ? 3 : format.contains("512kb") || format.contains("64kb") ? 1 : 2
            let original = f["source"].string == "derivative" ? f["original"].string : nil
            return Candidate(file: f, name: name, ext: ext, isAudio: isAudio, quality: quality, work: original ?? name)
        }

        // Of an audio item only the sound is offered, unless it has none, like a concert film filed under audio.
        let hasVideo = candidates.contains { !$0.isAudio } && !(isAudioItem && candidates.contains(where: \.isAudio))
        let works = Dictionary(grouping: candidates.filter { $0.isAudio != hasVideo }, by: \.work)
        if works.count == 1, hasVideo, let versions = works.values.first {
            let audio = candidates.filter(\.isAudio).max { $0.quality < $1.quality }
            media = versions.sorted { ($0.quality, $0.height) > ($1.quality, $1.height) }
                .map { Self.media($0, label: $0.height > 0 ? "\($0.height)p" : $0.file["format"].string ?? "Video") }
                + [audio].compactMap { $0.map { Self.media($0, label: "Audio only") } }
        } else {
            // Different works: one entry each, named after the track.
            var entries = works.compactMap { work, versions in
                versions.max { $0.quality < $1.quality }.map { (track: Self.track(byName[work]) ?? Self.track($0.file), work: work, best: $0) }
            }
            entries.sort { $0.work.compare($1.work, options: .numeric) == .orderedAscending }
            // Track numbers only help when every file has its own; they start over on each disc of a set.
            if Set(entries.compactMap(\.track)).count == entries.count { entries.sort { ($0.track ?? 0) < ($1.track ?? 0) } }
            media = entries
                .map { entry in
                    let stem = ((entry.work as NSString).lastPathComponent as NSString).deletingPathExtension
                    return Self.media(entry.best, label: byName[entry.work]?["title"].string ?? entry.best.file["title"].string ?? stem)
                }
        }

        captions = open.compactMap { f in
            guard let name = f["name"].string, ["srt", "vtt"].contains((name as NSString).pathExtension.lowercased()) else { return nil }
            let tag = ((name as NSString).deletingPathExtension as NSString).pathExtension.lowercased()
            return Caption(name: name, language: (2...3).contains(tag.count) && tag != "asr" ? tag : "und", isAutomatic: name.lowercased().contains(".asr."))
        }
    }

    /// "2" or "2/10".
    private static func track(_ f: SourceJSON?) -> Int? { f?["track"].string?.split(separator: "/").first.flatMap { Int($0) } }

    private static func media(_ c: Candidate, label: String) -> Media {
        Media(name: c.name, label: label, ext: c.ext, height: c.isAudio || c.height == 0 ? nil : c.height,
              duration: c.file["length"].string.flatMap(DurationText.parse), size: c.file["size"].int.map(Int64.init), isAudioOnly: c.isAudio)
    }
}
