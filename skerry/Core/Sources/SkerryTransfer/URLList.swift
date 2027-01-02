import Foundation

/// Links in plain text, one per line or mixed with other words.
public enum URLList {
    public static func parse(_ data: Data) throws -> [URL] { try parse(text: try decodeText(data)) }

    /// In order, without repeats.
    public static func parse(text: String) throws -> [URL] {
        // Links that touch: Markdown writes `[text](link)`, often with the link as its own text, and lists use commas.
        let text = text.replacingOccurrences(of: "](", with: "] (")
            .replacingOccurrences(of: "[,;|](?=https?://)", with: " ", options: [.regularExpression, .caseInsensitive])
        let pattern = try NSRegularExpression(pattern: "(?:https?://|(?<![\\w@./-])www\\.)[^\\s<>\"]+", options: .caseInsensitive)
        var seen: Set<URL> = [], urls: [URL] = []
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let found = Array(text[range])
            // Punctuation after a link belongs to the sentence, and so does a bracket that the link doesn't open itself.
            var unopened = ["(": 0, "[": 0] as [Character: Int]
            for character in found {
                switch character {
                case "(", "[": unopened[character, default: 0] -= 1
                case ")": unopened["(", default: 0] += 1
                case "]": unopened["[", default: 0] += 1
                default: break
                }
            }
            var length = found.count
            trimming: while length > 0 {
                switch found[length - 1] {
                case ".", ",", ";", ":", "!", "?", "'": break
                case ")" where unopened["(", default: 0] > 0: unopened["(", default: 0] -= 1
                case "]" where unopened["[", default: 0] > 0: unopened["[", default: 0] -= 1
                default: break trimming
                }
                length -= 1
            }
            let link = String(found[..<length])
            let address = link.lowercased().hasPrefix("www.") ? "https://" + link : link
            guard let url = URL(string: address), url.host?.contains(".") == true, seen.insert(url).inserted else { continue }
            urls.append(url)
        }
        return urls
    }
}
