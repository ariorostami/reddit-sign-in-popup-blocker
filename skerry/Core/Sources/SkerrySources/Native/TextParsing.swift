import Foundation

enum HTMLText {
    /// Readable plain text. Text without any tag keeps its own line breaks.
    static func plain(_ html: String) -> String {
        let chars = Array(html.unicodeScalars)
        let isHTML = chars.indices.contains { startsTag(chars, $0) }
        var out = String.UnicodeScalarView()
        var i = 0

        func newlines(_ n: Int, opening: Bool = false) {
            if opening, out.suffix(2).elementsEqual("• ".unicodeScalars) { return } // <li><p> belongs on the bullet's line
            while let last = out.last, last == " " { out.removeLast() }
            guard !out.isEmpty else { return }
            var have = 0
            for c in out.reversed() { if c == "\n" { have += 1 } else { break } }
            while have < n { out.append("\n"); have += 1 }
        }

        while i < chars.count {
            let c = chars[i]
            if c == "<", startsTag(chars, i) {
                if chars[i...].starts(with: "<!--".unicodeScalars) {
                    i = end(of: "-->", in: chars, from: i + 4)
                    continue
                }
                let close = chars[i...].firstIndex(of: ">") ?? chars.count
                let closing = chars[i + 1] == "/"
                let name = tagName(chars, from: closing ? i + 2 : i + 1)
                i = min(close + 1, chars.count)
                switch name {
                case "script", "style":
                    if !closing { i = end(of: "</\(name)>", in: chars, from: i) }
                case "br": newlines(trailingNewlines(out) + 1)
                case "p", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "pre": newlines(2, opening: !closing)
                case "div", "tr", "hr", "section", "article": newlines(1, opening: !closing)
                case "li":
                    if !closing { newlines(1); out.append(contentsOf: "• ".unicodeScalars) }
                default: break
                }
            } else if c == "&", let (text, next) = entity(chars, i) {
                out.append(contentsOf: text.unicodeScalars)
                i = next
            } else if isHTML, c == " " || c == "\n" || c == "\r" || c == "\t" {
                if let last = out.last, last != " ", last != "\n" { out.append(" ") }
                i += 1
            } else {
                if c != "\r" { out.append(c) }
                i += 1
            }
        }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// For titles, which feeds like to wrap and indent.
    static func line(_ html: String) -> String { plain(html).split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    private static func trailingNewlines(_ s: String.UnicodeScalarView) -> Int {
        var n = 0
        for c in s.reversed() { if c == "\n" { n += 1 } else if c != " " { break } }
        return n
    }

    /// "a < b" and "<3" are text, "<b", "</b" and "<!--" are markup.
    private static func startsTag(_ c: [Unicode.Scalar], _ i: Int) -> Bool {
        guard c[i] == "<", i + 1 < c.count else { return false }
        return c[i + 1] == "/" || c[i + 1] == "!" || isLetter(c[i + 1])
    }

    private static func isLetter(_ s: Unicode.Scalar) -> Bool { ("a"..."z").contains(s) || ("A"..."Z").contains(s) }

    private static func tagName(_ c: [Unicode.Scalar], from start: Int) -> String {
        var name = String.UnicodeScalarView()
        var i = start
        while i < c.count, isLetter(c[i]) || ("0"..."9").contains(c[i]) { name.append(c[i]); i += 1 }
        return String(name).lowercased()
    }

    private static func end(of marker: String, in c: [Unicode.Scalar], from start: Int) -> Int {
        let m = Array(marker.unicodeScalars)
        var i = start
        while i + m.count <= c.count {
            if (0..<m.count).allSatisfy({ c[i + $0].properties.lowercaseMapping == m[$0].properties.lowercaseMapping }) { return i + m.count }
            i += 1
        }
        return c.count
    }

    private static func entity(_ c: [Unicode.Scalar], _ amp: Int) -> (String, Int)? {
        guard let semi = c[(amp + 1)...].prefix(12).firstIndex(of: ";") else { return nil }
        var s = String.UnicodeScalarView()
        s.append(contentsOf: c[(amp + 1)..<semi])
        return decodeEntity(String(s)).map { ($0, semi + 1) }
    }

    /// `name` is what stands between `&` and `;`. Invalid numeric references decode to nothing.
    static func decodeEntity(_ name: String) -> String? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let value = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            guard let value else { return nil }
            guard value > 0, let scalar = Unicode.Scalar(value) else { return "" }
            return String(Character(scalar))
        }
        return named[name].map { String(Character($0)) }
    }

    private static let named: [String: Unicode.Scalar] = {
        var t: [String: Unicode.Scalar] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—", "hellip": "…",
            "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„", "bull": "•", "trade": "™",
            "euro": "€", "larr": "←", "rarr": "→", "lsaquo": "‹", "rsaquo": "›", "OElig": "Œ", "oelig": "œ",
            "Scaron": "Š", "scaron": "š", "minus": "−", "zwnj": "\u{200C}", "zwj": "\u{200D}", "ensp": " ", "emsp": " ", "thinsp": " ",
        ]
        // Latin-1 names, in code point order from U+00A0.
        let latin = """
        nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot \
        cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml \
        Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig \
        agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute \
        ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml
        """
        for (i, name) in latin.split(separator: " ").enumerated() { t[String(name)] = Unicode.Scalar(UInt8(160 + i)) }
        t["nbsp"] = " "
        return t
    }()
}

