import Foundation
import Testing
@testable import SkerryTransfer

@Suite struct ZipTests {
    /// Written by a different zip tool, streaming, so it has data descriptors and a deflated entry.
    static let foreignZip = Data(base64Encoded: "UEsDBBQACAgIAIMYIlwAAAAAAAAAAAAAAAARAAAAbm90ZXMvbMOkc21pZy50eHQryk/OVijIz89RKBplDQIWAFBLBwhDG1upEQAAAJABAABQSwMEFAAIAAAAgxgiXAAAAAAAAAAAAAAAAAkAAABwbGFpbi50eHRzdG9yZWQgYnl0ZXNQSwcIeHemDwwAAAAMAAAAUEsBAhQDFAAICAgAgxgiXEMbW6kRAAAAkAEAABEAAAAAAAAAAAAAAIABAAAAAG5vdGVzL2zDpHNtaWcudHh0UEsBAhQDFAAIAAAAgxgiXHh3pg8MAAAADAAAAAkAAAAAAAAAAAAAAIABUAAAAHBsYWluLnR4dFBLBQYAAAAAAgACAHYAAACTAAAAAAA=")!

    @Test func readsDeflatedAndStoredEntries() throws {
        let zip = try ZipReader(data: Self.foreignZip)
        #expect(zip.entries.map(\.name) == ["notes/läsmig.txt", "plain.txt"])
        #expect(try zip.data(for: zip.entries[0]) == Data(String(repeating: "rock pool ", count: 40).utf8))
        #expect(try zip.data(for: zip.entries[1]) == Data("stored bytes".utf8))
    }

    @Test func readsFromASliceWithItsOwnIndices() throws {
        let padded = Data("xxxx".utf8) + Self.foreignZip
        let zip = try ZipReader(data: padded.dropFirst(4))
        #expect(try zip.data(for: zip.entries[1]) == Data("stored bytes".utf8))
    }

    @Test func roundTripsThroughWriter() throws {
        let files = [ZipFile(name: "a/ö.json", data: Data("{}".utf8)), ZipFile(name: "empty", data: Data())]
        let zip = try ZipReader(data: try ZipWriter.archive(files))
        #expect(try zip.entries.map { ZipFile(name: $0.name, data: try zip.data(for: $0)) } == files)
    }

    /// A Takeout with photos or mail in it easily passes 20,000 files.
    @Test func readsArchivesWithManyFiles() throws {
        let files = (0..<30_000).map { ZipFile(name: "p/\($0)", data: Data()) } + [ZipFile(name: "subscriptions.csv", data: Data(TakeoutTests.csv.utf8))]
        #expect(try importLibrary(data: try ZipWriter.archive(files), fileName: "takeout.zip").subscriptions.count == 3)
    }

    @Test func refusesEntriesOverTheLimit() throws {
        var limits = ZipReader.Limits()
        limits.maxEntryBytes = 100
        let zip = try ZipReader(data: Self.foreignZip, limits: limits)
        #expect(throws: TransferError.tooLarge(limitBytes: 100)) { try zip.data(for: zip.entries[0]) }
        limits.maxEntries = 1
        #expect(throws: TransferError.self) { try ZipReader(data: Self.foreignZip, limits: limits) }
    }

    @Test func refusesEntriesThatUnpackToMoreThanTheyDeclare() throws {
        var bytes = Self.foreignZip
        // Uncompressed size in the first central directory record: 400 becomes 40.
        let directory = bytes.range(of: Data([0x50, 0x4B, 1, 2]))!.lowerBound
        bytes.replaceSubrange(directory + 24..<directory + 28, with: [40, 0, 0, 0])
        let zip = try ZipReader(data: bytes)
        #expect(throws: TransferError.self) { try zip.data(for: zip.entries[0]) }
    }

    @Test func refusesImpossibleCompressionBeforeAllocating() throws {
        var bytes = Self.foreignZip
        let directory = bytes.range(of: Data([0x50, 0x4B, 1, 2]))!.lowerBound
        bytes.replaceSubrange(directory + 24..<directory + 28, with: [0, 0, 0, 0x10])
        let zip = try ZipReader(data: bytes)
        #expect(throws: TransferError.self) { try zip.data(for: zip.entries[0]) }
    }

    @Test func detectsDamage() throws {
        #expect(throws: TransferError.self) { try ZipReader(data: Data()) }
        #expect(throws: TransferError.self) { try ZipReader(data: Self.foreignZip.prefix(200)) }
        var flipped = Self.foreignZip
        let stored = flipped.range(of: Data("stored bytes".utf8))!.lowerBound
        flipped[stored] ^= 0xFF
        let zip = try ZipReader(data: flipped)
        #expect(throws: TransferError.self) { try zip.data(for: zip.entries[1]) }
    }

    @Test func reportsEncryption() throws {
        var bytes = Self.foreignZip
        let directory = bytes.range(of: Data([0x50, 0x4B, 1, 2]))!.lowerBound
        bytes[directory + 8] |= 1
        let zip = try ZipReader(data: bytes)
        #expect(throws: TransferError.encryptedArchive) { try zip.data(for: zip.entries[0]) }
    }

    /// Any single damaged byte must end in a result or a thrown error, never a crash.
    @Test func survivesEveryFlippedByte() {
        for i in Self.foreignZip.indices {
            for mask: UInt8 in [0xFF, 0x01, 0x80] {
                var bytes = Self.foreignZip
                bytes[i] ^= mask
                guard let zip = try? ZipReader(data: bytes) else { continue }
                for entry in zip.entries { _ = try? zip.data(for: entry) }
            }
        }
    }
}
