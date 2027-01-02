import Foundation
import SkerryModel
#if canImport(os)
import os
#endif

enum SourceURL {
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "" }

    /// Encodes every path part and query value fully, so names with slashes, plus signs or `#` stay intact.
    static func make(_ host: String, _ path: [String], _ query: [(String, String)] = []) throws -> URL {
        var s = "https://\(host)/" + path.map(encode).joined(separator: "/")
        if !query.isEmpty { s += "?" + query.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&") }
        guard let url = URL(string: s), url.host() != nil else { throw SourceError.badData("cannot build a URL for \(host)") }
        return url
    }

    /// Only web URLs: service data must not be able to open other schemes.
    static func parse(_ s: String, relativeTo base: URL? = nil) -> URL? {
        guard let url = URL(string: escapingStrays(s.trimmingCharacters(in: .whitespacesAndNewlines)), relativeTo: base)?.absoluteURL,
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http", url.host()?.isEmpty == false else { return nil }
        return url
    }

    /// Encodes what is not allowed after the host and keeps existing escapes. Feeds mix both in one address,
    /// and `URL(string:)` would then encode the escapes a second time.
    private static func escapingStrays(_ s: String) -> String {
        let start = s.range(of: "://").map { s[$0.upperBound...].firstIndex { "/?#".contains($0) } ?? s.endIndex } ?? s.startIndex
        let allowed = unreserved.union(CharacterSet(charactersIn: ":/?#@!$&'()*+,;="))
        let c = Array(s[start...].unicodeScalars)
        var out = String(s[..<start])
        for (i, scalar) in c.enumerated() {
            let isEscape = scalar == "%" && i + 2 < c.count && c[(i + 1)...(i + 2)].allSatisfy(\.properties.isASCIIHexDigit)
            if isEscape || allowed.contains(scalar) { out.unicodeScalars.append(scalar) } else { out += encode(String(Character(scalar))) }
        }
        return out
    }

    static func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Decoded path parts without the leading slash.
    static func path(_ url: URL) -> [String] {
        url.path(percentEncoded: true).split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
    }
}

/// Runs a request whose failure should not stop playback (captions, chapters, related items).
/// The failure is logged; cancellation still propagates.
func optionalPart<T: Sendable>(_ what: String, fallback: T, _ body: () async throws -> T) async throws -> T {
    do {
        return try await body()
    } catch is CancellationError {
        throw CancellationError()
    } catch SourceError.notFound {
        return fallback
    } catch {
        logSourceIssue("\(what): \(error)")
        return fallback
    }
}

func logSourceIssue(_ message: String) {
    #if canImport(os)
    Logger(subsystem: "Skerry", category: "sources").error("\(message)")
    #else
    FileHandle.standardError.write(Data("SkerrySources: \(message)\n".utf8))
    #endif
}

enum LanguageName {
    static func label(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }
}
