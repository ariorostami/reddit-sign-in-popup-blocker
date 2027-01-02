import Foundation

/// Every error `LibraryStore` throws is one of these.
public enum LibraryError: Error, Equatable, Sendable {
    /// The file could not be opened, or is not a library.
    case cannotOpen(String)
    /// The file was written by a later version of Skerry.
    case newerDatabase(found: Int, supported: Int)
    /// SQLite reported a failure. `code` is the extended result code.
    case database(code: Int, message: String)
    case corruptRecord(String)
    case notFound
    /// A media or channel reference that cannot be stored and read back, such as one with an empty id.
    case invalidReference(String)
    case invalidValue(String)
    case downloadNotPermitted
    case invalidSnapshot(String)
    case newerSnapshot(found: Int, supported: Int)
}
