import Foundation

/// Times such as `1:23` or `1:02:03` written in text.
public enum Timestamps {
    public struct Match: Hashable, Sendable {
        public var range: Range<String.Index>
        public var seconds: Double
    }

    // Not part of a longer number, a word, a clock time such as 12:30pm, or an ISO date.
    private static let pattern = makeRegex(#"(?<![0-9A-Za-z:.])(?:([0-9]{1,3}):)?([0-9]{1,3}):([0-5][0-9])(?![0-9A-Za-z]|:[0-9])"#)

    public static func find(in text: String) -> [Match] {
        pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            func number(_ group: Int) -> Int? { Range(match.range(at: group), in: text).flatMap { Int(text[$0]) } }
            guard let range = Range(match.range, in: text), let minutes = number(2), let seconds = number(3) else { return nil }
            let hours = number(1)
            if hours != nil, minutes > 59 { return nil }
            return Match(range: range, seconds: Double((hours ?? 0) * 3600 + minutes * 60 + seconds))
        }
    }
}

/// A piece of a description or comment. Joining every `string` gives the original text back.
public enum TextSegment: Hashable, Sendable {
    case text(String)
    case link(String, URL)
    case timestamp(String, seconds: Double)

    public var string: String {
        switch self {
        case .text(let s), .link(let s, _), .timestamp(let s, _): s
        }
    }

    // Stops at brackets and quotes that are never part of a link, and at CJK punctuation, which follows links without a space.
    private static let link = makeRegex(#"(?<![A-Za-z0-9@/.])(?:https?://|www\.)[^\s<>"“”「」『』（）【】。、，！？]+"#)

    /// Finds web links and timestamps. Timestamps at or past `duration` stay plain text.
    public static func split(_ text: String, duration: Double? = nil) -> [TextSegment] {
        var found: [(Range<String.Index>, TextSegment)] = []
        for match in link.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            let string = trimTrailing(text[range])
            let address = string.lowercased().hasPrefix("www.") ? "https://" + string : String(string)
            guard let url = URL(string: address), let host = url.host(), !host.isEmpty else { continue }
            found.append((string.startIndex..<string.endIndex, .link(String(string), url)))
        }
        let links = found.map(\.0)
        for match in Timestamps.find(in: text) where !links.contains(where: { $0.overlaps(match.range) }) {
            if let duration = known(duration), match.seconds >= duration { continue }
            found.append((match.range, .timestamp(String(text[match.range]), seconds: match.seconds)))
        }
        found.sort { $0.0.lowerBound < $1.0.lowerBound }
        var out: [TextSegment] = []
        var at = text.startIndex
        for (range, segment) in found {
            if at < range.lowerBound { out.append(.text(String(text[at..<range.lowerBound]))) }
            out.append(segment)
            at = range.upperBound
        }
        if at < text.endIndex { out.append(.text(String(text[at...]))) }
        return out
    }

    /// Drops punctuation that belongs to the sentence, and a closing bracket that was not opened inside the link.
    private static func trimTrailing(_ link: Substring) -> Substring {
        var s = link
        var counts: [Character: Int] = [:]
        for c in s where "()[]{}".contains(c) { counts[c, default: 0] += 1 }
        while let last = s.last {
            if ".,;:!?'*’…".contains(last) { s.removeLast(); continue }
            guard let open = ([")": "(", "]": "[", "}": "{"] as [Character: Character])[last],
                  counts[last, default: 0] > counts[open, default: 0] else { break }
            s.removeLast()
            counts[last, default: 0] -= 1
        }
        return s
    }
}

/// For patterns written in this package; a mistake in one is a programming error that the tests catch.
private func makeRegex(_ pattern: String) -> NSRegularExpression {
    do { return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) } catch { fatalError("Bad built-in pattern \(pattern): \(error)") }
}
