import Foundation
import SkerryModel

/// The subscription list both NewPipe and PipePipe export and import as JSON.
public enum NewPipeSubscriptions {
    public static func importJSON(_ data: Data) throws -> ImportedLibrary {
        let json = Data(try decodeText(data).utf8)
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: json)
        } catch DecodingError.keyNotFound, DecodingError.typeMismatch, DecodingError.valueNotFound {
            throw TransferError.unrecognized
        } catch {
            throw TransferError.damagedFile("not valid JSON")
        }

        var found = SubscriptionCollector(), skips = SkipCounter(), links = UniqueList<URL>()
        for entry in file.subscriptions {
            guard let entry = entry.value else { skips.add("Subscriptions that can't be read"); continue }
            switch NewPipeService().channel(service: entry.service, url: entry.url) {
            case .found(let ref): found.add(ref, name: entry.name)
            case .link(let url): links.append(url)
            case .skip(let reason): skips.add(reason)
            }
        }
        return ImportedLibrary(subscriptions: found.subscriptions, links: links.elements, skipped: skips.skipped)
    }

    /// PipePipe has no built-in media.ccc.de or PeerTube, so it may ignore those entries.
    public static func exportJSON(_ subscriptions: [ChannelSummary]) throws -> ExportedFile {
        var skips = SkipCounter()
        var entries: [ExportFile.Entry] = []
        for channel in subscriptions {
            let id = channel.ref.id
            switch channel.ref.source {
            case .youtube: entries.append(.init(service_id: 0, url: "https://www.youtube.com/channel/\(id)", name: channel.name))
            case .ccc: entries.append(.init(service_id: 2, url: "https://media.ccc.de/c/\(id)", name: channel.name))
            case .peertube: entries.append(.init(service_id: 3, url: "https://\(channel.ref.host)/video-channels/\(id)", name: channel.name))
            case .podcast, .archive, .local: skips.add("\(channel.ref.source.displayName) channels can't be stored in this format")
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(ExportFile(app_version: "Skerry", app_version_int: 1, subscriptions: entries))
        return ExportedFile(data: data, skipped: skips.skipped)
    }

    private struct File: Decodable {
        var subscriptions: [Lenient]
    }

    /// One unreadable entry must not cost the user the others. A wrong type counts as a missing value.
    private struct Lenient: Decodable {
        struct Entry { var service: Int; var url: String?; var name: String? }
        enum Key: String, CodingKey { case service_id, url, name }
        var value: Entry?
        init(from decoder: any Decoder) throws {
            guard let fields = try? decoder.container(keyedBy: Key.self) else { return }
            value = Entry(service: (try? fields.decode(Int.self, forKey: .service_id)) ?? 0,
                          url: try? fields.decode(String.self, forKey: .url), name: try? fields.decode(String.self, forKey: .name))
        }
    }

    private struct ExportFile: Encodable {
        struct Entry: Encodable { var service_id: Int; var url: String; var name: String }
        var app_version: String
        var app_version_int: Int
        var subscriptions: [Entry]
    }
}
