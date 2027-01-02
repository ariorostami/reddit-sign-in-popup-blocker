import Foundation

public enum ImportFormat: String, Sendable, CaseIterable, Hashable {
    /// Subscriptions as JSON, from NewPipe or PipePipe.
    case newPipeSubscriptions
    /// The zip both apps write as a full backup.
    case newPipeBackup
    /// `newpipe.db` taken out of that zip.
    case newPipeDatabase
    case takeoutCSV
    case takeoutArchive
    case opml
    case urlList

    public var displayName: String {
        switch self {
        case .newPipeSubscriptions: "NewPipe or PipePipe subscriptions"
        case .newPipeBackup: "NewPipe or PipePipe backup"
        case .newPipeDatabase: "NewPipe or PipePipe database"
        case .takeoutCSV: "YouTube subscriptions (Google Takeout)"
        case .takeoutArchive: "Google Takeout archive"
        case .opml: "OPML feed list"
        case .urlList: "List of links"
        }
    }
}

public enum ImportDetector {
    /// Goes by the contents. The name only settles a table without any rows. Throws a `TransferError` that says what is wrong.
    public static func detect(data: Data, fileName: String) throws -> ImportFormat {
        guard !data.isEmpty else { throw TransferError.empty }
        if data.starts(with: [0x50, 0x4B, 3, 4]) || data.starts(with: [0x50, 0x4B, 5, 6]) {
            let zip = try ZipReader(data: data)
            if NewPipeBackup.databaseEntry(in: zip) != nil { return .newPipeBackup }
            if !Takeout.csvEntries(in: zip).isEmpty { return .takeoutArchive }
            throw TransferError.notABackup
        }
        if data.starts(with: Data("SQLite format 3\0".utf8)) { return .newPipeDatabase }

        // The XML declaration may name an encoding that only the XML parser can read.
        if data.first(where: { ![0x20, 9, 10, 13].contains($0) }) == UInt8(ascii: "<"), OPML.isNamed(in: data) { return .opml }

        let text: String
        do { text = try decodeText(data) } catch TransferError.damagedFile { throw TransferError.unrecognized }
        guard let first = text.first(where: { !$0.isWhitespace }) else { throw TransferError.empty }
        let start = text.drop(while: \.isWhitespace).prefix(5).lowercased()
        switch first {
        case "{":
            _ = try NewPipeSubscriptions.importJSON(data)
            return .newPipeSubscriptions
        case "<" where start != "<http":
            guard text.prefix(4096).range(of: "<opml", options: .caseInsensitive) != nil else { throw TransferError.unrecognized }
            return .opml
        default:
            if CSV.rows(text, limit: 3).contains(where: { Takeout.channel(in: $0) != nil }) { return .takeoutCSV }
            if try !URLList.parse(text: text).isEmpty { return .urlList }
            if fileName.lowercased().hasSuffix(".csv") { return .takeoutCSV }
            throw TransferError.unrecognized
        }
    }
}

/// Reads any supported file. Every error is a `TransferError` with a message fit for the user.
/// Can take seconds for a large backup, so call it off the main actor.
public func importLibrary(data: Data, fileName: String) throws -> ImportedLibrary {
    let library = switch try ImportDetector.detect(data: data, fileName: fileName) {
    case .newPipeSubscriptions: try NewPipeSubscriptions.importJSON(data)
    case .newPipeBackup: try NewPipeBackup.importArchive(data)
    case .newPipeDatabase: try NewPipeBackup.importDatabase(data)
    case .takeoutCSV: try Takeout.importCSV(data)
    case .takeoutArchive: try Takeout.importArchive(data)
    case .opml: try OPML.importData(data)
    case .urlList: ImportedLibrary(links: try URLList.parse(data))
    }
    guard !library.isEmpty || !library.skipped.isEmpty else { throw TransferError.nothingToImport }
    return library
}
