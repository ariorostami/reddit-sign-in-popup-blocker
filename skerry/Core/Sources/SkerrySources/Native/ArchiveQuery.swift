import Foundation

enum ArchiveQuery {
    /// NEEDS OWNER REVIEW: items in these collections need a login, are hidden by the Archive itself, or hold adult material.
    /// The names could not be checked against the live service.
    private static let collections = ["loggedin", "inlibrary", "printdisabled", "deemphasize", "adult", "erotica", "nsfw"]
    private static let subjects = ["adult film", "adult films", "adult movie", "erotic", "erotica", "hentai", "nsfw", "porn", "porno", "pornography", "xxx"]

    /// What every list is limited to.
    static let allowed = "mediatype:(movies OR audio OR etree) AND NOT access-restricted-item:true"
        + " AND NOT collection:(\(collections.map(phrase).joined(separator: " OR ")))"
        + " AND NOT subject:(\(subjects.map(phrase).joined(separator: " OR ")))"

    static func isExcluded(collections c: [String], subjects s: [String]) -> Bool {
        c.contains { collections.contains($0.lowercased()) } || s.contains { subject in
            let text = words(subject)
            return subjects.contains { text.contains(" \($0) ") }
        }
    }

    /// Matches whole words anywhere in a subject, as the phrase search in `allowed` does on the server.
    private static func words(_ s: String) -> String {
        " " + s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }

    // Both work on scalars: a combining mark after a quote or colon would otherwise make it a different Character.

    /// User text as plain Lucene terms: special characters escaped, and the operators AND, OR and NOT lowercased so they are words.
    static func escape(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).map { word in
            if ["AND", "OR", "NOT"].contains(word) { return word.lowercased() }
            return escape(word, "+-&|!(){}[]^\"~*?:\\/<>=")
        }.joined(separator: " ")
    }

    static func phrase(_ text: String) -> String {
        "\"" + escape(text, "\"\\") + "\""
    }

    private static func escape(_ text: some StringProtocol, _ special: String) -> String {
        String(text.unicodeScalars.reduce(into: String.UnicodeScalarView()) { out, c in
            if special.unicodeScalars.contains(c) { out.append("\\") }
            out.append(c)
        })
    }
}

enum OpenLicense {
    /// Short name of a Creative Commons licence or public-domain mark; nil for anything else.
    /// Every licence accepted here allows copying the work unchanged for private use.
    static func name(_ url: URL) -> String? {
        guard let host = url.host()?.lowercased(), host == "creativecommons.org" || host == "www.creativecommons.org" else { return nil }
        let path = SourceURL.path(url).map { $0.lowercased() }
        guard path.count >= 2 else { return nil }
        let version = path.count > 2 ? " " + path[2] : ""
        switch (path[0], path[1]) {
        case ("licenses", "publicdomain"): return "Public domain"
        case ("publicdomain", "zero"): return "CC0" + version
        case ("publicdomain", "mark"): return "Public Domain Mark" + version
        case ("licenses", let code) where ["by", "by-sa", "by-nd", "by-nc", "by-nc-sa", "by-nc-nd", "by-nd-nc", "sa", "nd", "nc", "nc-sa", "nd-nc"].contains(code):
            return "CC " + code.uppercased() + version
        default: return nil
        }
    }
}
