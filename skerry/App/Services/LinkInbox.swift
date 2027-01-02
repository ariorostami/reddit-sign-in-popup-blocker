import Foundation

/// Links handed over by the share extension. Compiled into both the app and the extension.
enum LinkInbox {
    static let appGroup = "group.com.ariorostami.skerry"
    private static let key = "sharedLinks"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Called by the extension. False when the shared container is not available.
    @discardableResult
    static func add(_ url: URL) -> Bool {
        guard let defaults, FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil else { return false }
        var links = defaults.stringArray(forKey: key) ?? []
        links.removeAll { $0 == url.absoluteString }
        links.append(url.absoluteString)
        defaults.set(Array(links.suffix(50)), forKey: key)
        return true
    }

    /// Called by the app. Returns the links, oldest first, and empties the inbox.
    static func take() -> [URL] {
        guard let defaults, let links = defaults.stringArray(forKey: key), !links.isEmpty else { return [] }
        defaults.removeObject(forKey: key)
        return links.compactMap(URL.init(string:))
    }

    /// The first web address in `text`.
    static func firstLink(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).lazy
            .compactMap(\.url).first { $0.scheme == "https" || $0.scheme == "http" }
    }
}
