import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SkerryModel

/// A comment tied to a moment, shown as a bullet over native-tier video or in a list beside it.
public struct TimedComment: Identifiable, Hashable, Codable, Sendable {
    public enum Position: String, Codable, Sendable, CaseIterable { case scrolling, top, bottom }
    public var id: String
    public var time: Double
    public var text: String
    public var author: String?
    /// For blocking and reporting. Nil for comments from a file.
    public var authorID: String?
    public var commentID: String?
    public var position: Position
    /// 0xRRGGBB. Nil means the user's default.
    public var color: UInt32?
    /// Relative to the user's text size.
    public var scale: Double
    public init(id: String, time: Double, text: String, author: String? = nil, authorID: String? = nil, commentID: String? = nil,
                position: Position = .scrolling, color: UInt32? = nil, scale: Double = 1) {
        self.id = id; self.time = time; self.text = text; self.author = author; self.authorID = authorID; self.commentID = commentID
        self.position = position; self.color = color; self.scale = scale
    }
}

public enum TimedCommentFileError: Error, Equatable, Sendable {
    /// Neither kind of file this app reads.
    case notRecognised
    /// XML that is broken or cut short.
    case damaged(line: Int)
}

public enum TimedComments {
    public struct ImportResult: Hashable, Sendable {
        /// Sorted by time.
        public var comments: [TimedComment]
        /// Entries that could not be used.
        public var skipped: Int
    }

    /// One timed comment for every timestamp in `comments`, sorted by time. Filter the comments first: blocked authors are not checked here.
    /// A line with one timestamp at its start or end loses it; other lines are kept whole.
    public static func extract(from comments: [Comment], duration: Double?, maxLength: Int = 100) -> [TimedComment] {
        var out: [TimedComment] = []
        for comment in comments {
            let lines = comment.text.split(whereSeparator: \.isNewline).map { (text: String($0), matches: Timestamps.find(in: String($0))) }
            let untimed = lines.filter(\.matches.isEmpty).map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            var used: Set<Double> = []
            for (line, matches) in lines {
                for match in matches where known(duration).map({ match.seconds < $0 }) ?? true {
                    var text = matches.count == 1 ? withoutEdge(line, match.range) : line.trimmingCharacters(in: .whitespaces)
                    if text.isEmpty { text = untimed }
                    guard !text.isEmpty, used.insert(match.seconds).inserted else { continue }
                    if text.count > maxLength { text = text.prefix(max(maxLength - 1, 0)) + "…" }
                    out.append(TimedComment(id: "\(comment.id)@\(Int(match.seconds))", time: match.seconds, text: text, author: comment.authorName,
                                            authorID: comment.authorID, commentID: comment.id))
                }
            }
        }
        return sorted(out)
    }

    /// Reads a danmaku XML file (`<d p="time,mode,size,color,…">text</d>`) or a JSON file: a list, or an object with a `comments` list,
    /// of `{"time": 12.5 or "1:23", "text": "…", "author": "…", "position": "scrolling|top|bottom", "color": "#RRGGBB"}`.
    public static func importFile(_ data: Data) throws -> ImportResult {
        let start = data.first { !" \t\r\n".utf8.contains($0) && ![0xEF, 0xBB, 0xBF].contains($0) }
        var result = start == UInt8(ascii: "<") ? try readXML(data) : try readJSON(data)
        result.comments = sorted(result.comments)
        return result
    }

    private static func sorted(_ comments: [TimedComment]) -> [TimedComment] { comments.sorted { ($0.time, $0.id) < ($1.time, $1.id) } }

    /// Takes the timestamp with its own brackets and dashes, but not a smiley or a bracketed remark beside it.
    private static func withoutEdge(_ line: String, _ range: Range<String.Index>) -> String {
        func strip(_ part: Substring, _ pattern: String) -> String { part.replacingOccurrences(of: pattern, with: "", options: .regularExpression) }
        let before = line[..<range.lowerBound], after = line[range.upperBound...]
        if strip(before, #"^\s*[-–—*•]*\s*[(\[<]*$"#).isEmpty {
            return strip(after, #"^[)\]>]*\s*(?:[-–—|]+>?|:+(?=\s|$))?"#).trimmingCharacters(in: .whitespaces)
        }
        if strip(after, #"^[)\]>]*\s*$"#).isEmpty {
            return strip(before, #"(?:(?<!\s)\s*[-–—|:]+)?(?:(?<!\s)\s*)?[(\[<]*$"#).trimmingCharacters(in: .whitespaces)
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    private static func readXML(_ data: Data) throws -> ImportResult {
        // Real files hold control characters that XML does not allow, and one would stop the parser.
        let parser = XMLParser(data: data.filter { $0 >= 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D })
        let reader = DanmakuReader()
        parser.delegate = reader
        // On Linux `parse()` can succeed on a file that is cut short, so the open tags are counted too.
        guard parser.parse(), reader.openTags == 0 else { throw TimedCommentFileError.damaged(line: parser.lineNumber) }
        guard reader.total > 0 else { throw TimedCommentFileError.notRecognised }
        return ImportResult(comments: reader.comments, skipped: reader.total - reader.comments.count)
    }

    private static func readJSON(_ data: Data) throws -> ImportResult {
        let root: JSONValue
        do { root = try JSONDecoder().decode(JSONValue.self, from: data) } catch { throw TimedCommentFileError.notRecognised }
        guard let list = root.array ?? root["comments"]?.array else { throw TimedCommentFileError.notRecognised }
        let comments = list.enumerated().compactMap { index, entry -> TimedComment? in
            guard let time = entry["time"]?.number ?? entry["time"]?.string.flatMap({ Timestamps.find(in: $0).first?.seconds }), time >= 0,
                  let text = entry["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
            let hex = entry["color"]?.string.flatMap { $0.hasPrefix("#") && $0.count == 7 ? UInt32($0.dropFirst(), radix: 16) : nil }
            return TimedComment(id: "file-\(index)", time: time, text: text, author: entry["author"]?.string,
                                position: entry["position"]?.string.flatMap(TimedComment.Position.init) ?? .scrolling, color: hex)
        }
        return ImportResult(comments: comments, skipped: list.count - comments.count)
    }
}

private final class DanmakuReader: NSObject, XMLParserDelegate {
    var comments: [TimedComment] = []
    var total = 0
    var openTags = 0
    private var attributes: String?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        openTags += 1
        guard name == "d" else { return }
        total += 1
        self.attributes = attributes["p"]
        text = ""
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, foundCDATA data: Data) { text += String(decoding: data, as: UTF8.self) }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        openTags -= 1
        guard name == "d", let fields = attributes?.split(separator: ",", omittingEmptySubsequences: false), fields.count >= 4 else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let time = Double(fields[0]), time.isFinite, time >= 0, !trimmed.isEmpty else { return }
        let position: TimedComment.Position
        switch fields[1] {
        case "1", "2", "3", "6": position = .scrolling
        case "4": position = .bottom
        case "5": position = .top
        default: return // 7 and up hold positioned text or code, not plain comments
        }
        comments.append(TimedComment(id: "file-\(total)", time: time, text: trimmed, position: position, color: UInt32(fields[3]).map { $0 & 0xFFFFFF },
                                     scale: Double(fields[2]).flatMap { $0.isFinite ? $0 : nil }.map { min(max($0 / 25, 0.5), 2) } ?? 1)) // 25 is the normal size
    }
}
