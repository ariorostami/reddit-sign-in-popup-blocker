import Foundation
import SkerryLogic
import SkerryModel
import SkerryStore

/// What a keyword filter would do, worked out while it is being written.
struct RuleCheck: Equatable {
    enum Problem: Equatable { case empty, invalid, slow, matchesEverything }

    var problem: Problem?
    /// Nil when there is no sample or no usable pattern.
    var hidesSample: Bool?
    /// How many of the items it was tried on it hides. Nil when it was tried on none.
    var hiddenCount: Int?

    /// - Parameter items: real items to try it on, which also shows whether the pattern is slow.
    init(_ rule: StoredFilterRule, sample: String = "", items: [MediaItem] = []) {
        let pattern = rule.normalized.corePattern
        if rule.normalized.isBlank { problem = .empty; return }
        if !ContentFilter.isValidPattern(pattern) { problem = .invalid; return }

        // The field and the lists make no difference to what the text matches, so one of each is enough.
        let filter = ContentFilter(FilterRules(keywords: [KeywordRule(pattern, fields: [.title], scopes: [.search])]))
        func hides(_ text: String) -> Bool { filter.explain(MediaItem(ref: MediaRef(.local, id: "sample"), title: text), in: .search) != nil }

        // A control character is in no real title, so only a pattern that fits any text finds it.
        if hides("\u{1}") { problem = .matchesEverything }
        if !sample.isEmpty { hidesSample = hides(sample) }
        let texts = items.compactMap { rule.field == .channel ? $0.channel?.name : $0.title }
        if !texts.isEmpty, rule.field != .comment { hiddenCount = texts.count(where: hides) }
        if !filter.slowPatterns.isEmpty { self = RuleCheck(problem: .slow) }
    }

    init(problem: Problem?) { self.problem = problem }
}

extension StoredFilterRule {
    /// As it should be saved. Core reads text between slashes as a regular expression however it was entered, so the rule says the same,
    /// and comments are a list of their own.
    var normalized: StoredFilterRule {
        var rule = self
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count > 2, trimmed.hasPrefix("/"), trimmed.hasSuffix("/") {
            rule.isRegex = true
            rule.pattern = String(trimmed.dropFirst().dropLast())
        } else if !isRegex {
            rule.pattern = trimmed
        }
        if field == .comment { rule.scopes = [.comments] } else { rule.scopes.remove(.comments) }
        return rule
    }

    var isBlank: Bool { pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The form `ContentFilter` uses, also in its lists of invalid and slow patterns.
    var corePattern: String { isRegex ? "/\(pattern)/" : pattern }
}
