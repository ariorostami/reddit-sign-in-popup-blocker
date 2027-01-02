import Foundation
import SkerryModel

/// Read-only view of a JSON document. Services change field types and drop fields between versions,
/// so a missing or oddly typed value reads as nil instead of failing the whole response.
struct SourceJSON {
    private let raw: Any?

    init(data: Data) throws {
        do {
            raw = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw SourceError.badData("not JSON")
        }
    }

    private init(raw: Any?) { self.raw = raw }

    subscript(key: String) -> SourceJSON { SourceJSON(raw: (raw as? [String: Any])?[key]) }

    var isObject: Bool { raw is [String: Any] }
    var array: [SourceJSON] { (raw as? [Any])?.map(SourceJSON.init(raw:)) ?? [] }

    /// Nil for empty strings.
    var string: String? {
        if let s = raw as? String { return s.isEmpty ? nil : s }
        return (raw as? NSNumber)?.stringValue
    }

    var double: Double? {
        let d = (raw as? NSNumber)?.doubleValue
            ?? (raw as? String).flatMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        return d.flatMap { $0.isFinite ? $0 : nil }
    }

    var int: Int? { double.flatMap { Int(exactly: $0.rounded(.towardZero)) } }

    var bool: Bool? {
        if let n = raw as? NSNumber { return n.boolValue }
        switch (raw as? String)?.lowercased() {
        case "true", "1", "yes": return true
        case "false", "0", "no": return false
        default: return nil
        }
    }

    /// For fields that are a string or an array of strings depending on how many values there are.
    var strings: [String] {
        if let list = raw as? [Any] { return list.compactMap { SourceJSON(raw: $0).string } }
        return string.map { [$0] } ?? []
    }

    func url(relativeTo base: URL? = nil) -> URL? { string.flatMap { SourceURL.parse($0, relativeTo: base) } }
}
