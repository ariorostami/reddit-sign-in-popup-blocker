import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPRequest: Hashable, Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public init(_ url: URL, method: String = "GET", headers: [String: String] = [:], body: Data? = nil) {
        self.url = url; self.method = method; self.headers = headers; self.body = body
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Keys are lowercased.
    public var headers: [String: String]
    public var data: Data
    public var url: URL
    public init(status: Int, headers: [String: String] = [:], data: Data, url: URL) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        self.data = data; self.url = url
    }
}

public protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public struct URLSessionHTTPClient: HTTPClient {
    private let session: URLSession
    private let userAgent: String

    /// `appVersion` only identifies the app to services such as the Internet Archive, which ask for it. No user data is sent.
    public init(appVersion: String) {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: c)
        userAgent = "Skerry/\(appVersion) (iOS; open source)"
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var r = URLRequest(url: request.url)
        r.httpMethod = request.method
        r.httpBody = request.body
        r.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        do {
            let (data, response) = try await session.data(for: r)
            guard let http = response as? HTTPURLResponse else { throw SourceError.badData("not an HTTP response") }
            var headers: [String: String] = [:]
            for (k, v) in http.allHeaderFields { headers["\(k)"] = "\(v)" }
            return HTTPResponse(status: http.statusCode, headers: headers, data: data, url: http.url ?? request.url)
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .timedOut, .cannotConnectToHost, .cannotFindHost:
                throw SourceError.offline
            default: throw e
            }
        }
    }
}

extension HTTPClient {
    /// GETs `url`, mapping HTTP failures to `SourceError`.
    public func get(_ url: URL, headers: [String: String] = [:]) async throws -> HTTPResponse {
        let r = try await send(HTTPRequest(url, headers: headers))
        switch r.status {
        case 200..<300: return r
        case 404, 410: throw SourceError.notFound
        case 429, 503: throw SourceError.rateLimited(retryAfter: r.headers["retry-after"].flatMap(Double.init))
        default: throw SourceError.http(r.status)
        }
    }
}
