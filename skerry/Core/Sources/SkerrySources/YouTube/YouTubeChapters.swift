import Foundation
import SkerryModel

public enum YouTubeChapters {
    /// Chapters as YouTube defines them: description lines that start with a time, the first at 0:00, ascending, three or more.
    /// Also works on the `summary` of a feed item, which is the full description, so chapters need no API key.
    public static func parse(_ description: String) -> [Chapter] {
        var chapters: [Chapter] = []
        for line in description.split(whereSeparator: \.isNewline) {
            let line = line.drop { !$0.isLetter && !$0.isNumber }
            let time = line.prefix { $0.isASCII && ($0.isNumber || $0 == ":") }
            let parts = time.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
            guard (2...3).contains(parts.count), !parts.contains(nil), parts.dropFirst().allSatisfy({ ($0 ?? 60) < 60 }) else { continue }
            let start = parts.reduce(0.0) { $0 * 60 + Double($1 ?? 0) }
            let title = line.dropFirst(time.count).drop { " \t)]-–—:|.".contains($0) }.trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { continue }
            if let last = chapters.last, start <= last.start { return [] }
            chapters.append(Chapter(start: start, title: title))
        }
        return chapters.count >= 3 && chapters[0].start == 0 ? chapters : []
    }
}
