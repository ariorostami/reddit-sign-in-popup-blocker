import Foundation
import SkerryModel
import Synchronization

public enum FilterScope: String, Codable, Sendable, CaseIterable, Hashable {
    case search, trending, related, channel, feed, playlist, comments
}

/// Text to hide. Plain text matches anywhere, ignoring case and accents; `/…/` is a regular expression that ignores case.
public struct KeywordRule: Hashable, Codable, Sendable {
    public enum Field: String, Codable, Sendable, CaseIterable {
        case title
        /// The channel's name.
        case channel
        /// A comment's text and its author's name.
        case comment
    }
    public var pattern: String
    public var fields: Set<Field>
    public var scopes: Set<FilterScope>
    public init(_ pattern: String, fields: Set<Field> = Set(Field.allCases), scopes: Set<FilterScope> = Set(FilterScope.allCases)) {
        self.pattern = pattern; self.fields = fields; self.scopes = scopes
    }
}

/// Where each kind of item is hidden. An empty set means it is never hidden.
public struct HideOptions: Hashable, Codable, Sendable {
    public var shorts: Set<FilterScope>
    public var upcoming: Set<FilterScope>
    public var live: Set<FilterScope>
    public var watched: Set<FilterScope>
    public init(shorts: Set<FilterScope> = [], upcoming: Set<FilterScope> = [], live: Set<FilterScope> = [], watched: Set<FilterScope> = []) {
        self.shorts = shorts; self.upcoming = upcoming; self.live = live; self.watched = watched
    }
}

public struct FilterRules: Hashable, Codable, Sendable {
    public var keywords: [KeywordRule]
    /// Hidden in every scope.
    public var blockedChannels: Set<ChannelRef>
    /// `Comment.authorID` values.
    public var blockedAuthorIDs: Set<String>
    public var hide: HideOptions
    /// Comments whose like count is unknown are kept.
    public var minimumCommentLikes: Int
    public init(keywords: [KeywordRule] = [], blockedChannels: Set<ChannelRef> = [], blockedAuthorIDs: Set<String> = [],
                hide: HideOptions = HideOptions(), minimumCommentLikes: Int = 0) {
        self.keywords = keywords; self.blockedChannels = blockedChannels; self.blockedAuthorIDs = blockedAuthorIDs
        self.hide = hide; self.minimumCommentLikes = minimumCommentLikes
    }
}

public enum HideReason: Hashable, Sendable {
    case sensitive, blockedChannel(String), blockedAuthor(String), keyword(String)
    case short, upcoming, live, watched, tooFewLikes

    public var message: String {
        switch self {
        case .sensitive: "Marked sensitive by its source"
        case .blockedChannel(let name): "You blocked \(name)"
        case .blockedAuthor(let name): "You blocked \(name)"
        case .keyword(let pattern): "Matches your filter “\(pattern)”"
        case .short: "Short videos are hidden here"
        case .upcoming: "Upcoming videos are hidden here"
        case .live: "Live streams are hidden here"
        case .watched: "You have watched this"
        case .tooFewLikes: "Has fewer likes than your minimum"
        }
    }
}

/// `FilterRules` ready for use. Build one when the rules change and reuse it for every list.
/// Sensitive items are always removed; no rule turns that off.
public struct ContentFilter: Sendable {
    public let rules: FilterRules
    /// `/…/` rules that are not valid regular expressions. They hide nothing; show them to the user.
    public let invalidPatterns: [String]
    private let matchers: [Matcher]

    public init(_ rules: FilterRules) {
        self.rules = rules
        var matchers: [Matcher] = [], invalid: [String] = []
        for rule in rules.keywords {
            switch Self.compile(rule.pattern) {
            case .empty: break
            case .invalid: invalid.append(rule.pattern)
            case .plain(let text): matchers.append(Matcher(rule: rule, kind: .plain(text)))
            case .regex(let regex): matchers.append(Matcher(rule: rule, kind: .regex(GuardedRegex(regex))))
            }
        }
        self.matchers = matchers; invalidPatterns = invalid
    }

    /// Regular expressions that took too long on some text and were switched off for the life of this filter.
    public var slowPatterns: [String] { matchers.filter(\.isTooSlow).map(\.rule.pattern) }

    /// For checking a rule while it is being typed.
    public static func isValidPattern(_ pattern: String) -> Bool {
        if case .invalid = compile(pattern) { false } else { true }
    }

