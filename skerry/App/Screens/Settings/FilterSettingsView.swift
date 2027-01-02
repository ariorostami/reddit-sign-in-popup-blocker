import SkerryLogic
import SkerryStore
import SwiftUI

/// Words and patterns to hide, and the least likes a comment needs.
struct FilterSettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var edited: StoredFilterRule?

    var body: some View {
        @Bindable var app = app
        SettingsForm(.filters) {
            rules
            SettingsSection("Comments", note: "Comments whose source doesn't say how many likes they have are always shown.") {
                SettingPicker("Least likes", "Hides comments with fewer", selection: $app.settings.commentMinimumLikes,
                              options: [0, 1, 2, 5, 10, 25, 50, 100, 500, 1000]) { $0 == 0 ? "Show all" : $0.formatted() }
            }
            SettingsSection("More ways to hide", note: "Items that their source marks as sensitive are always hidden.") {
                NavigationLink(value: Route.settings(.feed)) { SettingLabel("By kind", "Short, live, upcoming and watched") }
                NavigationLink(value: Route.settings(.blocked)) { SettingLabel("By person", "Blocked channels and commenters") }
            }
        }
        .sheet(item: $edited) { FilterRuleEditor(rule: $0, isNew: !app.filterRules.map(\.id).contains($0.id)).settingsSheet() }
    }

    private var rules: some View {
        SettingsSection("Words and patterns", note: "A filter hides everything whose title, channel or comment contains its text. Capitals and accents make no difference.") {
            ForEach(app.filterRules) { rule in
                RuleRow(rule: rule) { edited = rule }
                    .swipeActions(allowsFullSwipe: true) { Button("Delete", systemImage: "trash", role: .destructive) { delete(rule) }.tint(Theme.kelp) }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { edited = rule }
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(rule) }
                    }
            }
            Button(app.filterRules.isEmpty ? "Add your first filter" : "Add filter", systemImage: "plus", action: add).accessibilityIdentifier("filters.add")
        }
    }

    private func add() { edited = StoredFilterRule(pattern: "", isRegex: false, field: .title, scopes: Set(StoredFilterRule.Scope.allCases)) }

    private func delete(_ rule: StoredFilterRule) {
        Task {
            guard await app.withStore({ try await $0.deleteFilterRule(rule.id) }) != nil else { return }
            app.show("Filter deleted", symbol: "trash", undo: { Task { await app.withStore { try await $0.save(rule) } } })
        }
    }
}

private struct RuleRow: View {
    @Environment(AppModel.self) private var app
    var rule: StoredFilterRule
    var edit: () -> Void

    var body: some View {
        HStack(spacing: Spacing.m) {
            Button(action: edit) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.pattern).font(rule.isRegex ? .callout.monospaced() : .itemTitle).foregroundStyle(Theme.text).lineLimit(3)
                    Text(details).font(.meta).foregroundStyle(Theme.secondaryText)
                    if let problem { Text(problem).font(.meta).foregroundStyle(Theme.alert) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Edits this filter")
            Toggle("Use the filter \(rule.pattern)", isOn: isOn).labelsHidden().tint(Theme.tide)
        }
    }

    private var details: String {
        let scopes = Set(rule.scopes.compactMap { FilterScope(rawValue: $0.rawValue) })
        let field = FilterRuleEditor.name(rule.field)
        return rule.field == .comment ? field : "\(field) · \(SettingsText.names(scopes, none: "Nowhere"))"
    }

    private var problem: String? {
        guard rule.isEnabled else { return nil }
        if app.filter.invalidPatterns.contains(rule.corePattern) { return "Not a valid pattern, so it hides nothing" }
        if app.filter.slowPatterns.contains(rule.corePattern) { return "Too slow, so it was stopped. Simplify the pattern" }
        return nil
    }

    private var isOn: Binding<Bool> {
        Binding(get: { rule.isEnabled }, set: { isOn in
            var changed = rule
            changed.isEnabled = isOn
            Task { [changed] in await app.withStore { try await $0.save(changed) } }
        })
    }
}