enum DateText {
    /// ISO 8601 (also date only, or a bare year as archives use) and the RFC 822 dates of RSS. No zone means UTC.
    static func parse(_ text: String) -> Date? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = s.utf8.first else { return nil }
        let startsWithYear = (48...57).contains(first) && s.utf8.prefix { (48...57).contains($0) }.count == 4
        return startsWithYear ? iso(s) : rfc822(s)
    }

    private static func iso(_ s: String) -> Date? {
        let split = s.firstIndex { $0 == "T" || $0 == "t" || $0 == " " }
        let parts = s[..<(split ?? s.endIndex)].split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        guard (1...3).contains(parts.count), let year = parts[0] else { return nil }
        var month = 1, day = 1
        if parts.count > 1 { guard let m = parts[1] else { return nil }; month = m }
        if parts.count > 2 { guard let d = parts[2] else { return nil }; day = d }
        guard let split else { return date(year, month, day, seconds: 0, zone: 0) }

        let rest = s[s.index(after: split)...].trimmingCharacters(in: .whitespaces)
        let zoneStart = rest.firstIndex { "Zz+-".contains($0) } ?? rest.endIndex
        guard let seconds = time(rest[..<zoneStart]), let zone = zoneOffset(String(rest[zoneStart...])) else { return nil }
        return date(year, month, day, seconds: seconds, zone: zone)
    }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    private static func rfc822(_ s: String) -> Date? {
        var words = s.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" }).map(String.init)
        if let w = words.first, Int(w) == nil { words.removeFirst() }
        guard words.count >= 3, let day = Int(words[0]), var year = Int(words[2]),
              let month = months.firstIndex(of: String(words[1].lowercased().prefix(3))) else { return nil }
        if year < 100 { year += year < 70 ? 2000 : 1900 }
        guard let seconds = words.count > 3 ? time(words[3][...]) : 0 else { return nil }
        // RFC 2822 reads zone names it does not know as UTC; being hours off beats having no date.
        let zone = words.count > 4 ? zoneOffset(words[4]) ?? 0 : 0
        return date(year, month + 1, day, seconds: seconds, zone: zone)
    }

    private static func time(_ s: Substring) -> Double? {
        let p = s.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false).map { Double($0) }
        guard p.count == 2 || p.count == 3, let h = p[0], let m = p[1], let sec = p.count == 3 ? p[2] : 0,
              (0...24).contains(h), (0..<60).contains(m), (0..<61).contains(sec) else { return nil }
        return h * 3600 + m * 60 + sec
    }

    private static func zoneOffset(_ s: String) -> Double? {
        let named: [String: Double] = ["": 0, "Z": 0, "GMT": 0, "UT": 0, "UTC": 0, "EST": -5, "EDT": -4, "CST": -6, "CDT": -5,
                                       "MST": -7, "MDT": -6, "PST": -8, "PDT": -7, "CET": 1, "CEST": 2, "BST": 1]
        if let h = named[s.uppercased()] { return h * 3600 }
        guard let sign = s.first, sign == "+" || sign == "-" else { return nil }
        let digits = s.dropFirst().filter { $0 != ":" }
        guard let n = Int(digits), digits.count == 2 || digits.count == 4 else { return nil }
        let (h, m) = digits.count == 2 ? (n, 0) : (n / 100, n % 100)
        return Double(h * 3600 + m * 60) * (sign == "-" ? -1 : 1)
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, seconds: Double, zone: Double) -> Date? {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        // Days since 1970 in the proleptic Gregorian calendar; much faster than Calendar for long feeds.
        let y = month <= 2 ? year - 1 : year
        let era = y / 400, yoe = y % 400
        let doy = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
        return Date(timeIntervalSince1970: Double(days) * 86_400 + seconds - zone)
    }
}

enum DurationText {
    /// Seconds from "1079", "664.03", "17:59" or "1:02:03". Zero means unknown in every feed seen so far, so it reads as nil.
    static func parse(_ text: String) -> Double? { clock(text).flatMap { $0 > 0 ? $0 : nil } }

    private static func clock(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return nil }
        var total = 0.0
        for p in parts {
            guard let v = Double(p), v.isFinite, v >= 0 else { return nil }
            total = total * 60 + v
        }
        return total
    }

    /// Start times in links: "90", "90s", "1m30s", "1h2m3s" or a clock time.
    static func parseStart(_ text: String) -> Double? {
        if let v = parse(text) { return v }
        var total = 0.0, number = ""
        for c in text.lowercased() {
            if c.isNumber || c == "." { number.append(c); continue }
            guard let unit = ["h": 3600.0, "m": 60, "s": 1][c], let n = Double(number) else { return nil }
            total += n * unit
            number = ""
        }
        return number.isEmpty && total > 0 ? total : nil
    }
}