    /// Why an item is hidden, or nil when it is shown.
    public func explain(_ item: MediaItem, in scope: FilterScope, isWatched: (MediaRef) -> Bool = { _ in false }) -> HideReason? {
        if item.isSensitive { return .sensitive }
        if let channel = item.channel, rules.blockedChannels.contains(channel.ref) { return .blockedChannel(channel.name) }
        switch item.kind {
        case .short where rules.hide.shorts.contains(scope): return .short
        case .upcoming where rules.hide.upcoming.contains(scope): return .upcoming
        case .live where rules.hide.live.contains(scope): return .live
        default: break
        }
        if let pattern = matchedKeyword([(.title, item.title)] + (item.channel.map { [(.channel, $0.name)] } ?? []), in: scope) { return .keyword(pattern) }
        if rules.hide.watched.contains(scope), isWatched(item.ref) { return .watched }
        return nil
    }

    public func explain(_ channel: ChannelSummary, in scope: FilterScope = .search) -> HideReason? {
        if rules.blockedChannels.contains(channel.ref) { return .blockedChannel(channel.name) }
        return matchedKeyword([(.channel, channel.name)], in: scope).map(HideReason.keyword)
    }

    public func explain(_ comment: Comment) -> HideReason? {
        if rules.blockedAuthorIDs.contains(comment.authorID) { return .blockedAuthor(comment.authorName) }
        if let pattern = matchedKeyword([(.comment, comment.text), (.comment, comment.authorName)], in: .comments) { return .keyword(pattern) }
        if let likes = comment.likeCount, likes < rules.minimumCommentLikes { return .tooFewLikes }
        return nil
    }

    public func apply(_ items: [MediaItem], in scope: FilterScope, isWatched: (MediaRef) -> Bool = { _ in false }) -> [MediaItem] {
        items.filter { explain($0, in: scope, isWatched: isWatched) == nil }
    }

    public func apply(_ results: [SearchResult], isWatched: (MediaRef) -> Bool = { _ in false }) -> [SearchResult] {
        results.filter {
            switch $0 {
            case .media(let item): explain(item, in: .search, isWatched: isWatched) == nil
            case .channel(let info): explain(info.summary, in: .search) == nil
            }
        }
    }

    public func apply(_ comments: [Comment]) -> [Comment] { comments.filter { explain($0) == nil } }

    private func matchedKeyword(_ texts: [(field: KeywordRule.Field, text: String)], in scope: FilterScope) -> String? {
        let active = matchers.filter { $0.rule.scopes.contains(scope) }
        guard !active.isEmpty else { return nil }
        let candidates = texts.map { (field: $0.field, text: $0.text, folded: Self.fold($0.text)) }
        return active.first { matcher in
            candidates.contains { candidate in
                guard matcher.rule.fields.contains(candidate.field) else { return false }
                return switch matcher.kind {
                case .plain(let text): candidate.folded.contains(text)
                case .regex(let regex): regex.matches(candidate.text)
                }
            }
        }?.rule.pattern
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private enum Compiled { case empty, invalid, plain(String), regex(NSRegularExpression) }

    private static func compile(_ pattern: String) -> Compiled {
        let text = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, text.hasPrefix("/"), text.hasSuffix("/") {
            let body = String(text.dropFirst().dropLast())
            if body.isEmpty { return .empty }
            do { return .regex(try NSRegularExpression(pattern: body.precomposedStringWithCanonicalMapping, options: [.caseInsensitive])) } catch { return .invalid }
        }
        return text.isEmpty ? .empty : .plain(fold(text))
    }

    private struct Matcher: Sendable {
        enum Kind: Sendable { case plain(String), regex(GuardedRegex) }
        var rule: KeywordRule
        var kind: Kind
        var isTooSlow: Bool { if case .regex(let r) = kind { r.isTooSlow } else { false } }
    }
}

/// A user-written pattern can take exponential time on a short title, so both the text length and the time are limited.
private final class GuardedRegex: Sendable {
    /// In code points: one visible character can hold any number of accents.
    private static let maxLength = 2000
    private static let timeLimit = Duration.milliseconds(50)
    private let regex: NSRegularExpression
    private let tooSlow = Mutex(false)

    init(_ regex: NSRegularExpression) { self.regex = regex }
    var isTooSlow: Bool { tooSlow.withLock { $0 } }

    func matches(_ text: String) -> Bool {
        if isTooSlow { return false }
        let input = String(text.unicodeScalars.prefix(Self.maxLength)).precomposedStringWithCanonicalMapping
        let clock = ContinuousClock(), start = clock.now
        var found = false, timedOut = false
        regex.enumerateMatches(in: input, options: [.reportProgress], range: NSRange(input.startIndex..., in: input)) { match, _, stop in
            if match != nil {
                found = true; stop.pointee = true
            } else if clock.now - start > Self.timeLimit {
                timedOut = true; stop.pointee = true
            }
        }
        if timedOut { tooSlow.withLock { $0 = true } }
        return found
    }
}
