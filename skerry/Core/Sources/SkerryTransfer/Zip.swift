import CZlib
import Foundation

/// A named file to put in an archive.
public struct ZipFile: Hashable, Sendable {
    public var name: String
    public var data: Data
    public init(name: String, data: Data) { self.name = name; self.data = data }
}

/// Reads zip archives without touching the file system, so an entry's name can never decide where anything is written.
public struct ZipReader: Sendable {
    public struct Entry: Hashable, Sendable {
        public var name: String
        public var compressedSize: Int
        public var uncompressedSize: Int
        fileprivate var flags: Int
        fileprivate var method: Int
        fileprivate var checksum: UInt32
        fileprivate var headerOffset: Int
    }

    public struct Limits: Hashable, Sendable {
        public var maxEntries: Int
        /// Unpacked size of a single entry.
        public var maxEntryBytes: Int
        public init(maxEntries: Int = 65_534, maxEntryBytes: Int = 500_000_000) {
            self.maxEntries = maxEntries; self.maxEntryBytes = maxEntryBytes
        }
    }

    public let entries: [Entry]
    private let bytes: LittleEndianBytes
    private let limits: Limits

    /// Reads only the directory. Nothing is unpacked until `data(for:)`.
    public init(data: Data, limits: Limits = Limits()) throws {
        let bytes = LittleEndianBytes(data: data)
        let end = try Self.endRecord(in: bytes)
        let count = try bytes.int16(at: end + 10), start = try bytes.int32(at: end + 16)
        guard count != 0xFFFF, start != 0xFFFF_FFFF else { throw TransferError.unsupportedArchive("ZIP64") }
        guard count <= limits.maxEntries else { throw TransferError.unsupportedArchive("more than \(limits.maxEntries) files") }

        var entries: [Entry] = []
        var at = start
        for _ in 0..<count {
            guard try bytes.int32(at: at) == 0x0201_4B50 else { throw TransferError.damagedArchive("bad directory") }
            let nameLength = try bytes.int16(at: at + 28)
            let name = try bytes.slice(at: at + 46, count: nameLength)
            entries.append(Entry(
                name: String(decoding: name, as: UTF8.self),
                compressedSize: try bytes.int32(at: at + 20), uncompressedSize: try bytes.int32(at: at + 24),
                flags: try bytes.int16(at: at + 8), method: try bytes.int16(at: at + 10),
                checksum: UInt32(try bytes.int32(at: at + 16)), headerOffset: try bytes.int32(at: at + 42)))
            at += 46 + nameLength + (try bytes.int16(at: at + 30)) + (try bytes.int16(at: at + 32))
        }
        self.entries = entries
        self.bytes = bytes
        self.limits = limits
    }

    public func data(for entry: Entry) throws -> Data {
        guard entry.flags & 1 == 0 else { throw TransferError.encryptedArchive }
        guard entry.uncompressedSize <= limits.maxEntryBytes else { throw TransferError.tooLarge(limitBytes: limits.maxEntryBytes) }
        guard try bytes.int32(at: entry.headerOffset) == 0x0403_4B50 else { throw TransferError.damagedArchive("bad file header") }
        let start = entry.headerOffset + 30 + (try bytes.int16(at: entry.headerOffset + 26)) + (try bytes.int16(at: entry.headerOffset + 28))
        let packed = try bytes.slice(at: start, count: entry.compressedSize)

        let result: Data
        switch entry.method {
        case 0:
            guard entry.compressedSize == entry.uncompressedSize else { throw TransferError.damagedArchive("sizes don't match") }
            result = Data(packed)
        case 8: result = try Self.unpack(packed, size: entry.uncompressedSize)
        default: throw TransferError.unsupportedArchive("compression method \(entry.method)")
        }
        guard Self.checksum(result) == entry.checksum else { throw TransferError.damagedArchive("checksum doesn't match") }
        return result
    }

    private static func endRecord(in bytes: LittleEndianBytes) throws -> Int {
        // The record is 22 bytes plus a comment of up to 65,535, at the very end of the file.
        let last = bytes.count - 22
        guard last >= 0 else { throw TransferError.damagedArchive("no directory") }
        for at in stride(from: last, through: max(0, last - 0xFFFF), by: -1)
        where try bytes.int32(at: at) == 0x0605_4B50 && at + 22 + bytes.int16(at: at + 20) == bytes.count {
            return at
        }
        throw TransferError.damagedArchive("no directory")
    }

