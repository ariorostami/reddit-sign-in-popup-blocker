import Foundation
import SkerryModel
import Synchronization

/// Many podcast feeds still list `http://` addresses whose servers also speak https. This tries https first and remembers the answer per host,
/// so plain http is only used where nothing else works.
final class HTTPSFirstClient: HTTPClient {
    private let base: any HTTPClient
    /// True: the host answered over https. False: it did not.
    private let secureHosts = Mutex<[String: Bool]>([:])

    init(_ base: any HTTPClient) { self.base = base }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let host = request.url.host(), let secure = Self.secure(request.url), known(host) != false else { return try await base.send(request) }
        var upgraded = request
        upgraded.url = secure
        do {
            let response = try await base.send(upgraded)
            if response.status < 400 {
                remember(host, true)
                return response
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Falls through to plain http, which also reports the error when the device is offline.
        }
        let response = try await base.send(request)
        remember(host, false)
        return response
    }

    /// The https form of a media address when its host supports it. For AVPlayer and downloads, which make their own requests.
    func upgraded(_ url: URL) async -> URL {
        guard let host = url.host(), let secure = Self.secure(url) else { return url }
        if let isSecure = known(host) { return isSecure ? secure : url }
        let response = try? await base.send(HTTPRequest(secure, method: "HEAD"))
        guard let response else { return url }
        remember(host, response.status < 400)
        return response.status < 400 ? secure : url
    }

    private func known(_ host: String) -> Bool? { secureHosts.withLock { $0[host] } }
    private func remember(_ host: String, _ isSecure: Bool) { secureHosts.withLock { $0[host] = isSecure } }

    /// Nil when `url` is not plain http on the default port.
    static func secure(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http", url.port == nil || url.port == 80,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.scheme = "https"
        parts.port = nil
        return parts.url
    }
}
