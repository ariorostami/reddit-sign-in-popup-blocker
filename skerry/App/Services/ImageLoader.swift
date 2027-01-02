import ImageIO
import SkerryModel
import UIKit

/// Loads, downsamples and caches artwork. Views use `Artwork` or `Avatar` instead of calling this.
actor ImageLoader {
    /// Draws the image for a private URL scheme, such as artwork of imported files. Returns nil when there is none.
    typealias Generator = @Sendable (URL, _ pixels: CGFloat) -> UIImage?

    private let session: URLSession
    private let generators: [String: Generator]
    private let memory = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]

    init(generators: [String: Generator] = [:]) {
        self.generators = generators
        let c = URLSessionConfiguration.default
        c.urlCache = URLCache(memoryCapacity: 0, diskCapacity: 150_000_000,
                              directory: URL.cachesDirectory.appending(path: "Artwork", directoryHint: .isDirectory))
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 20
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        session = URLSession(configuration: c)
        memory.totalCostLimit = 60_000_000
    }

    /// `pixels` is the longest side wanted, in pixels. Nil when there is no image or it cannot be loaded.
    func image(_ url: URL, pixels: CGFloat) async -> UIImage? {
        // A few fixed sizes, so that rows and cards share entries.
        let size: CGFloat = pixels <= 200 ? 200 : pixels <= 600 ? 600 : 1400
        let key = "\(Int(size)) \(url.absoluteString)"
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = running[key] { return await task.value }
        let task = Task { await self.load(url, pixels: size) }
        running[key] = task
        let image = await task.value
        running[key] = nil
        if let image { memory.setObject(image, forKey: key as NSString, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4)) }
        return image
    }

    private func load(_ url: URL, pixels: CGFloat) async -> UIImage? {
        if let scheme = url.scheme, let generate = generators[scheme] { return generate(url, pixels) }
        if url.isFileURL { return (try? Data(contentsOf: url)).flatMap { Self.downsample($0, pixels: pixels) } }
        // https first; plain http only when the host has nothing else.
        for address in [HTTPSFirstClient.secure(url), url].compactMap({ $0 }) {
            guard let (data, response) = try? await session.data(from: address),
                  (response as? HTTPURLResponse)?.statusCode ?? 0 < 400, let image = Self.downsample(data, pixels: pixels) else { continue }
            return image
        }
        return nil
    }

    func clear() {
        memory.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    /// Bytes of artwork on disk.
    var diskUsage: Int { session.configuration.urlCache?.currentDiskUsage ?? 0 }

    static func downsample(_ data: Data, pixels: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
