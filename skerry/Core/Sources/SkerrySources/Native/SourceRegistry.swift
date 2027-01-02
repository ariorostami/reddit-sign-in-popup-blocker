import Foundation
import SkerryModel

public struct SourceRegistry: Sendable {
    public var sources: [SourceID: any MediaSource]

    public init(_ sources: [any MediaSource]) {
        self.sources = Dictionary(sources.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
    }

    public subscript(id: SourceID) -> (any MediaSource)? { sources[id] }

    /// Throws `SourceError.unsupported` when the source is not in this build.
    public func source(_ id: SourceID) throws -> any MediaSource {
        guard let s = sources[id] else { throw SourceError.unsupported }
        return s
    }

    /// Nil when no source recognises the URL. A source's failure is only reported if no other source takes the link.
    public func resolve(_ url: URL) async throws -> ResolvedLink? {
        // Podcasts go last: they judge by the look of the URL, the others by host.
        let order = SourceID.allCases.filter { $0 != .podcast } + [.podcast]
        var failure: (any Error)?
        for source in order.compactMap({ sources[$0] }) {
            do {
                if let link = try await source.resolve(url) { return link }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failure = failure ?? error
            }
        }
        if let failure { throw failure }
        return nil
    }
}
