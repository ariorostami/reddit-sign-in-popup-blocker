import Foundation

public struct SubtitleCue: Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double
    /// Plain text; may hold line breaks.
    public var text: String
    public init(start: Double, end: Double, text: String) { self.start = start; self.end = end; self.text = text }
}

public enum SubtitleError: Error, Equatable, Sendable { case notSubtitles }

/// WebVTT or SRT. Styling and positions are left out.
public struct Subtitles: Hashable, Sendable {
    /// Sorted by start time.
    public let cues: [SubtitleCue]
    /// Cues left out because their times could not be read.
    public let skippedCues: Int
    /// `latestEnd[i]` is the latest end among `cues[...i]`, so a lookup knows when to stop walking back.
    private let latestEnd: [Double]

    public init(cues: [SubtitleCue]) { self.init(cues: cues, skippedCues: 0) }

    private init(cues: [SubtitleCue], skippedCues: Int) {
        self.cues = cues.sorted { $0.start < $1.start }
        self.skippedCues = skippedCues
        var latest = -Double.infinity
        latestEnd = self.cues.map { latest = max(latest, $0.end); return latest }
    }

    public init(data: Data) throws {
        let isUTF16 = data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF])
        // Older SRT files are often Windows-1252, which has no marker; ISO Latin 1 accepts any byte.
        let text = isUTF16 ? String(data: data, encoding: .utf16)
            : String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
        guard let text else { throw SubtitleError.notSubtitles }
        try self.init(parsing: text)
    }

    public init(parsing text: String) throws {
        let lines = text.replacingOccurrences(of: "\u{feff}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var cues: [SubtitleCue] = [], skipped = 0
        var i = 0
        while i < lines.count {
            guard lines[i].contains("-->") else { i += 1; continue }
            let times = Self.times(lines[i])
            i += 1
            var body: [Substring] = []
            while i < lines.count, !lines[i].allSatisfy(\.isWhitespace) {
                if let arrow = lines[i].range(of: "-->"), Self.seconds(lines[i][..<arrow.lowerBound]) != nil {
                    // No blank line before the next cue, so the last line taken was its number.
                    if let last = body.last, Int(last.trimmingCharacters(in: .whitespaces)) != nil { body.removeLast() }
                    break
                }
                body.append(lines[i])
                i += 1
            }
            guard let times else { skipped += 1; continue }
            let plain = Self.plainText(body.joined(separator: "\n"))
            if !plain.isEmpty { cues.append(SubtitleCue(start: times.0, end: times.1, text: plain)) }
        }
        guard !cues.isEmpty || lines.first?.hasPrefix("WEBVTT") == true else { throw SubtitleError.notSubtitles }
        self.init(cues: cues, skippedCues: skipped)
    }

    /// Cues on screen at `time`. A positive `offset` shows every cue that many seconds later.
    public func cues(at time: Double, offset: Double = 0) -> [SubtitleCue] {
        let t = time - offset
        var low = 0, high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= t { low = mid + 1 } else { high = mid }
        }
        var found: [SubtitleCue] = []
        var i = low - 1
        while i >= 0, latestEnd[i] > t {
            if cues[i].end > t { found.append(cues[i]) }
            i -= 1
        }
        return found.reversed()
    }

    public func text(at time: Double, offset: Double = 0) -> String? {
        let found = cues(at: time, offset: offset)
        return found.isEmpty ? nil : found.map(\.text).joined(separator: "\n")
    }

    private static func times(_ line: Substring) -> (Double, Double)? {
        guard let arrow = line.range(of: "-->"),
              let start = seconds(line[..<arrow.lowerBound]),
              let end = line[arrow.upperBound...].split(whereSeparator: \.isWhitespace).first.flatMap(seconds), end > start else { return nil }
        return (start, end)
    }

    /// `hh:mm:ss.fff`, hours optional, comma or point.
    private static func seconds(_ text: Substring) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard part.utf8.allSatisfy({ (48...57).contains($0) || $0 == UInt8(ascii: ".") }), let n = Double(part), n.isFinite else { return nil }
            total = total * 60 + n
        }
        return total
    }

    private static func plainText(_ text: String) -> String {
        // A tag stops at the next opening bracket, or a run of unclosed ones would take quadratic time.
        let noTags = text.replacingOccurrences(of: #"</?[A-Za-z][^<>]*>|<[0-9:.]+>|\{\\[^{}]*\}"#, with: "", options: .regularExpression)
        // `.whitespacesAndNewlines` would also eat a non-breaking space, which is there on purpose.
        return decodeEntities(noTags).trimmingCharacters(in: CharacterSet(charactersIn: " \t\n"))
    }

    private static let entities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}", "lrm": "\u{200e}", "rlm": "\u{200f}"]

    /// One pass, so that `&amp;lt;` becomes `&lt;` and not `<`.
    private static func decodeEntities(_ text: String) -> String {
        var out = "", rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            out += rest[..<amp]
            rest = rest[amp...]
            if let semi = rest.prefix(12).firstIndex(of: ";"), let value = entity(rest[rest.index(after: amp)..<semi]) {
                out += value
                rest = rest[rest.index(after: semi)...]
            } else {
                out.append("&")
                rest = rest.dropFirst()
            }
        }
        return out + rest
    }

    private static func entity(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        let digits = name.dropFirst()
        let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
}
