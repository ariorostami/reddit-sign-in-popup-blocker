import Foundation

public enum TransferError: Error, Equatable, Sendable {
    case empty
    case unrecognized
    case tooLarge(limitBytes: Int)
    case damagedArchive(String)
    case encryptedArchive
    case unsupportedArchive(String)
    case damagedDatabase(String)
    /// The zip or database is intact, but holds nothing Skerry knows.
    case notABackup
    case damagedFile(String)
    case nothingToImport
    /// A temporary copy could not be written.
    case storage(String)
}

extension TransferError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .empty: "This file is empty."
        case .unrecognized: "Skerry doesn't recognise this file. It can import NewPipe and PipePipe backups and subscription lists, YouTube subscriptions from Google Takeout, OPML, and plain lists of links."
        case .tooLarge(let limit): "This file holds more than the \(limit / 1_000_000) MB Skerry can import."
        case .damagedArchive(let detail): "This zip file is damaged (\(detail)). Try exporting it again."
        case .encryptedArchive: "This zip file is protected with a password. Unzip it first, then import what's inside."
        case .unsupportedArchive(let detail): "This kind of zip file isn't supported (\(detail)). Unzip it first, then import what's inside."
        case .damagedDatabase(let detail): "The library in this backup is damaged (\(detail)). Try exporting it again."
        case .notABackup: "There is no NewPipe or PipePipe library and no YouTube subscription list in this file."
        case .damagedFile(let detail): "This file is damaged (\(detail)). Try exporting it again."
        case .nothingToImport: "This file has the right format, but there is nothing in it to import."
        case .storage(let detail): "Skerry couldn't make a temporary copy of this file (\(detail)). Check that there is free space."
        }
    }
}

/// Limit for the text formats. Real exports are far below it.
let maximumTextBytes = 50_000_000

/// Text as UTF-8, or UTF-16 when it starts with a byte order mark.
func decodeText(_ data: Data) throws -> String {
    guard data.count <= maximumTextBytes else { throw TransferError.tooLarge(limitBytes: maximumTextBytes) }
    let isUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
    guard let text = String(data: data, encoding: isUTF16 ? .utf16 : .utf8) else {
        throw TransferError.damagedFile("its text can't be decoded")
    }
    return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
}