    /// Never writes more than `size` bytes, whatever the packed data asks for.
    private static func unpack(_ packed: Data, size: Int) throws -> Data {
        // Deflate can't pack tighter than about 1032:1, so a larger claim is false and not worth allocating for.
        guard size <= packed.count * 1033 + 64 else { throw TransferError.damagedArchive("sizes don't match") }
        var stream = z_stream()
        guard inflateInit2_(&stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw TransferError.storage("not enough memory")
        }
        defer { inflateEnd(&stream) }
        // One spare byte, so that data longer than it claims to be is noticed.
        var output = Data(count: size + 1)
        let status = packed.withUnsafeBytes { source in
            output.withUnsafeMutableBytes { target in
                stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: UInt8.self).baseAddress)
                stream.avail_in = UInt32(clamping: source.count)
                stream.next_out = target.bindMemory(to: UInt8.self).baseAddress
                stream.avail_out = UInt32(clamping: target.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END, Int(stream.total_out) == size else { throw TransferError.damagedArchive("can't be unpacked") }
        output.removeLast()
        return output
    }

    fileprivate static func checksum(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { UInt32(truncatingIfNeeded: crc32_z(0, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)) }
    }
}

/// Writes archives without compression.
public enum ZipWriter {
    public static func archive(_ files: [ZipFile]) throws -> Data {
        guard files.count < 0xFFFF else { throw TransferError.unsupportedArchive("more than 65,534 files") }
        var output = Data(), directory = Data()
        for file in files {
            let name = Data(file.name.utf8)
            guard name.count <= 0xFFFF else { throw TransferError.unsupportedArchive("a file name is too long") }
            let offset = output.count
            guard offset + file.data.count < 0xFFFF_FFFF else { throw TransferError.tooLarge(limitBytes: 0xFFFF_FFFF) }

            var shared = Data() // the part both headers have in common
            shared.append16(20)            // version needed
            shared.append16(1 << 11)       // names are UTF-8
            shared.append16(0)             // stored
            shared.append16(0)             // time: midnight
            shared.append16(0x21)          // date: 1980-01-01, so equal input gives equal output
            shared.append32(Int(ZipReader.checksum(file.data)))
            shared.append32(file.data.count)
            shared.append32(file.data.count)
            shared.append16(name.count)
            shared.append16(0)             // extra field

            output.append32(0x0403_4B50)
            output += shared
            output += name
            output += file.data

            directory.append32(0x0201_4B50)
            directory.append16(20)         // version made by
            directory += shared
            directory.append16(0)          // comment
            directory.append16(0)          // disk
            directory.append16(0)          // internal attributes
            directory.append32(0)          // external attributes
            directory.append32(offset)
            directory += name
        }
        let start = output.count
        output += directory
        output.append32(0x0605_4B50)
        output.append32(0)                 // disk numbers
        output.append16(files.count)
        output.append16(files.count)
        output.append32(directory.count)
        output.append32(start)
        output.append16(0)                 // comment
        return output
    }
}

/// Bounds-checked reads at offsets counted from the start of `data`, whatever its own indices are.
private struct LittleEndianBytes: Sendable {
    let data: Data
    var count: Int { data.count }

    func slice(at offset: Int, count: Int) throws -> Data {
        guard offset >= 0, count >= 0, count <= data.count, offset <= data.count - count else {
            throw TransferError.damagedArchive("cut short")
        }
        let start = data.startIndex + offset
        return data[start..<start + count]
    }
    func int16(at offset: Int) throws -> Int { try integer(at: offset, count: 2) }
    func int32(at offset: Int) throws -> Int { try integer(at: offset, count: 4) }
    private func integer(at offset: Int, count: Int) throws -> Int {
        try slice(at: offset, count: count).reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}

private extension Data {
    mutating func append16(_ value: Int) { append(contentsOf: [UInt8(truncatingIfNeeded: value), UInt8(truncatingIfNeeded: value >> 8)]) }
    mutating func append32(_ value: Int) { append16(value); append16(value >> 16) }
}
