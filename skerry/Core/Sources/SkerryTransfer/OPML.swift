import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SkerryModel

/// The feed list format podcast apps and feed readers share.
public enum OPML {
    /// Each folder becomes a group holding every feed below it, including those in folders inside it.
    public static func importData(_ data: Data) throws -> ImportedLibrary {
        guard !data.isEmpty else { throw TransferError.empty }
        guard data.count <= maximumTextBytes else { throw TransferError.tooLarge(limitBytes: maximumTextBytes) }
        let reader = OPMLReader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        let isComplete = parser.parse()
        guard reader.isOPML else { throw TransferError.unrecognized }
        // A file cut short is not an error to every platform's parser, so open elements are checked too.
        guard isComplete, reader.depth == 0 else { throw TransferError.damagedFile("line \(parser.lineNumber) of the OPML can't be read") }
        return reader.library
    }

    /// Whether the start of a file in any encoding that extends ASCII mentions OPML.
    static func isNamed(in data: Data) -> Bool {
        String(decoding: data.prefix(4096), as: UTF8.self).range(of: "<opml", options: .caseInsensitive) != nil
    }

    /// Writes podcasts, and YouTube channels by their public feed. A channel in several groups appears in each.
    public static func export(subscriptions: [ChannelSummary], groups: [ImportedGroup] = [], title: String) -> ExportedFile {
        var skips = SkipCounter()
        var lines: [ChannelRef: String] = [:]
        for channel in subscriptions {
            let feed: String
            switch channel.ref.source {
            case .podcast: feed = channel.ref.id
            case .youtube: feed = "https://www.youtube.com/feeds/videos.xml?channel_id=" + channel.ref.id
            case .peertube, .ccc, .archive, .local:
                skips.add("\(channel.ref.source.displayName) channels can't be stored in this format")
                continue
            }
            let name = escape(channel.name)
            lines[channel.ref] = "<outline type=\"rss\" text=\"\(name)\" title=\"\(name)\" xmlUrl=\"\(escape(feed))\"/>"
        }

        var text = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
        <head><title>\(escape(title))</title></head>
        <body>

        """
        for group in groups {
            text += "<outline text=\"\(escape(group.name))\">\n"
            for member in group.members { if let line = lines[member] { text += "  " + line + "\n" } }
            text += "</outline>\n"
        }
        let grouped = Set(groups.flatMap(\.members))
        for channel in subscriptions where !grouped.contains(channel.ref) {
            if let line = lines[channel.ref] { text += line + "\n" }
        }
        text += "</body>\n</opml>\n"
        return ExportedFile(data: Data(text.utf8), skipped: skips.skipped)
    }

    private static func escape(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\n", "\r", "\t": result += "&#\(scalar.value);"
            case "\u{0}"..<"\u{20}", "\u{FFFE}", "\u{FFFF}": break // not allowed in XML in any form
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

private final class OPMLReader: NSObject, XMLParserDelegate {
    private(set) var isOPML = false
    private(set) var depth = 0
    /// Names of the open outlines. Nil for a feed, which is not a folder even when it has children.
    private var open: [(folder: String?, hasChildren: Bool)] = []
    private var found = SubscriptionCollector(), skips = SkipCounter(), links = UniqueList<URL>()
    private var groupNames = UniqueList<String>(), members: [String: UniqueList<ChannelRef>] = [:]

    var library: ImportedLibrary {
        ImportedLibrary(subscriptions: found.subscriptions, groups: groupNames.elements.map { ImportedGroup(name: $0, members: members[$0]?.elements ?? []) }, links: links.elements, skipped: skips.skipped)
    }

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        depth += 1
        if depth == 1 { isOPML = element.lowercased() == "opml" }
        guard isOPML, element.lowercased() == "outline" else { return }
        // Apps disagree on the capitals in "xmlUrl".
        let values = Dictionary(attributes.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { first, _ in first })
        let name = values["text"].nonBlank ?? values["title"].nonBlank
        if !open.isEmpty { open[open.count - 1].hasChildren = true }
        if let address = values["xmlurl"].nonBlank {
            open.append((nil, false))
            addFeed(address, name: name)
        } else {
            open.append((name ?? "Untitled group", false))
        }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        depth -= 1
        guard isOPML, element.lowercased() == "outline", let outline = open.popLast() else { return }
        if outline.folder != nil, !outline.hasChildren { skips.add("Entries without a feed address") }
    }

    private func addFeed(_ address: String, name: String?) {
        let ref: ChannelRef
        if SourceLinks.isYouTube(address) {
            if let channel = SourceLinks.youTubeChannel(address) {
                ref = channel
            } else if let link = SourceLinks.youTubeNamedChannel(address) {
                links.append(link)
                return
            } else {
                return skips.add("YouTube playlist feeds are not supported")
            }
        } else if let feed = Self.feedAddress(address) {
            ref = ChannelRef(.podcast, id: feed)
        } else {
            return skips.add("Entries with a feed address that can't be read")
        }
        found.add(ref, name: name)
        for (index, outline) in open.enumerated() {
            guard let folder = outline.folder else { continue }
            // Some apps wrap the whole list in a folder called "feeds".
            if index == 0, folder == "feeds" { continue }
            groupNames.append(folder)
            members[folder, default: UniqueList()].append(ref)
        }
    }

    /// Feed links often use schemes made up to open a podcast app.
    private static func feedAddress(_ address: String) -> String? {
        var address = address
        if let scheme = ["feed:", "pcast:", "itpc:", "podcast:"].first(where: { address.lowercased().hasPrefix($0) }) {
            address = String(address.dropFirst(scheme.count))
            if address.hasPrefix("//") { address = "https:" + address }
        }
        // A line break would end up between feed and episode in `MediaRef.podcast(feed:guid:)`.
        guard !address.contains(where: \.isNewline), let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
        return address
    }
}
