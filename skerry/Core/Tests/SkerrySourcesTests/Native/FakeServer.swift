import Foundation
import SkerryModel

/// Answers requests from a table keyed by "host/path"; the query is ignored for matching but recorded.
actor FakeServer: HTTPClient {
    struct Answer: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = ""
    }

    private var answers: [String: @Sendable (HTTPRequest) -> Answer] = [:]
    private(set) var requests: [HTTPRequest] = []

    init(_ bodies: [String: String] = [:]) {
        for (k, body) in bodies { answers[k] = { _ in Answer(body: body) } }
    }

    func on(_ key: String, _ answer: @escaping @Sendable (HTTPRequest) -> Answer) { answers[key] = answer }
    func on(_ key: String, status: Int) { answers[key] = { _ in Answer(status: status) } }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let path = (request.url.host() ?? "") + request.url.path(percentEncoded: true)
        let a = answers[path].map { $0(request) } ?? Answer(status: 404)
        return HTTPResponse(status: a.status, headers: a.headers, data: Data(a.body.utf8), url: request.url)
    }

    func queries(_ key: String) -> [[String: String]] {
        requests.filter { ($0.url.host() ?? "") + $0.url.path(percentEncoded: true) == key }.map { r in
            let items = URLComponents(url: r.url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $0 + "," + $1 })
        }
    }
}

func url(_ s: String) throws -> URL {
    guard let u = URL(string: s) else { throw SourceError.badData("test URL \(s)") }
    return u
}

func date(_ s: String) throws -> Date { try Date(s, strategy: .iso8601) }

extension Playback {
    var options: [StreamOption] { if case .streams(let s) = self { s } else { [] } }
}

extension SearchResult {
    var media: MediaItem? { if case .media(let m) = self { m } else { nil } }
    var channel: ChannelInfo? { if case .channel(let c) = self { c } else { nil } }
}
