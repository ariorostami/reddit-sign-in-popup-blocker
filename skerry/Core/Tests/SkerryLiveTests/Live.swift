import Foundation
import SkerryModel
import Synchronization
import Testing

/// These tests ask the real services whether their answers still have the shape Skerry expects:
/// `SKERRY_LIVE=1 swift test --filter SkerryLiveTests`. Without the variable they are skipped.
///
/// They don't care what the services answer, as long as there is something and every field Skerry shows is filled.
/// Each check prints one line for the CI summary: `LIVE | result | service | check | detail |`.
enum Live {
    static let isOn = ProcessInfo.processInfo.environment["SKERRY_LIVE"] == "1"

    /// Runs one check and prints its outcome. A failure fails the test but not the checks after it; those that need the result get nil.
    /// `body` returns the result and, in a few words, what it found.
    @discardableResult
    static func check<T>(
        _ service: String, _ name: String, at location: SourceLocation = #_sourceLocation, _ body: (LiveClient) async throws -> (T, String)
    ) async -> T? {
        let client = LiveClient()
        do {
            let (value, found) = try await body(client)
            line("ok", service, name, found)
            return value
        } catch {
            let reason = (error as? URLError)?.localizedDescription ?? "\(error)"
            line("FAILED", service, name, ([reason] + client.failures).joined(separator: "; "))
            Issue.record(error, "\(service), \(name)", sourceLocation: location)
            return nil
        }
    }

    private static func line(_ result: String, _ service: String, _ name: String, _ detail: String) {
        // One table cell: no line breaks or column separators.
        let detail = detail.split(whereSeparator: \.isNewline).joined(separator: " ").replacing("|", with: "/").prefix(300)
        FileHandle.standardOutput.write(Data("LIVE | \(result) | \(service) | \(name) | \(detail) |\n".utf8))
    }

    /// Every item needs what a list row shows.
    static func expectComplete(_ items: [MediaItem], needsLength: Bool = true) throws {
        try need(!items.isEmpty, "the list is empty")
        try need(Set(items.map(\.id)).count == items.count, "an item is listed twice")
        for item in items {
            try need(!item.title.isEmpty, "no title: \(item.id)")
            try need(!item.isSensitive, "a sensitive item got through: \(item.id)")
            try need(item.webURL != nil, "no web address: \(item.id)")
        }
        // Some entries really lack these. When most do, the field has moved.
        func mostly(_ what: String, _ has: (MediaItem) -> Bool) throws {
            let count = items.count(where: has)
            try need(count * 2 > items.count, "only \(count) of \(items.count) items have \(what)")
        }
        try mostly("a date") { $0.publishedAt != nil }
        try mostly("artwork") { $0.thumbnailURL != nil }
        try mostly("a channel") { $0.channel?.name.isEmpty == false }
        if needsLength { try mostly("a length") { $0.duration != nil || $0.kind == .live } }
    }

    /// The player seeks by asking for a part of the file, so the server must answer a range with only that range.
    static func expectSeekable(_ stream: StreamOption, _ client: LiveClient) async throws -> String {
        if stream.isHLS {
            let playlist = try await client.get(stream.url)
            try need(playlist.data.starts(with: Data("#EXTM3U".utf8)), "not an HLS playlist")
            return "HLS playlist from \(playlist.url.host() ?? "?")"
        }
        let part = try await client.send(HTTPRequest(stream.url, headers: ["Range": "bytes=0-1023"]))
        try need(part.status == 206, "HTTP \(part.status) instead of 206 from \(part.url.host() ?? "?")")
        try need(part.data.count == 1024, "\(part.data.count) bytes instead of 1024")
        let type = part.headers["content-type"] ?? "no type"
        try need(!type.hasPrefix("text/"), "the media address answers with \(type)")
        return "206, \(type), from \(part.url.host() ?? "?")"
    }
}

/// Stops a check with a reason that reads well in the summary, which `#require`'s own error doesn't.
struct Unexpected: Error, CustomStringConvertible { var description: String }

func need(_ isTrue: Bool, _ problem: @autoclosure () -> String) throws { if !isTrue { throw Unexpected(description: problem()) } }

func need<T>(_ value: T?, _ problem: @autoclosure () -> String) throws -> T {
    guard let value else { throw Unexpected(description: problem()) }
    return value
}

/// The app's own HTTP client, which also remembers what went wrong: sources carry on without captions, chapters or related items.
final class LiveClient: HTTPClient {
    private let base = URLSessionHTTPClient(appVersion: "live-tests")
    private let problems = Mutex<[String]>([])
    /// "500 example.org/path" for every request that failed twice.
    var failures: [String] { problems.withLock { $0 } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            let response = try await sendOnce(request)
            guard response.status == 429 || response.status >= 500 else { return noting(response) }
        } catch SourceError.offline {}
        // One more try: a single hiccup says nothing about the response's shape.
        try await Task.sleep(for: .seconds(4))
        do { return noting(try await sendOnce(request)) } catch {
            note("\(error)", request.url)
            throw error
        }
    }

    /// Gives up after half a minute, because a server that ignores `Range` would send the whole film.
    private func sendOnce(_ request: HTTPRequest) async throws -> HTTPResponse {
        try await withThrowingTaskGroup(of: HTTPResponse.self) { [base] group in
            group.addTask { try await base.send(request) }
            group.addTask {
                try await Task.sleep(for: .seconds(30))
                throw SourceError.offline
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw SourceError.offline }
            return first
        }
    }

    private func noting(_ response: HTTPResponse) -> HTTPResponse {
        // 404 is how older PeerTube servers say they have no chapters, and how SponsorBlock says there is nothing.
        if response.status >= 400, response.status != 404 { note("HTTP \(response.status)", response.url) }
        return response
    }

    private func note(_ problem: String, _ url: URL) { problems.withLock { $0.append("\(problem) \(url.host() ?? "")\(url.path().prefix(80))") } }
}
