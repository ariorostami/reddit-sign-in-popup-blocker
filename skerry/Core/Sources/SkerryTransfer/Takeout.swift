import Foundation
import SkerryModel

/// YouTube subscriptions from Google Takeout. Header and folder names are translated into the
/// account's language, so columns count by position: channel ID, address, title.
public enum Takeout {
    public static func importCSV(_ data: Data) throws -> ImportedLibrary {
        var found = SubscriptionCollector(), skips = SkipCounter()
        for (index, row) in CSV.rows(try decodeText(data)).enumerated() {
            if let ref = channel(in: row) {
                found.add(ref, name: row.count > 2 ? row[2] : nil)
            } else if index > 0 { // the first row is normally the header
                skips.add("Rows without a YouTube channel ID")
            }
        }
        return ImportedLibrary(subscriptions: found.subscriptions, skipped: skips.skipped)
    }

    /// Finds the list inside a complete Takeout archive by its contents, not by its name.
    public static func importArchive(_ data: Data) throws -> ImportedLibrary {
        let zip = try ZipReader(data: data)
        var budget = 4 * maximumTextBytes
        for entry in csvEntries(in: zip) where entry.uncompressedSize <= maximumTextBytes {
            budget -= entry.uncompressedSize
            guard budget >= 0 else { throw TransferError.tooLarge(limitBytes: 4 * maximumTextBytes) }
            let contents = try zip.data(for: entry)
            // Takeout has other tables too: comments, playlists, and the user's own channel, which also starts with a channel ID.
            guard let text = try? decodeText(contents), isSubscriptionList(text) else { continue }
            return try importCSV(contents)
        }
        throw TransferError.notABackup
    }

    /// The likely files first, so that a large archive is not searched in vain.
    static func csvEntries(in zip: ZipReader) -> [ZipReader.Entry] {
        let tables = zip.entries.filter { $0.name.lowercased().hasSuffix(".csv") }
        return tables.filter { $0.name.lowercased().contains("subscri") } + tables.filter { !$0.name.lowercased().contains("subscri") }
    }

    static func isSubscriptionList(_ text: String) -> Bool {
        CSV.rows(text, limit: 3).contains { $0.count > 1 && channel(in: $0) != nil && SourceLinks.youTubeChannel($0[1]) != nil }
    }

    static func channel(in row: [String]) -> ChannelRef? {
        row.first.flatMap { SourceLinks.youTubeChannel(id: $0.trimmingCharacters(in: .whitespaces)) }
    }
}

enum CSV {
    /// Rows with at least one non-empty field. Works on bytes because Swift treats CR LF as one character.
    static func rows(_ text: String, limit: Int = .max) -> [[String]] {
        let quote = UInt8(ascii: "\""), comma = UInt8(ascii: ","), lineFeed = UInt8(ascii: "\n"), carriageReturn = UInt8(ascii: "\r")
        var rows: [[String]] = [], row: [String] = [], field: [UInt8] = []
        var isQuoted = false, pendingQuote = false
        func endField() { row.append(String(decoding: field, as: UTF8.self)); field.removeAll(keepingCapacity: true) }
        func endRow() {
            endField()
            if row.contains(where: { !$0.isEmpty }) { rows.append(row) }
            row = []
        }
        for byte in text.utf8 {
            if isQuoted {
                if pendingQuote {
                    pendingQuote = false
                    if byte == quote { field.append(quote); continue }
                    isQuoted = false // the quote closed the field; this byte is handled below
                } else {
                    if byte == quote { pendingQuote = true } else { field.append(byte) }
                    continue
                }
            }
            switch byte {
            case quote where field.isEmpty: isQuoted = true
            case comma: endField()
            case lineFeed, carriageReturn:
                endRow()
                if rows.count >= limit { return rows }
            default: field.append(byte)
            }
        }
        endRow()
        return rows
    }
}
